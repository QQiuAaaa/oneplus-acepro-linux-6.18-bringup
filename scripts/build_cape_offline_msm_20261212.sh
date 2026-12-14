#!/bin/bash
set -euo pipefail
export PATH=/opt/qcom66/toolchain/clang-r510928/bin:/usr/sbin:/usr/bin:/sbin:/bin
kernel=/var/tmp/android17-6.18
work=/var/tmp/cape-offline-bt-display-20261212
mkdir -p "$work/msm"
mkdir -p "$work/msm-providers"
cleanup() {
    if mountpoint -q "$work/msm-providers"; then umount "$work/msm-providers"; fi
}
trap cleanup EXIT
mount -t ext4 -o loop,ro,noload /var/tmp/cape-bt-keys-20261212/vendor_dlkm.img "$work/msm-providers"
python3 - "$work" <<'PY'
from pathlib import Path
import subprocess
import sys

work = Path(sys.argv[1])
modules = work / 'msm-providers/lib/modules'
dependencies = subprocess.check_output(['modinfo', '-F', 'depends', modules / 'msm.ko'], text=True).strip().split(',')
builtins = {line.split()[1] for line in Path('/var/tmp/android17-6.18/out-gki/vmlinux.symvers').read_text().splitlines()}
providers = {}
for name in dependencies:
    paths = [path for path in modules.glob('*.ko') if path.stem.replace('-', '_') == name.replace('-', '_')]
    if name == 'ubwc_config' and not paths:
        paths = [Path('/var/tmp/android17-6.18/out-gki/drivers/soc/qcom/ubwc_config.ko')]
    assert len(paths) == 1, (name, paths)
    exports = subprocess.check_output(['modprobe', '--show-exports', paths[0]], text=True)
    for line in exports.splitlines():
        crc, symbol = line.split()
        if name == 'ubwc_config':
            assert (crc, symbol) == ('0x4ead842c', 'qcom_ubwc_config_get_data')
        if symbol not in builtins:
            providers[symbol] = f'{crc}\t{symbol}\t{name}\tEXPORT_SYMBOL_GPL\t\n'
(work / 'msm/providers.symvers').write_text(''.join(providers.values()))
PY
make -C "$kernel" O=out-gki M=drivers/gpu/drm/msm ARCH=arm64 LLVM=1 LLVM_IAS=1 \
    KBUILD_EXTRA_SYMBOLS="$work/msm/providers.symvers" \
    -j6 modules > "$work/msm-build.log" 2>&1
cp "$kernel/drivers/gpu/drm/msm/msm.ko" "$work/msm/msm.ko"
llvm-strip --strip-debug "$work/msm/msm.ko"
modprobe --show-modversions "$work/msm/msm.ko" > "$work/msm/imports.txt"
sha256sum "$work/msm/msm.ko"
