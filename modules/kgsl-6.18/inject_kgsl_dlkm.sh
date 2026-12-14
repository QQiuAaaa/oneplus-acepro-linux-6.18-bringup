#!/usr/bin/env bash
set -euo pipefail
DLKM=/mnt/c/op618_work/display_66align_20261213/vendor_dlkm_a_final.img
KO=/mnt/c/op618_work/display_66align_20261213/msm_kgsl_dvfs.ko
WORK=/dev/shm/inject_kgsl

umount "$WORK/mnt" 2>/dev/null || true
rm -rf "$WORK"
mkdir -p "$WORK/mnt"
cp "$DLKM" "$WORK/dlkm.img"

mount -o loop,rw "$WORK/dlkm.img" "$WORK/mnt"
cp "$KO" "$WORK/mnt/lib/modules/msm_kgsl.ko"
chmod 0644 "$WORK/mnt/lib/modules/msm_kgsl.ko"
chown 0:0 "$WORK/mnt/lib/modules/msm_kgsl.ko"
setfattr -n security.selinux -v "u:object_r:vendor_file:s0" "$WORK/mnt/lib/modules/msm_kgsl.ko"
sync
umount "$WORK/mnt"

e2fsck -fn "$WORK/dlkm.img"
mount -o loop,ro "$WORK/dlkm.img" "$WORK/mnt"
getfattr -n security.selinux "$WORK/mnt/lib/modules/msm_kgsl.ko"
sha256sum "$WORK/mnt/lib/modules/msm_kgsl.ko"
umount "$WORK/mnt"

cp "$WORK/dlkm.img" "$DLKM"
sha256sum "$DLKM"
rm -rf "$WORK"
