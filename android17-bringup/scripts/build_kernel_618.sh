#!/usr/bin/env bash
set -euo pipefail

export PATH="/opt/android-ndk-r29/toolchains/llvm/prebuilt/linux-x86_64/bin:/home/qqqiuci/kernel_workspace/kernel_platform/prebuilts/kernel-build-tools/linux-x86/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
KSRC=/var/tmp/android17-6.18
KOUT=/var/tmp/android17-6.18/out-gki
mkdir -p "$KOUT"
cd "$KSRC"

echo "=== [1] Configuring gki_defconfig + cape-full.fragment + cape.fragment ==="
make O="$KOUT" ARCH=arm64 LLVM=1 LLVM_IAS=1 gki_defconfig
KCONFIG_CONFIG="$KOUT/.config" scripts/kconfig/merge_config.sh -m -O "$KOUT" \
    "$KOUT/.config" \
    arch/arm64/configs/cape-full.fragment \
    arch/arm64/configs/cape.fragment

scripts/config --file "$KOUT/.config" \
    --disable DEBUG_INFO_BTF \
    --disable GENDWARFKSYMS \
    --module UCSI_PMIC_GLINK \
    --module NVMEM_QCOM_SPMI_SDAM \
    --module NVMEM_REBOOT_MODE

make O="$KOUT" ARCH=arm64 LLVM=1 LLVM_IAS=1 olddefconfig

echo "=== [2] Building Image, modules, and qcom/sm8450-cape.dtb ==="
make O="$KOUT" ARCH=arm64 LLVM=1 LLVM_IAS=1 DTC_FLAGS=-@ -j12 Image modules qcom/sm8450-cape.dtb

echo "=== [3] Build complete ==="
ls -lh "$KOUT/arch/arm64/boot/Image" \
       "$KOUT/arch/arm64/boot/dts/qcom/sm8450-cape.dtb" \
       "$KOUT/vmlinux.symvers" \
       "$KOUT/Module.symvers"
