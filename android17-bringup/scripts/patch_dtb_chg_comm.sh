#!/usr/bin/env bash
set -euo pipefail

export PATH="/var/tmp/android17-6.18/out-gki/scripts/dtc:/opt/android-ndk-r29/toolchains/llvm/prebuilt/linux-x86_64/bin:/home/qqqiuci/kernel_workspace/kernel_platform/prebuilts/kernel-build-tools/linux-x86/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
MKBOOT=/home/qqqiuci/kernel_workspace/kernel_platform/tools/mkbootimg/mkbootimg.py
UNPACK=/home/qqqiuci/kernel_workspace/kernel_platform/tools/mkbootimg/unpack_bootimg.py
WIN_OUT=/mnt/c/Users/QQQiuAaaa/.gemini/antigravity/scratch/acepro-bringup/out_images_merged
CUR_VBOOT="$WIN_OUT/vendor_boot_a.img"
WORK=/tmp/vboot_chg_comm

rm -rf "$WORK"
mkdir -p "$WORK/unp"
python3 "$UNPACK" --boot_img "$CUR_VBOOT" --out "$WORK/unp" > "$WORK/unp_info.txt"
cat "$WORK/unp_info.txt"

dtc -I dtb -O dts -o "$WORK/live.dts" "$WORK/unp/dtb" 2>/dev/null

python3 - << 'PY'
p = "/tmp/vboot_chg_comm/live.dts"
s = open(p).read()

# 1. Add pm8350-hot-pocket-therm@146 under adc@3100 (phandle = <0x14d>)
adc_anchor = """\t\t\t\t\tusb-temp@14a {"""
adc_add = """\t\t\t\t\tpm8350-hot-pocket-therm@146 {
\t\t\t\t\t\treg = <0x146>;
\t\t\t\t\t\tlabel = "pm8350_hot_pocket_therm";
\t\t\t\t\t\tqcom,pre-scaling = <0x01 0x01>;
\t\t\t\t\t\tqcom,ratiometric;
\t\t\t\t\t\tqcom,hw-settle-time = <0xc8>;
\t\t\t\t\t};

"""
assert adc_anchor in s, "adc_anchor not found"
if "pm8350-hot-pocket-therm@146" not in s:
    s = s.replace(adc_anchor, adc_add + adc_anchor, 1)
    print("Added pm8350-hot-pocket-therm@146 under adc@3100")

# 2. Add oplus,common-charge node right before battery-charger
chg_anchor = """\tbattery-charger {"""
chg_add = """\toplus,common-charge {
\t\tstatus = "ok";
\t\tcompatible = "oplus,common-charge";
\t\tio-channels = <0x14d 0x146>;
\t\tio-channel-names = "pm8350_hot_pocket_therm";
\t\toplus,skin_temp_chan = "pm8350_hot_pocket_therm";
\t\toplus,check-batt-full-by-sw;
\t\toplus,fv-offset-voltage-mv = <0x32>;
\t\toplus,sw-iterm-ma = <0x73>;
\t\toplus,full-count-sw-num = <0x02>;
\t\toplus,batt-uv-mv = <0x9c4>;
\t\toplus,batt-ov-mv = <0x1356>;
\t\toplus,batt-oc-ma = <0x1964>;
\t\toplus,batt-ovd-mv = <0x3e8>;
\t\toplus,batt-curr-limit-thr-mv = <0x1388>;
\t\toplus,batt-them-thr = <0xffffff9c 0x00 0x32 0x78 0xa0 0x190 0x1b8 0x212>;
\t\toplus,vbatmax-mv = <0x00 0x1153 0x1153 0x1153 0x1153 0x1153 0x1153 0x1022 0x00>;
\t\toplus,ffc-temp-thr = <0x78 0x15e 0x190>;
\t\toplus,usb-ffc-step-max = <0x01>;
\t\toplus,usb-ffc-fv-mv = <0x1194>;
\t\toplus,usb-ffc-fv-cutoff-mv = <0x115d>;
\t\toplus,usb-ffc-fcc-ma = <0x15e 0x190>;
\t\toplus,usb-ffc-fcc-cutoff-ma = <0x12c 0x15e>;
\t\toplus,wls-ffc-step-max = <0x02>;
\t\toplus,wls-ffc-fv-mv = <0x1194 0x1194>;
\t\toplus,wls-ffc-fv-cutoff-mv = <0x115d 0x1153>;
\t\toplus,wls-ffc-icl-ma = <0x320 0x320 0x226 0x226>;
\t\toplus,wls-ffc-fcc-ma = <0x226 0x226 0x15e 0x15e>;
\t\toplus,wls-ffc-fcc-cutoff-ma = <0x190 0x190 0xc8 0xc8>;
\t\toplus,wls-vbatdet-mv = <0x00 0x1027 0x108b 0x10ef 0x10ef 0x10ef 0x10ef 0xfbe 0x00>;
\t};

"""
assert chg_anchor in s, "chg_anchor not found"
if "oplus,common-charge" not in s:
    s = s.replace(chg_anchor, chg_add + chg_anchor, 1)
    print("Added oplus,common-charge node")

open(p, "w").write(s)
PY

dtc -I dts -O dtb -o "$WORK/new_dtb" "$WORK/live.dts" 2>/dev/null
ls -la "$WORK/unp/dtb" "$WORK/new_dtb"

VRAM=$(ls "$WORK/unp"/vendor_ramdisk* | head -n 1)
CMDLINE=$(grep '^vendor command line args:' "$WORK/unp_info.txt" | sed 's/^vendor command line args: //')
echo "CMDLINE=$CMDLINE"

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

ls -lh "$WIN_OUT/vendor_boot_a.img"
sha256sum "$WIN_OUT/vendor_boot_a.img"
