#!/bin/bash
set -euo pipefail
work=/var/tmp/cape-services-20261212/bluetooth
base=/var/tmp/gfx_build/aidl_tools
ndk=/opt/ndk/android-ndk-r23b/toolchains/llvm/prebuilt/linux-x86_64/bin
export LD_LIBRARY_PATH=/opt/qcom66/toolchain/clang-r510928/lib/x86_64-unknown-linux-gnu
api=$work/api/android/hardware/bluetooth
mkdir -p "$api" "$work/gen/include" "$work/gen/src" "$work/obj"
cp /mnt/c/op618_work/display_compat_rollback_20261212/bluetooth-aidl-v1/*.aidl "$api/"
"$base/aidl" --lang=ndk --structured --stability=vintf --version=1 \
    --hash=f0eb2eb6d3b970cef8fb1b6e22c4ec39a4da5119 \
    -I "$work/api" -h "$work/gen/include" -o "$work/gen/src" "$api/"*.aidl
"$ndk/aarch64-linux-android31-clang++" -O2 -std=c++20 -Wall -Wextra -fPIE \
    -D__ANDROID_UNAVAILABLE_SYMBOLS_ARE_WEAK__ -D__ANDROID_API_U__=34 -D__ANDROID_API_V__=35 \
    -DBINDER_STABILITY_SUPPORT \
    -I"$base/native_binder/libs/binder/ndk/include_cpp" \
    -I"$base/native_binder/libs/binder/ndk/include_ndk" \
    -I"$base/native_binder/libs/binder/ndk/include_platform" -I"$work/gen/include" \
    /mnt/c/op618_work/cape_bluetooth_service_20261212.cpp \
    "$work/gen/src/android/hardware/bluetooth/"*.cpp \
    -pie -L/var/tmp/op66-stock-system-extract/system/lib64 -Wl,--allow-shlib-undefined \
    -lbinder_ndk -llog -static-libstdc++ -o "$work/android.hardware.bluetooth-service.cape"
"$ndk/llvm-strip" --strip-unneeded "$work/android.hardware.bluetooth-service.cape"
"$ndk/llvm-readelf" -d "$work/android.hardware.bluetooth-service.cape" | grep NEEDED
sha256sum "$work/android.hardware.bluetooth-service.cape"
cp "$work/android.hardware.bluetooth-service.cape" /mnt/c/op618_work/display_compat_rollback_20261212/
