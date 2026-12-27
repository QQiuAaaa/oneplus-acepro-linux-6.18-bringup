#!/usr/bin/env bash
set -euo pipefail

KDIR=/var/tmp/android17-6.18
OUT=$KDIR/out-gki
MODDIR=/var/tmp/icc_bwmon_mod
export PATH="/var/tmp/android17-6.18/out-gki/scripts/dtc:/opt/android-ndk-r29/toolchains/llvm/prebuilt/linux-x86_64/bin:/home/qqqiuci/kernel_workspace/kernel_platform/prebuilts/kernel-build-tools/linux-x86/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

# 1. Copy upstream icc-bwmon.c and add /sys/devices/system/cpu/bus_dcvs/{DDR,LLCC}/cur_freq sysfs bridge
rm -rf "$MODDIR"
mkdir -p "$MODDIR"
cp "$KDIR/drivers/soc/qcom/icc-bwmon.c" "$MODDIR/icc-bwmon.c"
cp "$KDIR/drivers/soc/qcom/trace_icc-bwmon.h" "$MODDIR/trace_icc-bwmon.h"

python3 - << 'PY'
p = "/var/tmp/icc_bwmon_mod/icc-bwmon.c"
s = open(p).read()

# Add #include <linux/cpu.h>
s = s.replace("#include <linux/bitfield.h>", "#include <linux/bitfield.h>\n#include <linux/cpu.h>", 1)

# Add bus_dcvs sysfs bridge right before bwmon_probe()
sysfs_bridge = """
static struct kobject *g_bus_dcvs_kobj;
static struct kobject *g_ddr_kobj;
static struct kobject *g_llcc_kobj;
static struct icc_bwmon *g_ddr_bwmon;
static struct icc_bwmon *g_llcc_bwmon;

static ssize_t ddr_cur_freq_show(struct kobject *kobj, struct kobj_attribute *attr, char *buf)
{
\tunsigned int kbps = g_ddr_bwmon ? READ_ONCE(g_ddr_bwmon->current_kbps) : 0;
\treturn sysfs_emit(buf, "%u\\n", kbps / 4);
}

static ssize_t ddr_avail_freq_show(struct kobject *kobj, struct kobj_attribute *attr, char *buf)
{
\treturn sysfs_emit(buf, "547000 768000 1555000 1708000 2092000 2736000 3196000\\n");
}

static ssize_t llcc_cur_freq_show(struct kobject *kobj, struct kobj_attribute *attr, char *buf)
{
\tunsigned int kbps = g_llcc_bwmon ? READ_ONCE(g_llcc_bwmon->current_kbps) : 0;
\treturn sysfs_emit(buf, "%u\\n", kbps / 16);
}

static ssize_t llcc_avail_freq_show(struct kobject *kobj, struct kobj_attribute *attr, char *buf)
{
\treturn sysfs_emit(buf, "300000 466000 600000 806000 933000 1066000\\n");
}

static struct kobj_attribute ddr_cur_freq_attr = __ATTR(cur_freq, 0444, ddr_cur_freq_show, NULL);
static struct kobj_attribute ddr_avail_freq_attr = __ATTR(available_frequencies, 0444, ddr_avail_freq_show, NULL);
static struct kobj_attribute llcc_cur_freq_attr = __ATTR(cur_freq, 0444, llcc_cur_freq_show, NULL);
static struct kobj_attribute llcc_avail_freq_attr = __ATTR(available_frequencies, 0444, llcc_avail_freq_show, NULL);

static void bwmon_register_bus_dcvs_sysfs(struct icc_bwmon *bwmon)
{
\tstruct device *cpu0 = get_cpu_device(0);
\tif (!g_bus_dcvs_kobj && cpu0 && cpu0->kobj.parent)
\t\tg_bus_dcvs_kobj = kobject_create_and_add("bus_dcvs", cpu0->kobj.parent);
\tif (!g_bus_dcvs_kobj)
\t\treturn;

\tif (of_device_is_compatible(bwmon->dev->of_node, "qcom,sc7280-llcc-bwmon")) {
\t\tg_ddr_bwmon = bwmon;
\t\tif (!g_ddr_kobj) {
\t\t\tg_ddr_kobj = kobject_create_and_add("DDR", g_bus_dcvs_kobj);
\t\t\tif (g_ddr_kobj) {
\t\t\t\tWARN_ON(sysfs_create_file(g_ddr_kobj, &ddr_cur_freq_attr.attr));
\t\t\t\tWARN_ON(sysfs_create_file(g_ddr_kobj, &ddr_avail_freq_attr.attr));
\t\t\t}
\t\t}
\t} else {
\t\tg_llcc_bwmon = bwmon;
\t\tif (!g_llcc_kobj) {
\t\t\tg_llcc_kobj = kobject_create_and_add("LLCC", g_bus_dcvs_kobj);
\t\t\tif (g_llcc_kobj) {
\t\t\t\tWARN_ON(sysfs_create_file(g_llcc_kobj, &llcc_cur_freq_attr.attr));
\t\t\t\tWARN_ON(sysfs_create_file(g_llcc_kobj, &llcc_avail_freq_attr.attr));
\t\t\t}
\t\t}
\t}
}

"""
assert "static int bwmon_probe(" in s
s = s.replace("static int bwmon_probe(", sysfs_bridge + "static int bwmon_probe(", 1)

# Call bwmon_register_bus_dcvs_sysfs(bwmon) right after bwmon_start(bwmon)
old_start = "\tplatform_set_drvdata(pdev, bwmon);\n\tbwmon_start(bwmon);\n\n\treturn 0;"
new_start = "\tplatform_set_drvdata(pdev, bwmon);\n\tbwmon_start(bwmon);\n\tbwmon_register_bus_dcvs_sysfs(bwmon);\n\tdev_info(dev, \"bwmon started (min=%u max=%u kBps)\\n\", bwmon->min_bw_kbps, bwmon->max_bw_kbps);\n\n\treturn 0;"
assert old_start in s
s = s.replace(old_start, new_start, 1)

open(p, "w").write(s)
print("Patched icc-bwmon.c with bus_dcvs sysfs bridge OK")
PY

cat > "$MODDIR/Makefile" << 'EOF'
ccflags-y += -I$(src)
obj-m += icc-bwmon.o
EOF

make -C "$KDIR" O="$OUT" ARCH=arm64 LLVM=1 LLVM_IAS=1 M="$MODDIR" modules -j$(nproc)
cp "$MODDIR/icc-bwmon.ko" /home/qqqiuci/acepro-6.18/out_modules/icc-bwmon.ko
ls -lh /home/qqqiuci/acepro-6.18/out_modules/icc-bwmon.ko
modinfo /home/qqqiuci/acepro-6.18/out_modules/icc-bwmon.ko | grep -E "depends|vermagic"

# 2. Patch DDR & LLCC BWMON nodes into current vendor_boot_a.img DTB
MKBOOT=/home/qqqiuci/kernel_workspace/kernel_platform/tools/mkbootimg/mkbootimg.py
UNPACK=/home/qqqiuci/kernel_workspace/kernel_platform/tools/mkbootimg/unpack_bootimg.py
WIN_OUT=/mnt/c/Users/QQQiuAaaa/.gemini/antigravity/scratch/acepro-bringup/out_images_merged
WORK=/tmp/vboot_bwmon_patch

rm -rf "$WORK"
mkdir -p "$WORK/unp"
python3 "$UNPACK" --boot_img "$WIN_OUT/vendor_boot_a.img" --out "$WORK/unp" > "$WORK/unp_info.txt"
dtc -I dtb -O dts -o "$WORK/live.dts" "$WORK/unp/dtb" 2>/dev/null

python3 - << 'PY'
import re
p = "/tmp/vboot_bwmon_patch/live.dts"
s = open(p).read()

# Verify mc_virt (0x2f) and gem_noc (0x46) phandles dynamically
m_mc = re.search(r'compatible\s*=\s*"qcom,sm8450-mc-virt";[^}]*phandle\s*=\s*<(0x[0-9a-fA-F]+)>;', s)
m_gn = re.search(r'compatible\s*=\s*"qcom,sm8450-gem-noc";[^}]*phandle\s*=\s*<(0x[0-9a-fA-F]+)>;', s)
assert m_mc and m_gn, "mc_virt or gem_noc not found"
mc_ph = m_mc.group(1)
gn_ph = m_gn.group(1)
phs = [int(x, 16) for x in re.findall(r'phandle\s*=\s*<0x([0-9a-fA-F]+)>;', s)]
ph_ddr = f"0x{max(phs)+1:x}"
ph_cpu = f"0x{max(phs)+2:x}"
print(f"mc_virt={mc_ph}, gem_noc={gn_ph}, opp_ddr={ph_ddr}, opp_cpu={ph_cpu}")

# Check interrupt-cells of GIC
m_gic = re.search(r'interrupt-controller@17a00000\s*\{[^}]*#interrupt-cells\s*=\s*<(0x[0-9a-fA-F]+)>;', s)
icells = int(m_gic.group(1), 16) if m_gic else 3
print(f"GIC #interrupt-cells = {icells}")
irq_ddr = "<0x00 0x51 0x04>" if icells == 3 else "<0x00 0x51 0x04 0x00>"
irq_cpu = "<0x00 0x245 0x04>" if icells == 3 else "<0x00 0x245 0x04 0x00>"

# Insert right before crypto@1dfa000 inside soc@0
anchor = "\t\tcrypto@1dfa000 {"
assert anchor in s, "crypto@1dfa000 anchor not found"

bwmon_nodes = f"""\t\tpmu@19091000 {{
\t\t\tcompatible = "qcom,sc7280-llcc-bwmon";
\t\t\treg = <0x00 0x19091000 0x00 0x1000>;
\t\t\tinterrupts = {irq_ddr};
\t\t\tinterconnects = <{mc_ph} 0x00 0x03 {mc_ph} 0x01 0x03>;
\t\t\toperating-points-v2 = <{ph_ddr}>;

\t\t\topp-table {{
\t\t\t\tcompatible = "operating-points-v2";
\t\t\t\tphandle = <{ph_ddr}>;

\t\t\t\topp-0 {{ opp-peak-kBps = <2188000>; }};
\t\t\t\topp-1 {{ opp-peak-kBps = <3072000>; }};
\t\t\t\topp-2 {{ opp-peak-kBps = <6220000>; }};
\t\t\t\topp-3 {{ opp-peak-kBps = <6832000>; }};
\t\t\t\topp-4 {{ opp-peak-kBps = <8368000>; }};
\t\t\t\topp-5 {{ opp-peak-kBps = <10944000>; }};
\t\t\t\topp-6 {{ opp-peak-kBps = <12784000>; }};
\t\t\t}};
\t\t}};

\t\tpmu@190b6400 {{
\t\t\tcompatible = "qcom,sm8550-cpu-bwmon", "qcom,sdm845-bwmon";
\t\t\treg = <0x00 0x190b6400 0x00 0x600>;
\t\t\tinterrupts = {irq_cpu};
\t\t\tinterconnects = <{gn_ph} 0x02 0x03 {gn_ph} 0x0c 0x03>;
\t\t\toperating-points-v2 = <{ph_cpu}>;

\t\t\topp-table {{
\t\t\t\tcompatible = "operating-points-v2";
\t\t\t\tphandle = <{ph_cpu}>;

\t\t\t\topp-0 {{ opp-peak-kBps = <4800000>; }};
\t\t\t\topp-1 {{ opp-peak-kBps = <7456000>; }};
\t\t\t\topp-2 {{ opp-peak-kBps = <9600000>; }};
\t\t\t\topp-3 {{ opp-peak-kBps = <12896000>; }};
\t\t\t\topp-4 {{ opp-peak-kBps = <14928000>; }};
\t\t\t\topp-5 {{ opp-peak-kBps = <17056000>; }};
\t\t\t}};
\t\t}};

"""

if "pmu@19091000" not in s:
    s = s.replace(anchor, bwmon_nodes + anchor, 1)
    open(p, "w").write(s)
    print("Added pmu@19091000 (DDR bwmon) & pmu@190b6400 (LLCC bwmon) to DTB")
PY

dtc -I dts -O dtb -o "$WORK/new_dtb" "$WORK/live.dts" 2>/dev/null
VRAM=$(ls "$WORK/unp"/vendor_ramdisk* | head -n 1)
CMDLINE=$(grep '^vendor command line args:' "$WORK/unp_info.txt" | sed 's/^vendor command line args: //')

python3 "$MKBOOT" \
    --header_version 4 \
    --pagesize 0x00001000 \
    --base 0x00000000 \
    --kernel_offset 0x00008000 \
    --ramdisk_offset 0x01000000 \
    --tags_offset 0x00000100 \
    --dtb_offset 0x0000000001f00000 \
    --vendor_cmdline "$CMDLINE" \
    --board '' \
    --dtb "$WORK/new_dtb" \
    --vendor_bootconfig "$WORK/unp/bootconfig" \
    --ramdisk_type 1 \
    --ramdisk_name '' \
    --vendor_ramdisk_fragment "$VRAM" \
    --vendor_boot "$WIN_OUT/vendor_boot_a.img"

sha256sum "$WIN_OUT/vendor_boot_a.img"
