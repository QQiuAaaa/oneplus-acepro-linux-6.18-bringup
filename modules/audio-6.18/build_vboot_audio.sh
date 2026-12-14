#!/usr/bin/env bash
set -euo pipefail
ADT=/opt/op_src/vendor/qcom/proprietary/audio-devicetree
OP_INC=/opt/op_src/kernel/include
AK_INC=/var/tmp/audio-kernel-6.18/include
VBOOT_IN=/mnt/c/op618_work/display_66align_20261213/vendor_boot_a_haptics.img
VBOOT_OUT=/mnt/c/op618_work/display_66align_20261213/vendor_boot_a_audio.img
WORK=/dev/shm/vboot_audio

rm -rf "$WORK"
mkdir -p "$WORK/dts"

echo "=== [1] Extract base DTB from vendor_boot_a_haptics.img & disable conflicting mainline gpr/lpass_tlmm ==="
python3 - "$VBOOT_IN" "$WORK" <<'PY'
import sys, struct, subprocess
vboot_in, work = sys.argv[1], sys.argv[2]
data = open(vboot_in, 'rb').read()
off = data.find(b'\xd0\x0d\xfe\xed')
sz = struct.unpack('>I', data[off+4:off+8])[0]
open(f'{work}/base.dtb', 'wb').write(data[off:off+sz])
subprocess.run(['dtc', '-I', 'dtb', '-O', 'dts', '-o', f'{work}/base.dts', f'{work}/base.dtb'], check=True)
dts = open(f'{work}/base.dts').read()

def disable_node(text, header_pat):
    idx = text.find(header_pat)
    if idx < 0: return text
    brace = text.index('{', idx)
    d = 0
    for pos in range(brace, len(text)):
        if text[pos] == '{': d += 1
        elif text[pos] == '}':
            d -= 1
            if d == 0:
                end = pos
                break
    block = text[brace:end]
    if 'status = "okay";' in block[:400]:
        block = block.replace('status = "okay";', 'status = "disabled";', 1)
    else:
        block = '{\n\t\t\tstatus = "disabled";' + block[1:]
    print("Disabled mainline node:", header_pat)
    return text[:brace] + block + text[end:]

dts = disable_node(dts, 'pinctrl@3440000 {')
dts = disable_node(dts, 'gpr {')
# Add swr0..swr3 aliases into /aliases so SoundWire masters get distinct bus_nums (1, 2, ...)
swr_aliases = '''
\t\tswr0 = "/soc/spf_core_platform/lpass-cdc/wsa-macro@3240000/wsa_swr_master";
\t\tswr1 = "/soc/spf_core_platform/lpass-cdc/rx-macro@3200000/rx_swr_master";
\t\tswr2 = "/soc/spf_core_platform/lpass-cdc/va-macro@33F0000/va_swr_master";
\t\tswr3 = "/soc/spf_core_platform/lpass-cdc/wsa2-macro@31E0000/wsa2_swr_master";'''
idx_al = dts.index('aliases {')
dts = dts[:idx_al + len('aliases {')] + swr_aliases + dts[idx_al + len('aliases {'):]
open(f'{work}/base_clean.dts', 'w').write(dts)
subprocess.run(['dtc', '-@', '-Wno-unit_address_vs_reg', '-Wno-avoid_unnecessary_addr_size', '-Wno-reg_format',
                '-Wno-graph_child_address', '-Wno-simple_bus_reg', '-Wno-interrupt_provider',
                '-I', 'dts', '-O', 'dtb', '-o', f'{work}/base_clean.dtb', f'{work}/base_clean.dts'], check=True)
PY

echo "=== [2] Build cape_audio_overlay.dtbo (waipio + ovaltine 21841 + tfa98xx) ==="
cp "$ADT/msm-audio-lpass.dtsi" "$ADT/waipio-audio.dtsi" "$ADT/waipio-lpi.dtsi" \
   "$ADT/waipio-audio-overlay.dtsi" "$ADT/waipio-audio-mtp.dtsi" \
   "$ADT/oplus/cape_audio_overlay_common.dtsi" "$ADT/oplus/ovaltine_21841_audio_overlay_common.dtsi" \
   "$WORK/dts/"
touch "$WORK/dts/oplus-audio-extend.dtsi"

python3 - "$WORK/dts" <<'PY'
import sys, re
from pathlib import Path
d = Path(sys.argv[1])
for p in d.glob('*.dtsi'):
    s = p.read_text()
    s = s.replace('&glink_edge', '&remoteproc_adsp_glink')
    s = s.replace('&adsp_pas', '&remoteproc_adsp')
    s = s.replace('&BOB', '&vreg_bob')
    s = s.replace('&S10B', '&vreg_s10b_1p8')
    s = s.replace('&qupv3_se13_i2c', '&i2c13')
    # Drop &aliases blocks (handled cleanly via target-path if needed)
    s = re.sub(r'&aliases\s*\{[^}]*\};', '', s, flags=re.S)
    # Drop unused fsa4480 & swr_haptics refs
    s = re.sub(r'^\s*fsa4480-i2c-handle\s*=.*;\n', '', s, flags=re.M)
    s = re.sub(r'^\s*qcom,haptics-swr-slave\s*=.*;\n', '', s, flags=re.M)
    s = re.sub(r'^\s*cdc-vdd-swr-haptics-supply\s*=.*;\n', '', s, flags=re.M)
    s = re.sub(r'^\s*swr_haptics:.*?^\s*\};\n', '', s, flags=re.M | re.S)
    s = s.replace(', <&swr_haptics>', '')
    s = s.replace(', "swr-haptics"', '')
    # Remove unused wsa_spkr_en1/2 pinctrl refs (disabled on cape anyway)
    for w in ('wsa_spkr_en1', 'wsa_spkr_en2', 'wsa2_spkr_en1', 'wsa2_spkr_en2'):
        s = re.sub(rf'^\s*pinctrl-[01]\s*=\s*<&spkr2?_[12]_sd_n_\w+>;\n', '', s, flags=re.M)
    p.write_text(s)
PY

cat > "$WORK/dts/cape_audio_overlay.dts" <<'EOF'
/dts-v1/;
/plugin/;

&tlmm {
	wcd938x_reset_active: wcd938x_reset_active {
		pins = "gpio43";
		function = "gpio";
		drive-strength = <16>;
		output-high;
	};
	wcd938x_reset_sleep: wcd938x_reset_sleep {
		pins = "gpio43";
		function = "gpio";
		drive-strength = <2>;
		bias-disable;
		output-low;
	};
	tert_mi2s_sck_active: tert_mi2s_sck_active {
		pins = "gpio121";
		function = "mi2s2_sck";
		drive-strength = <8>;
		bias-disable;
	};
	tert_mi2s_sck_sleep: tert_mi2s_sck_sleep {
		pins = "gpio121";
		function = "gpio";
		drive-strength = <2>;
		bias-pull-down;
	};
	tert_mi2s_ws_active: tert_mi2s_ws_active {
		pins = "gpio122";
		function = "mi2s2_ws";
		drive-strength = <8>;
		bias-disable;
	};
	tert_mi2s_ws_sleep: tert_mi2s_ws_sleep {
		pins = "gpio122";
		function = "gpio";
		drive-strength = <2>;
		bias-pull-down;
	};
	tert_mi2s_sd0_active: tert_mi2s_sd0_active {
		pins = "gpio123";
		function = "mi2s2_data0";
		drive-strength = <8>;
		bias-disable;
	};
	tert_mi2s_sd0_sleep: tert_mi2s_sd0_sleep {
		pins = "gpio123";
		function = "gpio";
		drive-strength = <2>;
		bias-pull-down;
	};
	tert_mi2s_sd1_active: tert_mi2s_sd1_active {
		pins = "gpio124";
		function = "mi2s2_data1";
		drive-strength = <8>;
		bias-pull-down;
	};
	tert_mi2s_sd1_sleep: tert_mi2s_sd1_sleep {
		pins = "gpio124";
		function = "gpio";
		drive-strength = <2>;
		bias-pull-down;
	};
};

#include "waipio-audio.dtsi"
#include "waipio-lpi.dtsi"
#include "waipio-audio-mtp.dtsi"
#include "cape_audio_overlay_common.dtsi"
#include "ovaltine_21841_audio_overlay_common.dtsi"
EOF

cpp -nostdinc -I"$WORK/dts" -I"$ADT" -I"$AK_INC" -I"$OP_INC" -undef -x assembler-with-cpp \
    "$WORK/dts/cape_audio_overlay.dts" "$WORK/dts/cape_audio_overlay.pp.dts"
dtc -@ -Wno-unit_address_vs_reg -Wno-avoid_unnecessary_addr_size -Wno-reg_format \
    -Wno-graph_child_address -Wno-simple_bus_reg -Wno-interrupt_provider \
    -I dts -O dtb -o "$WORK/cape_audio_overlay.dtbo" "$WORK/dts/cape_audio_overlay.pp.dts"

echo "=== [3] Merge cape_audio_overlay.dtbo onto base_clean.dtb via fdtoverlay ==="
fdtoverlay -i "$WORK/base_clean.dtb" -o "$WORK/merged_audio.dtb" "$WORK/cape_audio_overlay.dtbo"
ls -lh "$WORK/merged_audio.dtb"

echo "=== [4] Verify DTBO e0/e1 merge compatibility ==="
for dtbo in /var/tmp/verify618/dtbo_e0.dtbo /var/tmp/verify618/dtbo_e1.dtbo; do
  fdtoverlay -i "$WORK/merged_audio.dtb" -o "$WORK/test_merge.dtb" "$dtbo"
  echo "DTBO merge PASS: $dtbo"
done

echo "=== [5] Repack vendor_boot_a_audio.img ==="
python3 - "$VBOOT_IN" "$WORK/merged_audio.dtb" "$VBOOT_OUT" <<'PY'
import sys, struct, hashlib
vboot_in, new_dtb_p, vboot_out = sys.argv[1], sys.argv[2], sys.argv[3]
data = bytearray(open(vboot_in, 'rb').read())
dtb_off = data.find(b'\xd0\x0d\xfe\xed')
old_dtb_sz = struct.unpack('>I', data[dtb_off+4:dtb_off+8])[0]
page_size = struct.unpack_from('<I', data, 12)[0]
new_dtb = open(new_dtb_p, 'rb').read()
def align_up(x, a): return (x + a - 1) & ~(a - 1)
tail = data[dtb_off + align_up(old_dtb_sz, page_size):]
out = bytearray(data[:dtb_off])
out.extend(new_dtb)
out.extend(b'\x00' * (align_up(len(new_dtb), page_size) - len(new_dtb)))
out.extend(tail)
struct.pack_into('<I', out, 2100, len(new_dtb))
open(vboot_out, 'wb').write(out)
print(f"Wrote {vboot_out}: size={len(out)} dtb_sz={len(new_dtb)} sha256={hashlib.sha256(out).hexdigest()}")
PY
