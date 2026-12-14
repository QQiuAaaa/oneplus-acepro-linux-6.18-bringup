#!/usr/bin/env python3
import os, re, struct, subprocess, sys

VBOOT_IN  = '/mnt/c/op618_work/display_66align_20261213/vendor_boot_a_final.img'
VBOOT_OUT = '/mnt/c/op618_work/display_66align_20261213/vendor_boot_a_haptics.img'
DTBO0_DTS = '/var/tmp/dtbo0.dts'
WORK      = '/dev/shm/vboot_hap'

os.makedirs(WORK, exist_ok=True)
data = bytearray(open(VBOOT_IN, 'rb').read())

# Locate DTB in vendor_boot v4 header (header + vendor_ramdisk + dtb)
magic = b'\xd0\x0d\xfe\xed'
dtb_off = data.find(magic)
assert dtb_off > 0, "DTB magic not found"
old_dtb_sz = struct.unpack('>I', data[dtb_off+4:dtb_off+8])[0]
# Read vendor_boot header dtb_size at offset 40 (v3/v4: page_size=2092? check exact header)
# Standard vendor_boot_img_hdr_v4:
# 0..7 magic, 8 header_version, 12 page_size, 16 kernel_addr, 20 ramdisk_addr, 24 vendor_ramdisk_size,
# 28..2075 cmdline(2048), 2076 tags_addr, 2080..2095 name(16), 2096 header_size, 2100 dtb_size, 2104 dtb_addr(8)
hdr_ver, page_size = struct.unpack_from('<II', data, 8)
hdr_dtb_size = struct.unpack_from('<I', data, 2100)[0]
print(f"vendor_boot v{hdr_ver} page_size={page_size} dtb_off={hex(dtb_off)} old_dtb_sz={old_dtb_sz} hdr_dtb_size={hdr_dtb_size}")
assert hdr_dtb_size == old_dtb_sz, f"Mismatch hdr_dtb_size {hdr_dtb_size} vs {old_dtb_sz}"

orig_dtb = f"{WORK}/orig.dtb"
orig_dts = f"{WORK}/orig.dts"
new_dts  = f"{WORK}/new.dts"
new_dtb  = f"{WORK}/new.dtb"

open(orig_dtb, 'wb').write(data[dtb_off:dtb_off+old_dtb_sz])
subprocess.run(['dtc', '-I', 'dtb', '-O', 'dts', '-o', orig_dts, orig_dtb], check=True)
dts = open(orig_dts).read()

# Find max phandle
phandles = [int(m, 16) for m in re.findall(r'phandle\s*=\s*<0x([0-9a-fA-F]+)>', dts)]
next_ph = max(phandles) + 1
ph_cl_brake = next_ph; next_ph += 1
ph_sdam_9d  = next_ph; next_ph += 1
ph_pbs_1900 = next_ph; next_ph += 1
ph_haptics  = next_ph; next_ph += 1
ph_swr_reg  = next_ph; next_ph += 1
print(f"Allocated new phandles: cl_brake={hex(ph_cl_brake)} sdam_9d={hex(ph_sdam_9d)} pbs={hex(ph_pbs_1900)} hap={hex(ph_haptics)}")

# Extract hv-haptics node from dtbo0.dts
dtbo_lines = open(DTBO0_DTS).read().splitlines()
s_idx = next(i for i, l in enumerate(dtbo_lines) if 'qcom,hv-haptics@f000 {' in l)
depth = 0
e_idx = s_idx
for i in range(s_idx, len(dtbo_lines)):
    depth += dtbo_lines[i].count('{') - dtbo_lines[i].count('}')
    if depth == 0:
        e_idx = i
        break
hap_block = '\n'.join(dtbo_lines[s_idx:e_idx+1])
hap_block = re.sub(r'nvmem-cells\s*=\s*<0x0b>;', f'nvmem-cells = <{hex(ph_cl_brake)}>;', hap_block)
hap_block = re.sub(r'nvmem\s*=\s*<0x0c>;', f'nvmem = <{hex(ph_sdam_9d)}>;', hap_block)
hap_block = re.sub(r'qcom,pbs-client\s*=\s*<0x0d>;', f'qcom,pbs-client = <{hex(ph_pbs_1900)}>;', hap_block)
hap_block = re.sub(r'phandle\s*=\s*<0x7c>;', f'phandle = <{hex(ph_haptics)}>;', hap_block)
hap_block = re.sub(r'phandle\s*=\s*<0x7d>;', f'phandle = <{hex(ph_swr_reg)}>;', hap_block)

# 1. Add cl_brake@7c inside nvram@7100 (pmic@0) and sdam@9d00 inside pmic@0
# Check nvram@7100 in orig.dts
assert 'nvram@7100 {' in dts, "nvram@7100 not found in orig.dts"
cl_brake_snippet = f"""
\t\t\t\t\tcl_brake@7c {{
\t\t\t\t\t\treg = <0x7c 0x01>;
\t\t\t\t\t\tbits = <0x00 0x08>;
\t\t\t\t\t\tphandle = <{hex(ph_cl_brake)}>;
\t\t\t\t\t}};
"""
# Insert right after reboot-reason@48 inside nvram@7100
m_n71 = re.search(r'(nvram@7100\s*\{.*?reboot-reason@48\s*\{.*?\};)', dts, re.S)
assert m_n71, "reboot-reason@48 inside nvram@7100 not found"
dts = dts[:m_n71.end()] + cl_brake_snippet + dts[m_n71.end():]

# Check if nvram@9d00 or sdam@9d00 already exists in orig.dts
m_9d = re.search(r'(?:nvram|sdam)@9d00\s*\{.*?phandle\s*=\s*<0x([0-9a-fA-F]+)>;', dts, re.S)
if m_9d:
    existing_9d = int(m_9d.group(1), 16)
    print(f"Reusing existing 9d00 phandle: {hex(existing_9d)}")
    hap_block = re.sub(r'nvmem\s*=\s*<0x[0-9a-fA-F]+>;', f'nvmem = <{hex(existing_9d)}>;', hap_block)
else:
    sdam9d_snippet = f"""
\t\t\t\tnvram@9d00 {{
\t\t\t\t\tcompatible = "qcom,spmi-sdam";
\t\t\t\t\treg = <0x9d00>;
\t\t\t\t\tphandle = <{hex(ph_sdam_9d)}>;
\t\t\t\t}};
"""
    idx_71 = dts.index('nvram@7100 {')
    d = 0
    for pos in range(idx_71, len(dts)):
        if dts[pos] == '{': d += 1
        elif dts[pos] == '}':
            d -= 1
            if d == 0:
                end_71 = pos + 2
                break
    dts = dts[:end_71] + sdam9d_snippet + dts[end_71:]

# 2. Add qcom,pbs@1900 and qcom,hv-haptics@f000 inside pmic@3 (pm8350b)
idx_pm3 = dts.index('pmic@3 {')
d = 0
for pos in range(idx_pm3, len(dts)):
    if dts[pos] == '{': d += 1
    elif dts[pos] == '}':
        d -= 1
        if d == 0:
            end_pm3 = pos  # right before closing '}'
            break

pbs_and_hap = f"""
\t\t\t\tqcom,pbs@1900 {{
\t\t\t\t\tcompatible = "qcom,qpnp-pbs";
\t\t\t\t\treg = <0x1900>;
\t\t\t\t\tphandle = <{hex(ph_pbs_1900)}>;
\t\t\t\t}};

{hap_block}
\t\t\t"""
dts = dts[:end_pm3] + pbs_and_hap + dts[end_pm3:]

open(new_dts, 'w').write(dts)
subprocess.run(['dtc', '-@', '-Wno-unit_address_vs_reg', '-Wno-avoid_unnecessary_addr_size', '-Wno-reg_format',
                '-Wno-graph_child_address', '-Wno-simple_bus_reg', '-Wno-interrupt_provider',
                '-I', 'dts', '-O', 'dtb', '-o', new_dtb, new_dts], check=True)
new_dtb_bytes = open(new_dtb, 'rb').read()
print(f"Compiled new DTB: {len(new_dtb_bytes)} bytes (old {old_dtb_sz} bytes)")

# Verify DTBO merge with both e0 and e1
for dtbo in ('/var/tmp/verify618/dtbo_e0.dtbo', '/var/tmp/verify618/dtbo_e1.dtbo'):
    if os.path.exists(dtbo):
        subprocess.run(['fdtoverlay', '-i', new_dtb, '-o', f'{WORK}/merged.dtb', dtbo], check=True)
        print(f"DTBO merge PASS: {dtbo}")

# Repack vendor_boot preserving exact page alignment
def align_up(x, a): return (x + a - 1) & ~(a - 1)
old_dtb_aligned = align_up(old_dtb_sz, page_size)
new_dtb_aligned = align_up(len(new_dtb_bytes), page_size)
tail = data[dtb_off + old_dtb_aligned:]
out_buf = bytearray(data[:dtb_off])
out_buf.extend(new_dtb_bytes)
out_buf.extend(b'\x00' * (new_dtb_aligned - len(new_dtb_bytes)))
out_buf.extend(tail)
struct.pack_into('<I', out_buf, 2100, len(new_dtb_bytes))

open(VBOOT_OUT, 'wb').write(out_buf)
import hashlib
h = hashlib.sha256(out_buf).hexdigest()
print(f"Wrote {VBOOT_OUT}: size={len(out_buf)} sha256={h}")
