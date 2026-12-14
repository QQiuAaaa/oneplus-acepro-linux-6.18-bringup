#!/bin/bash
set -euo pipefail
export PATH=/opt/qcom66/toolchain/clang-r510928/bin:/usr/sbin:/sbin:/usr/bin:/bin
work=/var/tmp/cape-services-20261212/wifi
make -C /var/tmp/android17-6.18 O=out-gki ARCH=arm64 LLVM=1 LLVM_IAS=1 \
    M="$work/platform" WLAN_PLATFORM_ROOT="$work/platform" \
    CONFIG_CNSS_OUT_OF_TREE=y CONFIG_CNSS2=m CONFIG_CNSS2_QMI=y \
    CONFIG_CNSS_UTILS=m CONFIG_CNSS_GENL=m CONFIG_WCNSS_MEM_PRE_ALLOC=m \
    CONFIG_CNSS_PLAT_IPC_QMI_SVC=m CONFIG_CNSS_QMI_SVC=m -j6 modules \
    > "$work/platform-build.log" 2>&1
