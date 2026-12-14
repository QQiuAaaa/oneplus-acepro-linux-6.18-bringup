import struct, subprocess, re

vboot = '/mnt/c/op618_work/display_66align_20261213/vendor_boot_a_audio.img'
data = open(vboot, 'rb').read()
off = data.find(b'\xd0\x0d\xfe\xed')
sz = struct.unpack('>I', data[off+4:off+8])[0]
open('/tmp/vboot_audio.dtb', 'wb').write(data[off:off+sz])
dts = subprocess.check_output(['dtc', '-I', 'dtb', '-O', 'dts', '/tmp/vboot_audio.dtb'], stderr=subprocess.DEVNULL).decode()

def extract_node(text, pat):
    m = re.search(pat, text)
    if not m: return f"NOT FOUND: {pat}"
    start = m.start()
    brace = text.index('{', start)
    d = 0
    for pos in range(brace, len(text)):
        if text[pos] == '{': d += 1
        elif text[pos] == '}':
            d -= 1
            if d == 0:
                return text[start:pos+2]
    return text[start:start+2000]

print("=== wcd938x-codec ===")
print(extract_node(dts, r'\bwcd938x-codec\s*\{'))
print("\n=== sound (under spf_core_platform) ===")
spf = extract_node(dts, r'\bspf_core_platform\s*\{')
print(extract_node(spf, r'\bsound\s*\{'))
