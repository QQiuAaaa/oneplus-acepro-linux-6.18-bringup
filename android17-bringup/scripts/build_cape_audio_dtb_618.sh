#!/usr/bin/env bash
set -euo pipefail

export PATH="/opt/android-ndk-r29/toolchains/llvm/prebuilt/linux-x86_64/bin:/home/qqqiuci/kernel_workspace/kernel_platform/prebuilts/kernel-build-tools/linux-x86/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

KOUT=/var/tmp/android17-6.18/out-gki
OP_SRC=/home/qqqiuci/kernel_workspace
ADT="$OP_SRC/vendor/qcom/proprietary/audio-devicetree"
OP_INC="$OP_SRC/kernel_platform/common/include"
AK_INC=/var/tmp/audio-kernel-6.18/include
BASE_DTB="$KOUT/arch/arm64/boot/dts/qcom/sm8450-cape.dtb"
OUT_DIR=/home/qqqiuci/acepro-6.18/out_dtbs
WORK=/dev/shm/cape_audio_dtb

rm -rf "$WORK"
mkdir -p "$WORK/dts" "$OUT_DIR"

echo "=== [1] Decompile sm8450-cape.dtb, disable conflicting mainline gpr/lpass_tlmm, add swr0..swr3 aliases ==="
dtc -I dtb -O dts -o "$WORK/base.dts" "$BASE_DTB"

python3 - "$WORK/base.dts" "$WORK/base_clean.dts" <<'PY'
import sys, re
dts = open(sys.argv[1]).read()

def disable_node(text, header_pat):
    idx = text.find(header_pat)
    if idx < 0:
        print("Node not found (ok):", header_pat)
        return text
    brace = text.index('{', idx)
    d = 0
    for pos in range(brace, len(text)):
        if text[pos] == '{':
            d += 1
        elif text[pos] == '}':
            d -= 1
            if d == 0:
                end = pos
                break
    block = text[brace:end]
    if 'status = "okay";' in block[:400]:
        block = block.replace('status = "okay";', 'status = "disabled";', 1)
    elif 'status = "disabled";' not in block[:400]:
        block = '{\n\t\t\tstatus = "disabled";' + block[1:]
    print("Disabled mainline node:", header_pat)
    return text[:brace] + block + text[end:]

dts = disable_node(dts, 'pinctrl@3440000 {')
dts = disable_node(dts, 'gpr {')

# Remove mainline swr0..swr3 aliases so AudioReach swr_master paths take effect
dts = re.sub(r'^\s*swr[0-3]\s*=\s*"[^"]*";\s*\n', '', dts, flags=re.M)
swr_aliases = '''
\t\tswr0 = "/soc/spf_core_platform/lpass-cdc/wsa-macro@3240000/wsa_swr_master";
\t\tswr1 = "/soc/spf_core_platform/lpass-cdc/rx-macro@3200000/rx_swr_master";
\t\tswr2 = "/soc/spf_core_platform/lpass-cdc/va-macro@33F0000/va_swr_master";
\t\tswr3 = "/soc/spf_core_platform/lpass-cdc/wsa2-macro@31E0000/wsa2_swr_master";'''
idx_al = dts.index('aliases {')
dts = dts[:idx_al + len('aliases {')] + swr_aliases + dts[idx_al + len('aliases {'):]

open(sys.argv[2], 'w').write(dts)
PY

dtc -@ -Wno-unit_address_vs_reg -Wno-avoid_unnecessary_addr_size -Wno-reg_format \
    -Wno-graph_child_address -Wno-simple_bus_reg -Wno-interrupt_provider \
    -I dts -O dtb -o "$WORK/base_clean.dtb" "$WORK/base_clean.dts"

echo "=== [2] Build cape_audio_overlay.dtbo (with oplus-audio-extend.dtsi for I2C bus 2 dual TFA9874) ==="
cp "$ADT/msm-audio-lpass.dtsi" "$ADT/waipio-audio.dtsi" "$ADT/waipio-lpi.dtsi" \
   "$ADT/waipio-audio-overlay.dtsi" "$ADT/waipio-audio-mtp.dtsi" \
   "$ADT/oplus/cape_audio_overlay_common.dtsi" "$ADT/oplus/ovaltine_21841_audio_overlay_common.dtsi" \
   "$WORK/dts/"

# Populate oplus-audio-extend.dtsi for 6.18 (I2C bus 2: tfa98xx.3-0034 / tfa98xx.3-0035)
cat > "$WORK/dts/oplus-audio-extend.dtsi" <<'EOF'
&soc {
	oplus_audio_drv: oplus,audio-drv {
		compatible = "oplus,asoc-audio";
		/* 6.18: qupv3_se13_i2c (&i2c13) enumerates as I2C bus 2 */
		oplus,speaker-vendor = "nxp";
		oplus,speaker-i2s-id = <2>;
		oplus,speaker-codec-name = "tfa98xx.3-0034", "tfa98xx.3-0035";
		oplus,speaker-codec-dai-name = "tfa98xx-aif-3-34", "tfa98xx-aif-3-35";
	};
};
EOF

python3 - "$WORK/dts" <<'PY'
import sys, re
from pathlib import Path
d = Path(sys.argv[1])
for p in d.glob('*.dtsi'):
    if p.name == 'oplus-audio-extend.dtsi':
        continue
    s = p.read_text()
    s = s.replace('&glink_edge', '&remoteproc_adsp_glink')
    s = s.replace('&adsp_pas', '&remoteproc_adsp')
    s = s.replace('&BOB', '&vreg_bob')
    s = s.replace('&S10B', '&vreg_s10b_1p8')
    s = s.replace('&qupv3_se13_i2c', '&i2c13')
    s = re.sub(r'&aliases\s*\{[^}]*\};', '', s, flags=re.S)
    s = re.sub(r'^\s*fsa4480-i2c-handle\s*=.*;\n', '', s, flags=re.M)
    s = re.sub(r'^\s*qcom,haptics-swr-slave\s*=.*;\n', '', s, flags=re.M)
    s = re.sub(r'^\s*cdc-vdd-swr-haptics-supply\s*=.*;\n', '', s, flags=re.M)
    s = re.sub(r'^\s*swr_haptics:.*?^\s*\};\n', '', s, flags=re.M | re.S)
    s = s.replace(', <&swr_haptics>', '')
    s = s.replace(', "swr-haptics"', '')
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

/* Fix wcd938x cdc-vdd-mic-bias-voltage for 6.18 pmic5_bob (3000000 + n*32000 uV) */
&wcd938x_codec {
	qcom,cdc-vdd-mic-bias-voltage = <3288000 3320000>;
};
EOF

cpp -nostdinc -I"$WORK/dts" -I"$ADT" -I"$AK_INC" -I"$OP_INC" -undef -x assembler-with-cpp \
    "$WORK/dts/cape_audio_overlay.dts" "$WORK/dts/cape_audio_overlay.pp.dts"
dtc -@ -Wno-unit_address_vs_reg -Wno-avoid_unnecessary_addr_size -Wno-reg_format \
    -Wno-graph_child_address -Wno-simple_bus_reg -Wno-interrupt_provider \
    -I dts -O dtb -o "$OUT_DIR/cape_audio_overlay.dtbo" "$WORK/dts/cape_audio_overlay.pp.dts"

echo "=== [3] Merge cape_audio_overlay.dtbo onto base_clean.dtb via ufdt_apply_overlay ==="
ufdt_apply_overlay "$WORK/base_clean.dtb" "$OUT_DIR/cape_audio_overlay.dtbo" "$OUT_DIR/sm8450-cape-audio.dtb"
ls -lh "$OUT_DIR/cape_audio_overlay.dtbo" "$OUT_DIR/sm8450-cape-audio.dtb"

echo "=== [4] Verify oplus,audio-drv & tfa98xx & wcd938x nodes in merged DTB ==="
dtc -I dtb -O dts "$OUT_DIR/sm8450-cape-audio.dtb" 2>/dev/null | grep -E 'oplus,asoc-audio|tfa98xx\.2-0034|wcd938x-codec|waipio-mtp-snd-card' | head -n 20
