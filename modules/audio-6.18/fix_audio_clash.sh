#!/usr/bin/env bash
set -euo pipefail
DLKM=/mnt/c/op618_work/display_66align_20261213/vendor_dlkm_a_final.img
WORK=/dev/shm/fix_audio_clash

umount "$WORK/mnt" 2>/dev/null || true
rm -rf "$WORK"
mkdir -p "$WORK/mnt"
cp "$DLKM" "$WORK/dlkm.img"

mount -o loop,rw "$WORK/dlkm.img" "$WORK/mnt"
grep -vE '^(snd-soc-wcd-classh\.ko|snd-soc-wcd-common\.ko|snd-soc-wcd-mbhc\.ko|snd-soc-wcd938x-sdw\.ko|snd-soc-wcd938x\.ko|soundwire-bus\.ko)$' \
    "$WORK/mnt/lib/modules/modules.load" > "$WORK/modules.load.new"
mv "$WORK/modules.load.new" "$WORK/mnt/lib/modules/modules.load"
chmod 0644 "$WORK/mnt/lib/modules/modules.load"
chown 0:0 "$WORK/mnt/lib/modules/modules.load"
setfattr -n security.selinux -v "u:object_r:vendor_file:s0" "$WORK/mnt/lib/modules/modules.load"
sync
umount "$WORK/mnt"

e2fsck -fn "$WORK/dlkm.img"
mount -o loop,ro "$WORK/dlkm.img" "$WORK/mnt"
getfattr -n security.selinux "$WORK/mnt/lib/modules/modules.load"
echo "=== Remaining wcd/swr in modules.load ==="
grep -E 'wcd|soundwire|swr|machine|tfa98' "$WORK/mnt/lib/modules/modules.load"
umount "$WORK/mnt"

cp "$WORK/dlkm.img" "$DLKM"
sha256sum "$DLKM"
rm -rf "$WORK"
