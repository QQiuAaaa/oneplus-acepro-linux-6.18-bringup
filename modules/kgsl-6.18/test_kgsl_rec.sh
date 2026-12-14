#!/system/bin/sh
echo "=== [1] Mount vendor_a & vendor_dlkm_a RO ==="
mkdir -p /tmp/vendor-ro /tmp/dlkm-ro
mountpoint -q /tmp/vendor-ro || mount -t erofs -o ro /dev/block/mapper/vendor_a /tmp/vendor-ro
mountpoint -q /tmp/dlkm-ro || mount -t ext4 -o ro,noload /dev/block/mapper/vendor_dlkm_a /tmp/dlkm-ro

echo "=== [2] Set firmware_class.path for GMU/ZAP ==="
echo "/tmp/vendor-ro/firmware,/tmp/vendor-ro/firmware_mnt/image,/vendor/firmware" > /sys/module/firmware_class/parameters/path

echo "=== [3] Check msm_kgsl deps & load dependencies ==="
DEPS=$(grep '^/vendor/lib/modules/msm_kgsl.ko:' /tmp/dlkm-ro/lib/modules/modules.dep | cut -d: -f2-)
echo "deps=$DEPS"
for dep in $DEPS; do
  bn=$(basename "$dep")
  mod=${bn%.ko}
  mod_u=$(echo "$mod" | tr '-' '_')
  if ! grep -q "^${mod_u} " /proc/modules; then
    echo "insmod $bn ..."
    insmod "/tmp/dlkm-ro/lib/modules/$bn" 2>&1 || true
  fi
done

echo "=== [4] Unload existing msm_kgsl if any, then insmod msm_kgsl_dvfs.ko ==="
if grep -q "^msm_kgsl " /proc/modules; then
  rmmod msm_kgsl 2>&1 || true
fi
insmod /tmp/msm_kgsl_dvfs.ko 2>&1
echo "insmod_rc=$?"
sleep 1

echo "=== [5] Check dmesg (kgsl / adreno / tz / dcvs / gmu) ==="
dmesg | grep -iE 'kgsl|adreno|msm_adreno_tz|dcvs|gmu|devfreq' | tail -n 50

echo "=== [6] Inspect /sys/class/kgsl/kgsl-3d0 & devfreq ==="
for f in gpuclk clock_mhz max_gpuclk min_clock_mhz max_clock_mhz gpu_available_frequencies num_pwrlevels default_pwrlevel min_pwrlevel max_pwrlevel thermal_pwrlevel; do
  if [ -r "/sys/class/kgsl/kgsl-3d0/$f" ]; then
    echo "$f=$(cat /sys/class/kgsl/kgsl-3d0/$f)"
  fi
done
echo "--- devfreq ---"
ls -la /sys/class/kgsl/kgsl-3d0/devfreq/ 2>&1
for f in governor available_governors available_frequencies cur_freq min_freq max_freq polling_interval trans_stat; do
  if [ -r "/sys/class/kgsl/kgsl-3d0/devfreq/$f" ]; then
    echo "devfreq/$f=$(cat /sys/class/kgsl/kgsl-3d0/devfreq/$f)"
  fi
done
