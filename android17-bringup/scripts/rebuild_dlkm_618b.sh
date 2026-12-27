#!/usr/bin/env bash
set -euo pipefail

AUTHOR_DIR=/mnt/d/Users/QQQiuAaaa/Downloads/oneplus_acepro_6.18_bootable_5img_20261215
OUT=/var/tmp/android17-6.18/out-gki
OOT=/home/qqqiuci/acepro-6.18/out_modules
WIN_OUT=/mnt/c/Users/QQQiuAaaa/.gemini/antigravity/scratch/acepro-bringup/out_images_merged
WORK=/tmp/pkg_dlkm_618b
TARGET_IMG="$WIN_OUT/vendor_dlkm_a_618b.img"

export PATH="/opt/android-ndk-r29/toolchains/llvm/prebuilt/linux-x86_64/bin:/home/qqqiuci/kernel_workspace/kernel_platform/prebuilts/kernel-build-tools/linux-x86/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
STRIP=$(which llvm-strip || which aarch64-linux-gnu-strip || echo strip)
KREL="6.18.39-4k-g2cacdafc53bc-dirty"

rm -rf "$WORK"
mkdir -p "$WORK/dlkm_root/lib/modules" "$WORK/dep_dlkm/lib/modules/$KREL"
DLKM_MODS="$WORK/dlkm_root/lib/modules"

declare -A INTREE_MAP OOT_MAP STAGE1_SET ADDED
while IFS= read -r p; do INTREE_MAP["$(basename "$p")"]="$p"; done < <(find "$OUT" -name '*.ko')
while IFS= read -r p; do OOT_MAP["$(basename "$p")"]="$p"; done < <(find "$OOT" -name '*.ko')

# Extract stage1 modules.load from our vendor_boot_a.img
python3 - "$WIN_OUT/vendor_boot_a.img" "$WORK/vboot_s1.load" << 'PY'
import sys, struct, subprocess, tempfile, os
d = open(sys.argv[1], "rb").read()
hdr_ver, page_size, k_addr, r_addr, vram_size = struct.unpack_from("<5I", d, 8)
hdr_size = struct.unpack_from("<I", d, 28+2048+20)[0]
off = (hdr_size + page_size - 1) // page_size * page_size
vram = d[off:off+vram_size]
cpio = subprocess.check_output(["lz4", "-d", "-c"], input=vram) if vram[:4] in (b"\x02\x21\x4c\x18", b"\x04\x22\x4d\x18") else vram
td = tempfile.mkdtemp(prefix="s1_")
subprocess.run(["cpio", "-idmu", "--quiet", "lib/modules/modules.load"], input=cpio, cwd=td, stderr=subprocess.DEVNULL)
open(sys.argv[2], "wb").write(open(os.path.join(td, "lib/modules/modules.load"), "rb").read())
PY

while IFS= read -r ko; do
  [ -z "$ko" ] && continue
  STAGE1_SET["$ko"]=1
  if [ -n "${INTREE_MAP[$ko]:-}" ]; then
    cp "${INTREE_MAP[$ko]}" "$DLKM_MODS/$ko"
    "$STRIP" --strip-debug "$DLKM_MODS/$ko"
  fi
done < "$WORK/vboot_s1.load"

> "$DLKM_MODS/modules.load"

add_mod() {
  local ko="$1"
  local src="$2"
  if [ -n "${ADDED[$ko]:-}" ] || [ -n "${STAGE1_SET[$ko]:-}" ]; then
    return
  fi
  cp "$src" "$DLKM_MODS/$ko"
  "$STRIP" --strip-debug "$DLKM_MODS/$ko"
  echo "$ko" >> "$DLKM_MODS/modules.load"
  ADDED["$ko"]=1
}

# 1. Early critical subsystems: Qualcomm frpc-adsprpc.ko (/dev/adsprpc-smd for ADSP+SLPI+CDSP!) + qcom_rmtfs_uio.ko (/dev/uio0 for rmt_storage/modem!) + /proc/devinfo/lcd + S3910 touch + WiFi ctrl + OPLUS sensors/NFC/FP + KGSL/Display/CHG
for ko in \
  oplus_devinfo_lcd.ko \
  frpc-adsprpc.ko \
  qcom_rmtfs_uio.ko \
  qcedev_dlkm.ko \
  icc-bwmon.ko \
  qrtr-mhi.ko cape_wifi_ctrl.ko \
  oplus_bsp_tp_notify.ko oplus_bsp_tp_comon.ko oplus_bsp_tp_syna_comnon.ko oplus_bsp_tp_tcm_S3910.ko \
  oplus_bsp_sensor_feedback.ko oplus_sensor.ko ssc_interact.ko \
  oplus_nfc.ko \
  oplus_fp_common.ko uff_fp_driver.ko \
  qpnp-pbs.ko qcom-hv-haptics.ko \
  camera.ko \
  leds-qcom-flash.ko \
  msm_video.ko \
  msm_kgsl.ko \
  msm.ko \
  panel-oneplus-rm692e5.ko \
  oplus_chg.ko; do
  if [ -n "${OOT_MAP[$ko]:-}" ]; then
    add_mod "$ko" "${OOT_MAP[$ko]}"
  elif [ -n "${INTREE_MAP[$ko]:-}" ]; then
    add_mod "$ko" "${INTREE_MAP[$ko]}"
  else
    echo "WARN: missing $ko"
  fi
done

# 2. All remaining author vendor_dlkm modules (excluding mainline snd-soc-wcd* and audio OOTs)
debugfs -R "cat /lib/modules/modules.load" "$AUTHOR_DIR/vendor_dlkm_a.img" 2>/dev/null > "$WORK/author_dlkm.load"
while IFS= read -r ko; do
  [ -z "$ko" ] && continue
  case "$ko" in
    fastrpc.ko|qcom-camss.ko|venus-core.ko|venus-dec.ko|venus-enc.ko|snd-soc-wcd*|regmap-sdw.ko|soundwire-bus.ko) continue ;;
    *_dlkm.ko|tfa98xx-v6_dlkm.ko) continue ;;
  esac
  if [ -n "${OOT_MAP[$ko]:-}" ]; then
    add_mod "$ko" "${OOT_MAP[$ko]}"
  elif [ -n "${INTREE_MAP[$ko]:-}" ]; then
    add_mod "$ko" "${INTREE_MAP[$ko]}"
  fi
done < "$WORK/author_dlkm.load"

# 3. 30x real-device-verified AudioReach + dual TFA9874 modules (machine_dlkm depends on audio_extend_dlkm!)
for ko in \
  q6_pdr_dlkm.ko q6_notifier_dlkm.ko snd_event_dlkm.ko gpr_dlkm.ko spf_core_dlkm.ko \
  adsp_loader_dlkm.ko audio_prm_dlkm.ko audpkt_ion_dlkm.ko audio_pkt_dlkm.ko q6_dlkm.ko \
  pinctrl_lpi_dlkm.ko swr_dlkm.ko swr_ctrl_dlkm.ko wcd_core_dlkm.ko \
  lpass_cdc_dlkm.ko lpass_cdc_va_macro_dlkm.ko lpass_cdc_tx_macro_dlkm.ko \
  lpass_cdc_rx_macro_dlkm.ko lpass_cdc_wsa_macro_dlkm.ko lpass_cdc_wsa2_macro_dlkm.ko \
  wcd9xxx_dlkm.ko mbhc_dlkm.ko wcd938x_slave_dlkm.ko wcd938x_dlkm.ko \
  wsa883x_dlkm.ko swr_dmic_dlkm.ko stub_dlkm.ko \
  tfa98xx-v6_dlkm.ko audio_extend_dlkm.ko machine_dlkm.ko; do
  add_mod "$ko" "${OOT_MAP[$ko]}"
done

# 3b. Copy 6x IPA/RMNET modules into /lib/modules/ (NOT into early modules.load; loaded by init.cape_618_modem.sh after MPSS boots)
for ko in ipa_fmwk.ko gsim.ko ipam.ko ipanetm.ko rmnet_ctl.ko rmnet_core.ko; do
  if [ -n "${OOT_MAP[$ko]:-}" ]; then
    cp "${OOT_MAP[$ko]}" "$DLKM_MODS/$ko"
    "$STRIP" --strip-debug "$DLKM_MODS/$ko"
  else
    echo "ERROR: missing IPA/RMNET module $ko" >&2
    exit 1
  fi
done

# 4. Copy author modules.options and generate depmod files
debugfs -R "cat /lib/modules/modules.options" "$AUTHOR_DIR/vendor_dlkm_a.img" 2>/dev/null > "$DLKM_MODS/modules.options"
cp "$DLKM_MODS/"*.ko "$WORK/dep_dlkm/lib/modules/$KREL/"
cp "$OUT/modules.builtin" "$OUT/modules.order" "$WORK/dep_dlkm/lib/modules/$KREL/" 2>/dev/null || true
depmod -b "$WORK/dep_dlkm" "$KREL"

sed 's|\([^: ]*\.ko\)|/vendor/lib/modules/\1|g' "$WORK/dep_dlkm/lib/modules/$KREL/modules.dep" > "$DLKM_MODS/modules.dep"
cp "$WORK/dep_dlkm/lib/modules/$KREL/modules.alias" "$DLKM_MODS/modules.alias"
awk 'NF >= 4 || /^#/' "$WORK/dep_dlkm/lib/modules/$KREL/modules.softdep" > "$DLKM_MODS/modules.softdep"

# Keep hci_uart.ko and ath11k_pci.ko enabled now that firmware is bundled in /lib/firmware
mkdir -p /mnt/author_dlkm
mountpoint -q /mnt/author_dlkm || mount -o loop,ro "$AUTHOR_DIR/vendor_dlkm_a.img" /mnt/author_dlkm
cp -a /mnt/author_dlkm/lib/firmware "$WORK/dlkm_root/lib/"

echo "Total .ko files on disk: $(ls "$DLKM_MODS/"*.ko | wc -l)"
echo "Total modules in modules.load: $(wc -l < "$DLKM_MODS/modules.load")"
grep -E 'fastrpc|ath11k|hci_uart|cape_wifi|qrtr-mhi' "$DLKM_MODS/modules.load" || true

# 5. Build ext2 image (exact size 159444992 bytes)
rm -f "$TARGET_IMG"
truncate -s 159444992 "$TARGET_IMG"
mke2fs -t ext2 -b 4096 -L vendor_dlkm -d "$WORK/dlkm_root" -O extent,64bit,large_file,huge_file -q -F "$TARGET_IMG"

# 6. Apply exact SELinux security.selinux to modules (vendor_file) and firmware (vendor_firmware_file)
CMD_FILE="$WORK/set_selinux.txt"
{
  echo 'ea_set / security.selinux "u:object_r:vendor_file:s0"'
  echo 'ea_set /lib security.selinux "u:object_r:vendor_file:s0"'
  echo 'ea_set /lib/modules security.selinux "u:object_r:vendor_file:s0"'
  debugfs -R "ls -p /lib/modules" "$TARGET_IMG" 2>/dev/null | awk -F/ 'NF>=6 && $6 != "." && $6 != ".." && $6 != "" {print "ea_set /lib/modules/" $6 " security.selinux \"u:object_r:vendor_file:s0\""}'
  (cd "$WORK/dlkm_root" && find lib/firmware | sort | while IFS= read -r rel; do
    echo "ea_set /$rel security.selinux \"u:object_r:vendor_firmware_file:s0\""
  done)
} > "$CMD_FILE"
debugfs -w -f "$CMD_FILE" "$TARGET_IMG" >/dev/null 2>&1

echo "=== Verify xattr & SHA-256 ==="
debugfs -R "ea_list /lib/modules/cape_wifi_ctrl.ko" "$TARGET_IMG" 2>/dev/null
debugfs -R "ea_list /lib/firmware/qca/hpbtfw21.tlv" "$TARGET_IMG" 2>/dev/null
debugfs -R "ea_list /lib/firmware/ath11k/WCN6855/hw2.1/amss.bin" "$TARGET_IMG" 2>/dev/null
sha256sum "$TARGET_IMG"
