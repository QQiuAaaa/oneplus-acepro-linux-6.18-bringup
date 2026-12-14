#!/bin/bash
set -euo pipefail
export PATH=/opt/qcom66/toolchain/clang-r510928/bin:/usr/sbin:/usr/bin:/sbin:/bin
kernel=/var/tmp/android17-6.18
work=/var/tmp/cape-services-20261212/keys
mkdir -p "$work"
cp "$kernel/drivers/power/reset/qcom-pon.c" "$work/"
cp "$kernel/drivers/power/reset/reboot-mode.c" "$work/"
printf 'obj-m += reboot-mode.o qcom-pon.o\n' > "$work/Makefile"
make -C "$kernel" O=out-gki M="$work" ARCH=arm64 LLVM=1 LLVM_IAS=1 -j6 modules > "$work/build.log" 2>&1
llvm-strip --strip-debug "$work/reboot-mode.ko" "$work/qcom-pon.ko"
cp "$work/"*.ko /mnt/c/op618_work/display_compat_rollback_20261212/
sha256sum "$work/"*.ko
