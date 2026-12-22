#!/usr/bin/env bash
set -euo pipefail

export PATH="/opt/android-ndk-r29/toolchains/llvm/prebuilt/linux-x86_64/bin:/home/qqqiuci/kernel_workspace/kernel_platform/prebuilts/kernel-build-tools/linux-x86/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

KSRC=/var/tmp/android17-6.18
KOUT=/var/tmp/android17-6.18/out-gki
BAK=/mnt/c/Users/QQQiuAaaa/.gemini/antigravity/scratch/acepro-bringup/device_backup_a
OUT_IMG=/home/qqqiuci/acepro-6.18/out_images
WIN_IMG=/mnt/c/Users/QQQiuAaaa/.gemini/antigravity/scratch/acepro-bringup/out_images
OUT_MODS=/home/qqqiuci/acepro-6.18/out_modules
FULL_DTB=/home/qqqiuci/acepro-6.18/out_dtbs/sm8450-cape-full.dtb
WORK=/dev/shm/pkg_618

rm -rf "$WORK"
mkdir -p "$WORK/mod_install" "$WORK/flat_mods" "$WORK/vram_root" "$WORK/dlkm_root/lib/modules" "$OUT_IMG" "$WIN_IMG"

echo "=== [1] Collecting all 6.18 in-tree + 37 out-of-tree modules ==="
make -C "$KSRC" O="$KOUT" ARCH=arm64 LLVM=1 LLVM_IAS=1 \
    INSTALL_MOD_PATH="$WORK/mod_install" INSTALL_MOD_STRIP=1 modules_install >/dev/null

KREL=$(ls "$WORK/mod_install/lib/modules/" | head -n 1)
echo "Kernel release: $KREL"

# Flatten all in-tree .ko into flat_mods (excluding kunit tests & 7 conflicting mainline audio modules)
CONFLICT_MAINLINE="regmap-sdw.ko soundwire-bus.ko snd-soc-wcd-classh.ko snd-soc-wcd-common.ko snd-soc-wcd-mbhc.ko snd-soc-wcd938x-sdw.ko snd-soc-wcd938x.ko"
find "$WORK/mod_install/lib/modules/$KREL/kernel" -name '*.ko' | while read -r ko; do
    base=$(basename "$ko")
    case " $CONFLICT_MAINLINE " in
        *" $base "*) continue ;;
    esac
    case "$base" in
        *kunit*|*test*.ko) continue ;;
    esac
    cp "$ko" "$WORK/flat_mods/$base"
done

# Copy all 37 out-of-tree 6.18 modules (KGSL, 30 Audio, NFC, 3 Sensors, 2 Fingerprint)
cp "$OUT_MODS"/kgsl/*.ko "$WORK/flat_mods/"
cp "$OUT_MODS"/audio/*.ko "$WORK/flat_mods/"
cp "$OUT_MODS"/nfc/*.ko "$WORK/flat_mods/"
cp "$OUT_MODS"/sensors/*.ko "$WORK/flat_mods/"
cp "$OUT_MODS"/fingerprint/*.ko "$WORK/flat_mods/"

echo "Total flattened 6.18 modules: $(ls "$WORK/flat_mods"/*.ko | wc -l)"

# Build depmod metadata
mkdir -p "$WORK/depmod_stage/lib/modules/$KREL"
cp "$WORK/flat_mods"/*.ko "$WORK/depmod_stage/lib/modules/$KREL/"
cp "$KOUT/modules.builtin" "$KOUT/modules.order" "$WORK/depmod_stage/lib/modules/$KREL/" 2>/dev/null || true
depmod -b "$WORK/depmod_stage" "$KREL"

# Convert modules.dep paths to /lib/modules/<name>.ko format for Android modprobe
sed -E 's|^([^:]+):|/\1:|; s|([[:space:]])([^[:space:]]+\.ko)|\1/\2|g' \
    "$WORK/depmod_stage/lib/modules/$KREL/modules.dep" > "$WORK/flat_mods/modules.dep"
cp "$WORK/depmod_stage/lib/modules/$KREL/modules.alias" \
   "$WORK/depmod_stage/lib/modules/$KREL/modules.softdep" \
   "$WORK/flat_mods/" 2>/dev/null || true

# Generate curated modules.load (boot-critical first-stage modules first)
cat > "$WORK/flat_mods/modules.load.stage1" <<'EOF'
qcom_pdc.ko
clk-rpmh.ko
gcc-sm8450.ko
pinctrl-sm8450.ko
pinctrl-spmi-gpio.ko
pinctrl-spmi-mpp.ko
qcom-spmi-pmic.ko
spmi-pmic-arb.ko
qcom-rpmh-regulator.ko
qcom_spmi-regulator.ko
rpmhpd.ko
icc-rpmh.ko
qnoc-sm8450.ko
qcom-aoss.ko
reset-qcom-aoss.ko
reset-qcom-pdc.ko
llcc-qcom.ko
qcom_gpi.ko
i2c-qcom-geni.ko
spi-geni-qcom.ko
qcom-ice.ko
ufs_qcom.ko
qcom_glink.ko
qcom_glink_smem.ko
qcom_glink_rpm.ko
qcom_common.ko
mdt_loader.ko
qcom_pil_info.ko
qcom_sysmon.ko
qcom_q6v5.ko
qcom_q6v5_pas.ko
pmic_glink.ko
pmic_glink_altmode.ko
ucsi_glink.ko
dispcc-sm8450.ko
gpucc-sm8450.ko
panel-oneplus-rm692e5.ko
msm.ko
pm8941-pwrkey.ko
reboot-mode.ko
nvmem-reboot-mode.ko
nvmem_qcom-spmi-sdam.ko
qcom-pon.ko
rtc-pm8xxx.ko
EOF

# Keep only modules that actually exist in flat_mods
: > "$WORK/flat_mods/modules.load"
while read -r m; do
    [ -f "$WORK/flat_mods/$m" ] && echo "$m" >> "$WORK/flat_mods/modules.load"
done < "$WORK/flat_mods/modules.load.stage1"
rm -f "$WORK/flat_mods/modules.load.stage1"

echo "=== [2] Repacking boot_618.img (v4 header + 6.18 Image + original Android 17 ramdisk) ==="
python3 - "$BAK/boot_a_bak.img" "$KOUT/arch/arm64/boot/Image" "$OUT_IMG/boot_618.img" <<'PY'
import sys, struct, hashlib
bak_p, img_p, out_p = sys.argv[1:]
bak = open(bak_p, "rb").read()
new_k = open(img_p, "rb").read()
page = 4096
def align(x, a=page): return (x + a - 1) & ~(a - 1)

old_ksz, rsz, osv, hsz = struct.unpack_from("<4I", bak, 8)
old_k_off = align(hsz)
old_r_off = old_k_off + align(old_ksz)
ramdisk = bak[old_r_off:old_r_off + rsz]

hdr = bytearray(bak[:old_k_off])
struct.pack_into("<I", hdr, 8, len(new_k))

out = bytearray()
out.extend(hdr)
out.extend(new_k)
out.extend(b"\x00" * (align(len(new_k)) - len(new_k)))
out.extend(ramdisk)
out.extend(b"\x00" * (align(len(ramdisk)) - len(ramdisk)))
# Pad to exact partition size (192 MiB)
if len(out) < len(bak):
    out.extend(b"\x00" * (len(bak) - len(out)))
open(out_p, "wb").write(out)
print(f"Wrote {out_p}: size={len(out)} kernel={len(new_k)} ramdisk={len(ramdisk)} sha256={hashlib.sha256(out).hexdigest()}")
PY

echo "=== [3] Repacking vendor_boot_618.img (6.18 stage1 ramdisk + sm8450-cape-full.dtb) ==="
# Extract original vendor_ramdisk, replace lib/modules with 6.18 stage1 modules, re-compress LZ4 legacy
python3 - "$BAK/vendor_boot_a_bak.img" "$WORK/orig_vram.lz4" <<'PY'
import sys, struct
data = open(sys.argv[1], "rb").read()
vver, page_size, kaddr, raddr, vram_size = struct.unpack_from("<5I", data, 8)
vhdr_sz, dtb_sz = struct.unpack_from("<2I", data, 2096)
def align(x, a=page_size): return (x + a - 1) & ~(a - 1)
off_ram = align(vhdr_sz)
open(sys.argv[2], "wb").write(data[off_ram:off_ram + vram_size])
PY

lz4 -d -f "$WORK/orig_vram.lz4" "$WORK/orig_vram.cpio"
(cd "$WORK/vram_root" && cpio -idmu --no-absolute-filenames -F "$WORK/orig_vram.cpio" 2>/dev/null)
rm -rf "$WORK/vram_root/lib/modules"
mkdir -p "$WORK/vram_root/lib/modules"
# Put boot-critical + all 6.18 modules metadata in vendor_ramdisk
while read -r m; do
    cp "$WORK/flat_mods/$m" "$WORK/vram_root/lib/modules/"
done < "$WORK/flat_mods/modules.load"
# Also copy depmod files for stage1
mkdir -p "$WORK/vram_dep/lib/modules/$KREL"
cp "$WORK/vram_root/lib/modules"/*.ko "$WORK/vram_dep/lib/modules/$KREL/"
cp "$KOUT/modules.builtin" "$KOUT/modules.order" "$WORK/vram_dep/lib/modules/$KREL/" 2>/dev/null || true
depmod -b "$WORK/vram_dep" "$KREL"
sed -E 's|^([^:]+):|/\1:|; s|([[:space:]])([^[:space:]]+\.ko)|\1/\2|g' \
    "$WORK/vram_dep/lib/modules/$KREL/modules.dep" > "$WORK/vram_root/lib/modules/modules.dep"
cp "$WORK/vram_dep/lib/modules/$KREL/modules.alias" \
   "$WORK/vram_dep/lib/modules/$KREL/modules.softdep" \
   "$WORK/vram_root/lib/modules/" 2>/dev/null || true
cp "$WORK/flat_mods/modules.load" "$WORK/vram_root/lib/modules/modules.load"
cp "$WORK/flat_mods/modules.load" "$WORK/vram_root/lib/modules/modules.load.recovery"

(cd "$WORK/vram_root" && find . | sort | cpio -o -H newc --quiet > "$WORK/new_vram.cpio")
lz4 -l -9 -f "$WORK/new_vram.cpio" "$WORK/new_vram.lz4"

python3 - "$BAK/vendor_boot_a_bak.img" "$WORK/new_vram.lz4" "$FULL_DTB" "$OUT_IMG/vendor_boot_618.img" <<'PY'
import sys, struct, hashlib
bak_p, vram_p, dtb_p, out_p = sys.argv[1:]
bak = open(bak_p, "rb").read()
new_vram = open(vram_p, "rb").read()
new_dtb = open(dtb_p, "rb").read()

vver, page_size, kaddr, raddr, old_vram_sz = struct.unpack_from("<5I", bak, 8)
vhdr_sz, old_dtb_sz = struct.unpack_from("<2I", bak, 2096)
vtbl_sz, vtbl_num, vtbl_esz, bcfg_sz = struct.unpack_from("<4I", bak, 2112)
def align(x, a=page_size): return (x + a - 1) & ~(a - 1)

off_ram = align(vhdr_sz)
off_dtb = off_ram + align(old_vram_sz)
off_tbl = off_dtb + align(old_dtb_sz)
off_bcfg = off_tbl + align(vtbl_sz)

hdr = bytearray(bak[:off_ram])
tbl = bytearray(bak[off_tbl:off_tbl + vtbl_sz])
bcfg = bak[off_bcfg:off_bcfg + bcfg_sz]

# Ensure g_serial.enable=0 is in cmdline (at offset 28, len 2048)
cmd = hdr[28:28+2048].split(b"\x00")[0].decode("utf-8", "ignore")
if "g_serial.enable=0" not in cmd:
    cmd = (cmd + " g_serial.enable=0").strip()
cmd_b = cmd.encode("utf-8")[:2047]
hdr[28:28+2048] = cmd_b + b"\x00" * (2048 - len(cmd_b))

# Update vram_size (offset 24) and dtb_size (offset 2100)
struct.pack_into("<I", hdr, 24, len(new_vram))
struct.pack_into("<I", hdr, 2100, len(new_dtb))

# Update vendor_ramdisk_table entry 0: ramdisk_size at offset 0, ramdisk_offset at offset 4
if len(tbl) >= 8:
    struct.pack_into("<II", tbl, 0, len(new_vram), 0)

out = bytearray()
out.extend(hdr)
out.extend(new_vram)
out.extend(b"\x00" * (align(len(new_vram)) - len(new_vram)))
out.extend(new_dtb)
out.extend(b"\x00" * (align(len(new_dtb)) - len(new_dtb)))
out.extend(tbl)
out.extend(b"\x00" * (align(len(tbl)) - len(tbl)))
out.extend(bcfg)
out.extend(b"\x00" * (align(len(bcfg)) - len(bcfg)))
if len(out) < len(bak):
    out.extend(b"\x00" * (len(bak) - len(out)))
open(out_p, "wb").write(out)
print(f"Wrote {out_p}: size={len(out)} vram={len(new_vram)} dtb={len(new_dtb)} sha256={hashlib.sha256(out).hexdigest()}")
PY

echo "=== [4] Building vendor_dlkm_618.img (ext4 with ALL 6.18 modules + e2fsck) ==="
cp "$WORK/flat_mods"/*.ko "$WORK/dlkm_root/lib/modules/"
cp "$WORK/flat_mods/modules.dep" "$WORK/flat_mods/modules.alias" "$WORK/flat_mods/modules.softdep" "$WORK/flat_mods/modules.load" "$WORK/dlkm_root/lib/modules/" 2>/dev/null || true
echo "options msm op66_early_drm_client=1" > "$WORK/dlkm_root/lib/modules/modules.options"

# Create 152 MiB ext4 image using mke2fs -d
dd if=/dev/zero of="$OUT_IMG/vendor_dlkm_618.img" bs=1M count=152 status=none
mke2fs -t ext4 -L vendor_dlkm -b 4096 -d "$WORK/dlkm_root" "$OUT_IMG/vendor_dlkm_618.img" >/dev/null
e2fsck -fn "$OUT_IMG/vendor_dlkm_618.img"

# Also bundle a tar.gz of all 37 out-of-tree modules + test scripts for easy adb push / Recovery insmod
tar -czf "$OUT_IMG/cape_618_oot_modules.tar.gz" -C "$OUT_MODS" kgsl audio nfc sensors fingerprint
cp "$OUT_IMG"/* "$WIN_IMG/"

echo "=== [5] Final packaged artifacts ==="
ls -lh "$OUT_IMG/"
sha256sum "$OUT_IMG"/*
