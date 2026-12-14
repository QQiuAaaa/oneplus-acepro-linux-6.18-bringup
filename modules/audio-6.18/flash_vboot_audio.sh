#!/system/bin/sh
set -e
VBOOT_HASH="a5bcacb65f4e30ab89dc46f13e5659971980990a938d4042f03ae561cf72615c"
VBOOT_SIZE=11567104
MISC_ZERO="de2f256064a0af797747c2b97505dc0b9f3df0de4f489eac731c23ae9ca9cc31"

H=$(sha256sum /tmp/vendor_boot_a_audio.img | awk '{print $1}')
echo "pushed_vboot=$H"
[ "$H" = "$VBOOT_HASH" ]
dd if=/tmp/vendor_boot_a_audio.img of=/dev/block/by-name/vendor_boot_a bs=4M conv=fsync
sync
RH=$(head -c $VBOOT_SIZE /dev/block/by-name/vendor_boot_a | sha256sum | awk '{print $1}')
echo "readback_vboot=$RH"
[ "$RH" = "$VBOOT_HASH" ]
rm -f /tmp/vendor_boot_a_audio.img

dd if=/dev/zero of=/dev/block/by-name/misc bs=4096 count=16 conv=fsync
sync
MH=$(head -c 65536 /dev/block/by-name/misc | sha256sum | awk '{print $1}')
echo "misc_sha256=$MH"
[ "$MH" = "$MISC_ZERO" ]
echo "VBOOT_AUDIO_AND_MISC_PASS"
