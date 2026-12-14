#!/bin/bash
set -euo pipefail
export PATH=/opt/qcom66/toolchain/clang-r510928/bin:/usr/sbin:/usr/bin:/sbin:/bin
kernel=/var/tmp/android17-6.18
work=/var/tmp/cape-offline-bt-display-20261212
mkdir -p "$work/panel"
ln -sf "$kernel/drivers/gpu/drm/panel/panel-oneplus-rm692e5.c" "$work/panel/panel-oneplus-rm692e5.c"
install -m 644 /mnt/c/op618_work/cape_offline_panel.Makefile "$work/panel/Makefile"
awk '$2 == "drm_dsc_pps_payload_pack"' /var/tmp/cape-services-20261212/providers.symvers > "$work/panel/providers.symvers"
test "$(wc -l < "$work/panel/providers.symvers")" = 1
make -C "$kernel" O=out-gki M="$work/panel" ARCH=arm64 LLVM=1 LLVM_IAS=1 \
    KBUILD_EXTRA_SYMBOLS="$work/panel/providers.symvers" -j6 modules > "$work/panel-build.log" 2>&1
llvm-strip --strip-debug "$work/panel/panel-oneplus-rm692e5.ko"
modprobe --show-modversions "$work/panel/panel-oneplus-rm692e5.ko" > "$work/panel/imports.txt"
sha256sum "$work/panel/panel-oneplus-rm692e5.ko"
