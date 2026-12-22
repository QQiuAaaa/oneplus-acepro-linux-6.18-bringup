#!/usr/bin/env python3
"""
Patch /vendor/lib64/hw/camera.qcom.so (1 ARM64 instruction at 0x14cead8)
so LoadOPPackageName() unconditionally sets m_bNeedSWFD = 1 for all apps.

Why: Mainline Linux 6.18 lacks Qualcomm's proprietary /dev/synx_device (EVA/CVP),
causing FDHwNode::PostPipelineCreate() -> InitFDSynX() to abort camera.provider
for 3rd-party camera apps. Stock com.oplus.camera already uses SWFD.
"""
import struct
import sys

if len(sys.argv) != 3:
    print(f"Usage: {sys.argv[0]} <input camera.qcom.so> <output camera.qcom.swfd.so>")
    sys.exit(1)

src, dst = sys.argv[1], sys.argv[2]
data = bytearray(open(src, "rb").read())

OFFSET = 0x14CEAD8
ORIG_INSN = 0xB9411388   # ldr w8, [x28, #272]
PATCH_INSN = 0x1400000B  # b 0x14ceb04 (mov w8, #1; str w8, [x28, #24]; b 0x14cec00)

orig = struct.unpack_from("<I", data, OFFSET)[0]
if orig != ORIG_INSN:
    raise RuntimeError(f"Unexpected instruction at 0x{OFFSET:x}: 0x{orig:08x} (expected 0x{ORIG_INSN:08x})")

struct.pack_into("<I", data, OFFSET, PATCH_INSN)
open(dst, "wb").write(data)
print(f"Patched 0x{OFFSET:x}: 0x{orig:08x} -> 0x{PATCH_INSN:08x} ({dst})")
