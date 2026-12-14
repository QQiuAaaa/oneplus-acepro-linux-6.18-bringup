#!/system/bin/sh
echo "=== [1] Check audio DTB nodes ==="
ls -ld /sys/firmware/devicetree/base/soc/spf_core_platform \
       /sys/firmware/devicetree/base/soc/spf_core_platform/sound \
       /sys/firmware/devicetree/base/soc/remoteproc@3000000/glink-edge/qcom,gpr \
       /sys/firmware/devicetree/base/soc/geniqup@ac0000/i2c@a94000/tfa98xx@34 \
       /sys/firmware/devicetree/base/soc/geniqup@ac0000/i2c@a94000/tfa98xx@35 2>&1

echo "=== [2] Mount vendor_dlkm_a RO & load base glink/rproc deps ==="
mkdir -p /tmp/dlkm-ro
mountpoint -q /tmp/dlkm-ro || mount -t ext4 -o ro,noload /dev/block/mapper/vendor_dlkm_a /tmp/dlkm-ro
for m in qcom_glink.ko qcom_glink_smem.ko qcom_common.ko mdt_loader.ko qcom_pil_info.ko qcom_sysmon.ko qcom_q6v5.ko qcom_q6v5_pas.ko; do
  b=${m%.ko}
  grep -q "^${b} " /proc/modules || insmod "/tmp/dlkm-ro/lib/modules/$m" 2>&1 || true
done

echo "=== [3] Load 29 audio modules in strict dependency order ==="
ORDER="
q6_pdr_dlkm.ko
q6_notifier_dlkm.ko
snd_event_dlkm.ko
gpr_dlkm.ko
spf_core_dlkm.ko
adsp_loader_dlkm.ko
audio_prm_dlkm.ko
audio_pkt_dlkm.ko
audpkt_ion_dlkm.ko
q6_dlkm.ko
pinctrl_lpi_dlkm.ko
swr_dlkm.ko
swr_ctrl_dlkm.ko
wcd_core_dlkm.ko
lpass_cdc_dlkm.ko
lpass_cdc_va_macro_dlkm.ko
lpass_cdc_tx_macro_dlkm.ko
lpass_cdc_rx_macro_dlkm.ko
lpass_cdc_wsa_macro_dlkm.ko
lpass_cdc_wsa2_macro_dlkm.ko
wcd9xxx_dlkm.ko
mbhc_dlkm.ko
wcd938x_slave_dlkm.ko
wcd938x_dlkm.ko
wsa883x_dlkm.ko
swr_dmic_dlkm.ko
stub_dlkm.ko
tfa98xx-v6_dlkm.ko
machine_dlkm.ko
"
FAIL=0
for ko in $ORDER; do
  OUT=$(insmod "/tmp/audio_kos/$ko" 2>&1)
  RC=$?
  if [ "$RC" -ne 0 ]; then
    echo "FAIL ($RC): $ko -> $OUT"
    FAIL=$((FAIL+1))
  else
    echo "OK: $ko"
  fi
done
echo "=== LOAD SUMMARY: FAIL=$FAIL ==="
sleep 1

echo "=== [4] dmesg (tfa98xx / wcd938x / lpass / gpr / spf / sound / waipio) ==="
dmesg | grep -iE 'tfa98|wcd938|lpass|swr|gpr|spf|waipio|asoc|audio_pkt|pinctrl-lpi|Unresolved' | tail -n 55

echo "=== [5] /proc/asound/cards & /dev/snd ==="
cat /proc/asound/cards 2>&1
ls -la /dev/snd/ 2>&1
