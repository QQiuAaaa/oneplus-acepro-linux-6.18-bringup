#!/system/bin/sh
SRC=/data/adb/my_product_audio_policy_swa2dp.xml
DST=/my_product/etc/audio_policy_configuration.xml
if [ -f "$SRC" ] && [ -f "$DST" ]; then
    chcon u:object_r:system_file:s0 "$SRC"
    mount -o bind "$SRC" "$DST"
fi
