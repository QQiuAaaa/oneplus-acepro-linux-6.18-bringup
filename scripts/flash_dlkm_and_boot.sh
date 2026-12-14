#!/system/bin/sh
set -e

DLKM_HASH="220b45659b08d65f8917e95dd123e41826657fa3d2dfba20a41483c04dc51d4d"
DLKM_SIZE=159444992
MISC_ZERO="de2f256064a0af797747c2b97505dc0b9f3df0de4f489eac731c23ae9ca9cc31"

H=$(sha256sum /tmp/vendor_dlkm_a_final.img | awk '{print $1}')
echo "pushed_dlkm=$H"
[ "$H" = "$DLKM_HASH" ]

umount /tmp/dlkm-ro /tmp/vendor-ro 2>/dev/null || true
blockdev --setrw /dev/block/mapper/vendor_dlkm_a
dd if=/tmp/vendor_dlkm_a_final.img of=/dev/block/mapper/vendor_dlkm_a bs=4M conv=fsync
sync
RH=$(head -c $DLKM_SIZE /dev/block/mapper/vendor_dlkm_a | sha256sum | awk '{print $1}')
echo "readback_dlkm=$RH"
[ "$RH" = "$DLKM_HASH" ]
rm -f /tmp/vendor_dlkm_a_final.img /tmp/ucsi_glink.ko /tmp/test_ucsi_rec.sh /tmp/flash_on_device.sh

dd if=/dev/zero of=/dev/block/by-name/misc bs=4096 count=16 conv=fsync
sync
MH=$(head -c 65536 /dev/block/by-name/misc | sha256sum | awk '{print $1}')
echo "misc_sha256=$MH"
[ "$MH" = "$MISC_ZERO" ]
echo "ALL_FLASH_AND_MISC_PASS"
