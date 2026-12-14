#!/system/bin/sh
echo "=== [1] Check new DTB nodes ==="
ls -ld /sys/firmware/devicetree/base/soc/spmi@c400000/pmic@3/qcom,pbs@1900 /sys/firmware/devicetree/base/soc/spmi@c400000/pmic@3/qcom,hv-haptics@f000 2>&1

echo "=== [2] Mount vendor_dlkm_a RO & load sdam + pbs + hv-haptics ==="
mkdir -p /tmp/dlkm-ro
mountpoint -q /tmp/dlkm-ro || mount -t ext4 -o ro,noload /dev/block/mapper/vendor_dlkm_a /tmp/dlkm-ro
grep -q "^nvmem_qcom_spmi_sdam " /proc/modules || insmod /tmp/dlkm-ro/lib/modules/nvmem_qcom-spmi-sdam.ko 2>&1 || true
insmod /tmp/qpnp-pbs.ko 2>&1
echo "pbs_rc=$?"
insmod /tmp/qcom-hv-haptics.ko 2>&1
echo "haptics_rc=$?"
sleep 1

echo "=== [3] Check dmesg ==="
dmesg | grep -iE 'pbs|haptic|vibrator|sdam|f000' | tail -n 35

echo "=== [4] Check /sys/class/qcom-haptics & /sys/class/leds/vibrator & input ==="
ls -la /sys/class/qcom-haptics/ /sys/class/leds/vibrator/ 2>&1
cat /sys/class/qcom-haptics/vibrator_type 2>&1
grep -H 'haptic' /sys/class/input/input*/name 2>&1 || true

echo "=== [5] Trigger 250ms test vibration via leds/vibrator ==="
if [ -w /sys/class/leds/vibrator/duration ] && [ -w /sys/class/leds/vibrator/activate ]; then
  echo 250 > /sys/class/leds/vibrator/duration
  echo 1 > /sys/class/leds/vibrator/activate
  echo "VIBRATE_TRIGGERED_LEDS"
elif [ -w /sys/class/leds/vibrator/brightness ]; then
  echo 255 > /sys/class/leds/vibrator/brightness
  sleep 1
  echo 0 > /sys/class/leds/vibrator/brightness
  echo "VIBRATE_TRIGGERED_BRIGHTNESS"
fi
