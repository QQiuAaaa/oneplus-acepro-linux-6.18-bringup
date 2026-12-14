// SPDX-License-Identifier: GPL-2.0
/*
 * op66_fbprintk.c - self-contained framebuffer console (no VT / fbcon / DT / uart).
 *
 * Target: bootloader splash framebuffer at 0xb8000000, 1080x2412, 32bpp, stride 4320,
 * rendered with the built-in VGA 8x16 font (135 columns x 150 rows).
 *
 * Display model: SCROLLING, half-screen at a time.
 *
 * Design rules (learned the hard way)
 * -----------------------------------
 * The address is *System RAM*, not MMIO -- that is why ioremap() refuses it.  Earlier revisions
 * used memremap() and (later) a 10 MB vzalloc'd shadow buffer plus a 200 ms blit timer.  Every one
 * of those could fail or race, and the failures were probabilistic across boots:
 *
 *   * memremap() returning NULL -> the console silently never registers -> black screen,
 *   * vzalloc(10 MB) failing at core_initcall -> same,
 *   * timer-driven blits racing with console writes -> torn frames.
 *
 * v6 removed all three sources of nondeterminism (linear map, fixed 69 KB line buffer, explicit
 * dcache_clean_poc()).  v7 keeps that core and changes only the overflow policy:
 *
 *   * CLEAR-SCREEN on overflow made the last screen show an arbitrary partial window (a wipe can
 *     land anywhere, so the tail of the log could be as short as a few dozen lines);
 *   * SCROLLING always leaves the last `rows` lines contiguous and complete, which is what matters
 *     when the machine dies at 0.2 s and the interesting messages are the ones just above the
 *     panic.
 *
 * Scroll cost: a per-line scroll would memmove (rows-1)*16*stride ~= 9.9 MB *per line*.  Scrolling
 * by half a screen moves 5.2 MB once per rows/2 lines, i.e. ~69 KB moved per printed line -- the
 * same order as drawing the line itself.  One memmove + one memset + one cache clean per half
 * screen, nothing per line.
 */
#include <linux/console.h>
#include <linux/init.h>
#include <linux/io.h>
#include <linux/font.h>
#include <linux/string.h>
#include <linux/kernel.h>
#include <linux/slab.h>
#include <linux/types.h>
#include <linux/fs.h>
#include <linux/stat.h>
#include <linux/initrd.h>
#include <linux/init_syscalls.h>
#include <linux/of.h>
#include <asm/cacheflush.h>
#include <linux/proc_fs.h>
#include <linux/workqueue.h>
#include <linux/fs.h>
#include <linux/uaccess.h>
#include <linux/spinlock.h>
#include <linux/seq_file.h>
#include <linux/vmalloc.h>
#include <linux/moduleparam.h>

#define FB_PHYS		0xb8000000UL
#define FB_WIDTH	1080u
#define FB_HEIGHT	2412u
#define FB_STRIDE	(FB_WIDTH * 4u)
#define FB_BYTES	((size_t)FB_HEIGHT * FB_STRIDE)

#define OP66_COLOR	0xffffffffu
#define OP66_LINE_BYTES	((size_t)FB_STRIDE * 16)	/* one 16-pixel text row */

static u32 *op66_fb;			/* linear-map alias: cannot fail */
static const struct font_desc *op66_font;
static unsigned int op66_cw = 8, op66_ch = 16;
static unsigned int op66_cols, op66_rows;
static unsigned int op66_cx, op66_cy;
static u32 *op66_line;			/* optional compose buffer */
static bool op66_esc;
static bool op66_enabled;
module_param_named(enabled, op66_enabled, bool, 0400);
MODULE_PARM_DESC(enabled, "Enable the diagnostic splash framebuffer console");

/* ---- kernel log ring for /proc/op66log (readable over adb, no root) ---- */
#define OP66_RING_SIZE (1u << 20)
static char op66_ring[OP66_RING_SIZE];
static unsigned int op66_ring_pos;
static unsigned int op66_ring_len;
static DEFINE_SPINLOCK(op66_ring_lock);

static void op66_ring_add(const char *s, unsigned int n)
{
	unsigned long flags;
	unsigned int i;

	spin_lock_irqsave(&op66_ring_lock, flags);
	for (i = 0; i < n; i++) {
		op66_ring[op66_ring_pos] = s[i];
		op66_ring_pos = (op66_ring_pos + 1) % OP66_RING_SIZE;
		if (op66_ring_len < OP66_RING_SIZE)
			op66_ring_len++;
	}
	spin_unlock_irqrestore(&op66_ring_lock, flags);
}

static int op66log_show(struct seq_file *m, void *v)
{
	unsigned long flags;
	unsigned int len, start, first;
	char *buf;

	spin_lock_irqsave(&op66_ring_lock, flags);
	len = op66_ring_len;
	start = (op66_ring_pos + OP66_RING_SIZE - len) % OP66_RING_SIZE;
	spin_unlock_irqrestore(&op66_ring_lock, flags);

	if (!len)
		return 0;

	buf = kvmalloc(len, GFP_KERNEL);
	if (!buf)
		return -ENOMEM;

	spin_lock_irqsave(&op66_ring_lock, flags);
	len = op66_ring_len;
	start = (op66_ring_pos + OP66_RING_SIZE - len) % OP66_RING_SIZE;
	first = min(len, OP66_RING_SIZE - start);
	memcpy(buf, op66_ring + start, first);
	if (len > first)
		memcpy(buf + first, op66_ring, len - first);
	spin_unlock_irqrestore(&op66_ring_lock, flags);

	seq_write(m, buf, len);
	kvfree(buf);
	return 0;
}

static int op66log_open(struct inode *inode, struct file *file)
{
	return single_open(file, op66log_show, NULL);
}

static const struct proc_ops op66log_pops = {
	.proc_open	= op66log_open,
	.proc_read	= seq_read,
	.proc_lseek	= seq_lseek,
	.proc_release	= single_release,
};

/* ---- dump the ring to /data/local/tmp/op66log.txt from a kworker (SELinux-safe) ---- */
static struct delayed_work op66_dump_work;

static void op66_dump_workfn(struct work_struct *w)
{
	unsigned long flags;
	unsigned int len, start, first;
	char *buf;
	struct file *f;
	loff_t pos = 0;

	spin_lock_irqsave(&op66_ring_lock, flags);
	len = op66_ring_len;
	start = (op66_ring_pos + OP66_RING_SIZE - len) % OP66_RING_SIZE;
	first = min(len, OP66_RING_SIZE - start);
	if (len) {
		buf = kvmalloc(len, GFP_KERNEL);
		if (buf) {
			memcpy(buf, op66_ring + start, first);
			if (len > first)
				memcpy(buf + first, op66_ring, len - first);
		}
	} else {
		buf = NULL;
	}
	spin_unlock_irqrestore(&op66_ring_lock, flags);

	if (buf) {
		f = filp_open("/data/local/tmp/op66log.txt",
			      O_WRONLY | O_CREAT | O_TRUNC, 0644);
		if (!IS_ERR(f)) {
			kernel_write(f, buf, len, &pos);
			filp_close(f, NULL);
		}
		kvfree(buf);
	}

	schedule_delayed_work(&op66_dump_work, msecs_to_jiffies(5000));
}

static int __init op66_logdump_init(void)
{
	if (!op66_enabled)
		return 0;

	INIT_DELAYED_WORK(&op66_dump_work, op66_dump_workfn);
	schedule_delayed_work(&op66_dump_work, msecs_to_jiffies(10000));
	return 0;
}
late_initcall(op66_logdump_init);

static inline u8 *op66_row_addr(unsigned int row)
{
	return (u8 *)op66_fb + (size_t)row * op66_ch * FB_STRIDE;
}

/* make our writes visible to the non-coherent display controller */
static inline void op66_flush(void *addr, size_t len)
{
	dcache_clean_poc((unsigned long)addr, (unsigned long)addr + len);
}

static void op66_line_clear(void)
{
	if (op66_line)
		memset(op66_line, 0, OP66_LINE_BYTES);
}

/* publish the composed line (or, without a compose buffer, nothing to do) */
static void op66_line_flush(void)
{
	u8 *dst;

	if (!op66_line)
		return;
	dst = op66_row_addr(op66_cy);
	memcpy(dst, op66_line, OP66_LINE_BYTES);
	op66_flush(dst, OP66_LINE_BYTES);
}

static void op66_clear_screen(void)
{
	memset(op66_fb, 0, FB_BYTES);
	op66_flush(op66_fb, FB_BYTES);
	op66_cx = 0;
	op66_cy = 0;
	op66_line_clear();
}

/*
 * Move the framebuffer up by `lines` text rows.
 *
 * Only the region that is actually rewritten is touched: memmove of the surviving rows, memset of
 * the freshly exposed rows at the bottom, and a single cache clean spanning exactly those bytes.
 */
static void op66_scroll_up(unsigned int lines)
{
	size_t step, keep;

	if (!lines)
		return;
	if (lines > op66_rows - 1)
		lines = op66_rows - 1;
	step = (size_t)lines * op66_ch * FB_STRIDE;
	keep = FB_BYTES - step;

	memmove(op66_fb, (u8 *)op66_fb + step, keep);
	memset((u8 *)op66_fb + keep, 0, step);
	op66_flush(op66_fb, FB_BYTES);

	op66_cy -= lines;
	op66_line_clear();
}

static void op66_draw_char(char c)
{
	const u8 *glyph;
	unsigned int idx = (unsigned char)c;
	unsigned int row, bit;

	if (idx >= op66_font->charcount)
		idx = (unsigned int)'?';
	glyph = (const u8 *)op66_font->data + idx * op66_ch;

	for (row = 0; row < op66_ch; row++) {
		u8 bits = glyph[row];
		/* without a compose buffer we write straight into the row */
		u32 *p = op66_line ? op66_line + (size_t)row * FB_WIDTH + op66_cx * op66_cw
				   : (u32 *)op66_row_addr(op66_cy) +
				     (size_t)row * FB_WIDTH + op66_cx * op66_cw;

		if (!bits)
			continue;
		for (bit = 0; bit < op66_cw; bit++)
			if (bits & (0x80u >> bit))
				p[bit] = OP66_COLOR;
	}
}

static void op66_newline(void)
{
	op66_line_flush();
	op66_cx = 0;
	op66_line_clear();
	if (++op66_cy >= op66_rows)
		op66_scroll_up(op66_rows / 2);
}

static void op66_putc(char c)
{
	if (op66_esc) {
		if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'))
			op66_esc = false;
		return;
	}
	if (c == 0x1b) {
		op66_esc = true;
		return;
	}

	switch (c) {
	case '\n':
		op66_newline();
		return;
	case '\r':
		op66_cx = 0;
		return;
	case '\t':
		op66_cx = (op66_cx + 8) & ~7u;
		break;
	case '\b':
		if (op66_cx)
			op66_cx--;
		return;
	default:
		if ((unsigned char)c < 0x20 || (unsigned char)c > 0x7e)
			return;
		op66_draw_char(c);
		op66_cx++;
		break;
	}

	if (op66_cx >= op66_cols)
		op66_newline();
}

static void op66_write(struct console *con, const char *s, unsigned int n)
{
	unsigned int i;

	op66_ring_add(s, n);
	if (!op66_fb)
		return;
	for (i = 0; i < n; i++)
		op66_putc(s[i]);
}

static struct console op66_con = {
	.name	= "op66fb",
	.write	= op66_write,
	.flags	= CON_PRINTBUFFER | CON_ENABLED,
	.index	= -1,
};

/* --------------------------------------------------------------------------------------------
 * Boot-time facts about the initramfs.
 *
 * Split in two on purpose:
 *
 *   capture (rootfs_initcall) runs *before* populate_rootfs() gets to the initrd, so the head
 *   bytes are still ours and not yet freed; it only records them.
 *
 *   report (op66_probe_initramfs) is called from init/main.c immediately after
 *   wait_for_initramfs() and right before init_eaccess("/init"), i.e. exactly at the moment the
 *   kernel decides between running /init and panicking in mount_root().  Anything registered as an
 *   initcall is too early: the unpack is asynchronous (initramfs_async defaults to true).
 *
 * Between them they answer, without guessing: did the kernel receive an initrd at all, how big is
 * it, whose magic is at its start, did each of the two concatenated ramdisk frames unpack, and is
 * /init present/statable/executable?
 * ------------------------------------------------------------------------------------------ */
void __init op66_probe_initramfs(void);

static u64 op66_ird_phys;
static u64 op66_ird_size;
static u32 op66_ird_head;
static u32 op66_ird_head2;
static bool op66_ird_have;

static int __init op66_initrd_capture(void)
{
	struct device_node *chosen;
	u64 start = 0, end = 0;
	u32 s32, e32;
	const u8 *p;

	chosen = of_find_node_by_path("/chosen");
	if (!chosen)
		return 0;

	if (!of_property_read_u64(chosen, "linux,initrd-start", &start) &&
	    !of_property_read_u64(chosen, "linux,initrd-end", &end) && end > start) {
		op66_ird_have = true;
	} else if (!of_property_read_u32(chosen, "linux,initrd-start", &s32) &&
		   !of_property_read_u32(chosen, "linux,initrd-end", &e32) && e32 > s32) {
		start = s32;
		end = e32;
		op66_ird_have = true;
	}
	of_node_put(chosen);

	if (!op66_ird_have)
		return 0;

	op66_ird_phys = start;
	op66_ird_size = end - start;
	p = (const u8 *)__va((phys_addr_t)start);
	memcpy(&op66_ird_head, p, 4);
	memcpy(&op66_ird_head2, p + 4, 4);
	return 0;
}
rootfs_initcall(op66_initrd_capture);

/* called from init/main.c right after wait_for_initramfs() */
void __init op66_probe_initramfs(void)
{
	struct kstat st;
	int se, ea, m_lib, m_fs, m_bp, m_dbg;

	if (op66_ird_have)
		pr_warn("op66probe: initrd phys=0x%llx size=%llu head=%08x %08x\n",
			(unsigned long long)op66_ird_phys,
			(unsigned long long)op66_ird_size,
			op66_ird_head, op66_ird_head2);
	else
		pr_warn("op66probe: no initrd in /chosen (phys_initrd_size=%lu)\n",
			phys_initrd_size);

	se = init_stat("/init", &st, 0);
	ea = init_eaccess("/init");
	if (!se)
		pr_warn("op66probe: stat(/init) ok mode=%o uid=%u gid=%u size=%lld eaccess=%d\n",
			st.mode, st.uid.val, st.gid.val, (long long)st.size, ea);
	else
		pr_warn("op66probe: stat(/init) FAILED err=%d eaccess=%d\n", se, ea);

	/* frame 1 markers (vendor ramdisk) vs frame 2 markers (generic ramdisk) */
	m_lib = init_eaccess("/lib/modules");
	m_fs  = init_eaccess("/first_stage_ramdisk");
	m_bp  = init_eaccess("/system/etc/ramdisk/build.prop");
	m_dbg = init_eaccess("/debug_ramdisk");
	pr_warn("op66probe: frame1 lib/modules=%d first_stage=%d | frame2 build.prop=%d debug_ramdisk=%d\n",
		m_lib, m_fs, m_bp, m_dbg);
	pr_warn("op66probe: /initrd.image=%d (created only when the unpack returned an error)\n",
		init_eaccess("/initrd.image"));
}

static int __init op66_fbprintk_init(void)
{
	/* Leave the bootloader framebuffer intact until Android starts KMS. */
	if (!op66_enabled)
		return 0;

	op66_font = find_font("VGA8x16");
	if (!op66_font)
		op66_font = find_font("VGA8x8");
	if (!op66_font)
		return -ENODEV;
	op66_cw = op66_font->width ? op66_font->width : 8;
	op66_ch = op66_font->height ? op66_font->height : 16;
	op66_cols = FB_WIDTH / op66_cw;
	op66_rows = FB_HEIGHT / op66_ch;

	/* RAM that the kernel already maps: this cannot fail, unlike memremap() */
	op66_fb = (u32 *)phys_to_virt(FB_PHYS);
	if (!op66_fb)
		return -ENOMEM;

	/* optional compose buffer; if the allocation fails we draw straight into the row */
	op66_line = kzalloc(OP66_LINE_BYTES, GFP_KERNEL);

	op66_clear_screen();
	register_console(&op66_con);
	proc_create("op66log", 0444, NULL, &op66log_pops);

	return 0;
}
core_initcall(op66_fbprintk_init);
