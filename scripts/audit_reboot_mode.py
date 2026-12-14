import subprocess
from pathlib import Path

# 1. Check 6.18 pmk8350 / sm8450 DTS files
dts_dir = Path('/var/tmp/android17-6.18/arch/arm64/boot/dts/qcom')
for name in ['pmk8350.dtsi', 'sm8450-cape.dts', 'sm8450.dtsi']:
    p = dts_dir / name
    if not p.exists():
        continue
    txt = p.read_text(errors='replace')
    for i, line in enumerate(txt.splitlines(), 1):
        if any(k in line for k in ['reboot-mode', 'reboot_reason', 'mode-recovery', 'mode-bootloader', 'mode-normal', 'mode-fastboot', 'mode-edl', 'sdam']):
            print(f'{name}:{i}: {line}')

# 2. Check stock vendor_boot_b.img ALL DTBs (sometimes multiple DTBs are concatenated)
vb = Path('/mnt/c/op618_work/stock/vendor_boot_b.img').read_bytes()
pos = 0
dtb_idx = 0
while True:
    pos = vb.find(b'\xd0\x0d\xfe\xed', pos)
    if pos == -1:
        break
    r = subprocess.run(['dtc', '-I', 'dtb', '-O', 'dts'], input=vb[pos:], capture_output=True)
    if r.returncode == 0:
        dts = r.stdout.decode('utf-8', 'replace')
        for kw in ['mode-bootloader', 'mode-recovery', 'reboot-mode', 'restart-reason', 'qcom,pon']:
            idx = dts.find(kw)
            if idx != -1:
                print(f'=== stock DTB#{dtb_idx} ({kw}) ===')
                print(dts[max(0, idx-120):idx+500])
        dtb_idx += 1
    pos += 4
print(f'Scanned {dtb_idx} DTBs in stock/vendor_boot_b.img')
