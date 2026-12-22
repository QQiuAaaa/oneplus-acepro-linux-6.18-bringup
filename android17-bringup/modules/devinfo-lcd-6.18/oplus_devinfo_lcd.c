#include <linux/module.h>
#include <linux/proc_fs.h>
#include <linux/seq_file.h>

static struct proc_dir_entry *devinfo_dir;
static struct proc_dir_entry *lcd_entry;

static int lcd_devinfo_show(struct seq_file *m, void *v)
{
	seq_puts(m, "Device version:\t\t0x01\n");
	seq_puts(m, "Device manufacture:\tBOE1024\n");
	return 0;
}

static int __init oplus_devinfo_lcd_init(void)
{
	devinfo_dir = proc_mkdir("devinfo", NULL);
	if (!devinfo_dir)
		return -ENOMEM;

	lcd_entry = proc_create_single("lcd", 0444, devinfo_dir, lcd_devinfo_show);
	if (!lcd_entry) {
		proc_remove(devinfo_dir);
		return -ENOMEM;
	}

	pr_info("oplus_devinfo_lcd: registered /proc/devinfo/lcd (BOE1024)\n");
	return 0;
}

static void __exit oplus_devinfo_lcd_exit(void)
{
	proc_remove(lcd_entry);
	proc_remove(devinfo_dir);
}

module_init(oplus_devinfo_lcd_init);
module_exit(oplus_devinfo_lcd_exit);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("OPLUS /proc/devinfo/lcd provider for OnePlus Ace Pro 6.18");
