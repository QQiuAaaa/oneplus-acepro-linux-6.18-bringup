#!/usr/bin/env bash
set -euo pipefail
DLKM=/mnt/c/op618_work/display_66align_20261213/vendor_dlkm_a_final.img
PBS_KO=/mnt/c/op618_work/display_66align_20261213/qpnp-pbs.ko
HAP_KO=/mnt/c/op618_work/display_66align_20261213/qcom-hv-haptics.ko
WORK=/dev/shm/inject_hap

umount "$WORK/mnt" 2>/dev/null || true
rm -rf "$WORK"
mkdir -p "$WORK/mnt"
cp "$DLKM" "$WORK/dlkm.img"

mount -o loop,rw "$WORK/dlkm.img" "$WORK/mnt"
cp "$PBS_KO" "$WORK/mnt/lib/modules/qpnp-pbs.ko"
cp "$HAP_KO" "$WORK/mnt/lib/modules/qcom-hv-haptics.ko"
chmod 0644 "$WORK/mnt/lib/modules/qpnp-pbs.ko" "$WORK/mnt/lib/modules/qcom-hv-haptics.ko"
chown 0:0 "$WORK/mnt/lib/modules/qpnp-pbs.ko" "$WORK/mnt/lib/modules/qcom-hv-haptics.ko"
setfattr -n security.selinux -v "u:object_r:vendor_file:s0" "$WORK/mnt/lib/modules/qpnp-pbs.ko"
setfattr -n security.selinux -v "u:object_r:vendor_file:s0" "$WORK/mnt/lib/modules/qcom-hv-haptics.ko"

grep -qx 'qpnp-pbs.ko' "$WORK/mnt/lib/modules/modules.load" || echo 'qpnp-pbs.ko' >> "$WORK/mnt/lib/modules/modules.load"
grep -qx 'qcom-hv-haptics.ko' "$WORK/mnt/lib/modules/modules.load" || echo 'qcom-hv-haptics.ko' >> "$WORK/mnt/lib/modules/modules.load"
grep -q '^/vendor/lib/modules/qpnp-pbs.ko:' "$WORK/mnt/lib/modules/modules.dep" || echo '/vendor/lib/modules/qpnp-pbs.ko:' >> "$WORK/mnt/lib/modules/modules.dep"
grep -q '^/vendor/lib/modules/qcom-hv-haptics.ko:' "$WORK/mnt/lib/modules/modules.dep" || echo '/vendor/lib/modules/qcom-hv-haptics.ko: /vendor/lib/modules/qpnp-pbs.ko /vendor/lib/modules/nvmem_qcom-spmi-sdam.ko /vendor/lib/modules/qcom_common.ko /vendor/lib/modules/qcom_glink_smem.ko /vendor/lib/modules/qcom_glink.ko' >> "$WORK/mnt/lib/modules/modules.dep"
setfattr -n security.selinux -v "u:object_r:vendor_file:s0" "$WORK/mnt/lib/modules/modules.load"
setfattr -n security.selinux -v "u:object_r:vendor_file:s0" "$WORK/mnt/lib/modules/modules.dep"
sync
umount "$WORK/mnt"

e2fsck -fn "$WORK/dlkm.img"
mount -o loop,ro "$WORK/dlkm.img" "$WORK/mnt"
getfattr -n security.selinux "$WORK/mnt/lib/modules/qpnp-pbs.ko" "$WORK/mnt/lib/modules/qcom-hv-haptics.ko" "$WORK/mnt/lib/modules/modules.load" "$WORK/mnt/lib/modules/modules.dep"
umount "$WORK/mnt"

cp "$WORK/dlkm.img" "$DLKM"
sha256sum "$DLKM"
rm -rf "$WORK"
