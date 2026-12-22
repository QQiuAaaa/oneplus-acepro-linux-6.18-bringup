#!/system/bin/sh
SRC=/data/adb/camera.qcom.swfd.so
DST=/vendor/lib64/hw/camera.qcom.so
if [ -f "$SRC" ] && [ -f "$DST" ]; then
    chcon u:object_r:vendor_file:s0 "$SRC"
    mount -o bind "$SRC" "$DST"
fi
