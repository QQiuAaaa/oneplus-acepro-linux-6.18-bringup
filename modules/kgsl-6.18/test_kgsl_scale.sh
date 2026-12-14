#!/system/bin/sh
echo "=== [1] Create /tmp/kgsl-3d0 node & trigger first_open & GMU boot ==="
DEVNUM=$(cat /sys/class/kgsl/kgsl-3d0/dev)
MAJ=${DEVNUM%:*}
MIN=${DEVNUM#*:}
rm -f /tmp/kgsl-3d0
mknod /tmp/kgsl-3d0 c "$MAJ" "$MIN"
exec 3< /tmp/kgsl-3d0
sleep 1
dmesg | grep -iE 'kgsl|adreno|gmu|tz|dcvs|zap' | tail -n 25

echo "=== [2] Unlock min_pwrlevel=12 (220MHz) ==="
echo 12 > /sys/class/kgsl/kgsl-3d0/min_pwrlevel
echo "min_pwrlevel=$(cat /sys/class/kgsl/kgsl-3d0/min_pwrlevel) min_clock_mhz=$(cat /sys/class/kgsl/kgsl-3d0/min_clock_mhz)"

echo "=== [3] Test 220 MHz ==="
echo 220000000 > /sys/class/kgsl/kgsl-3d0/devfreq/min_freq
echo 220000000 > /sys/class/kgsl/kgsl-3d0/devfreq/max_freq
echo "gpuclk=$(cat /sys/class/kgsl/kgsl-3d0/gpuclk) cur_freq=$(cat /sys/class/kgsl/kgsl-3d0/devfreq/cur_freq)"

echo "=== [4] Test 580 MHz ==="
echo 580000000 > /sys/class/kgsl/kgsl-3d0/devfreq/max_freq
echo 580000000 > /sys/class/kgsl/kgsl-3d0/devfreq/min_freq
echo "gpuclk=$(cat /sys/class/kgsl/kgsl-3d0/gpuclk) cur_freq=$(cat /sys/class/kgsl/kgsl-3d0/devfreq/cur_freq)"

echo "=== [5] Test 900 MHz ==="
echo 900000000 > /sys/class/kgsl/kgsl-3d0/devfreq/max_freq
echo 900000000 > /sys/class/kgsl/kgsl-3d0/devfreq/min_freq
echo "gpuclk=$(cat /sys/class/kgsl/kgsl-3d0/gpuclk) cur_freq=$(cat /sys/class/kgsl/kgsl-3d0/devfreq/cur_freq)"

echo "=== [6] Restore 220-900 MHz & check trans_stat ==="
echo 220000000 > /sys/class/kgsl/kgsl-3d0/devfreq/min_freq
echo 900000000 > /sys/class/kgsl/kgsl-3d0/devfreq/max_freq
cat /sys/class/kgsl/kgsl-3d0/devfreq/trans_stat | grep -E '900000000:|710000000:|580000000:|220000000:|Total transition'
exec 3<&-
