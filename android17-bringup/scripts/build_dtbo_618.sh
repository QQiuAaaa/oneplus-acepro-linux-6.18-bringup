#!/usr/bin/env bash
set -euo pipefail
export PATH="/home/qqqiuci/kernel_workspace/kernel_platform/prebuilts/kernel-build-tools/linux-x86/bin:/usr/bin:/bin"
OUT_IMG=/home/qqqiuci/acepro-6.18/out_images
WIN_IMG=/mnt/c/Users/QQQiuAaaa/.gemini/antigravity/scratch/acepro-bringup/out_images
WORK=/dev/shm/dtbo_618
rm -rf "$WORK" && mkdir -p "$WORK"

cat > "$WORK/cape_noop_e0.dts" <<'EOF'
/dts-v1/;
/plugin/;

/ {
	qcom,pmic-id = <0x2f 0x00 0x00 0x00 0x00 0x00 0x00 0x00 0x41 0x41>;
	qcom,pmic-id-size = <0x0a>;
	model = "Qualcomm Technologies, Inc. Cape MTP, Ovaltine";
	compatible = "qcom,cape-mtp", "qcom,cape", "qcom,mtp";
	qcom,msm-id = <0x213 0x10000 0x21c 0x10000 0x212 0x10000>;
	qcom,board-id = <0x10008 0x00>;
	oplus,project-id = <0x5552 0x5551>;
	oplus,region-id = <0x01 0x02>;
};
EOF

cat > "$WORK/cape_noop_e1.dts" <<'EOF'
/dts-v1/;
/plugin/;

/ {
	qcom,pmic-id = <0x2f 0x00 0x00 0x00 0x00 0x00 0x00 0x00 0x41 0x41>;
	qcom,pmic-id-size = <0x0a>;
	model = "Qualcomm Technologies, Inc. Cape MTP, Ovaltine";
	compatible = "qcom,cape-mtp", "qcom,cape", "qcom,mtp";
	qcom,msm-id = <0x213 0x10000 0x21c 0x10000 0x212 0x10000>;
	qcom,board-id = <0x10008 0x00>;
	oplus,project-id = <0x5552>;
	oplus,region-id = <0x03>;
};
EOF

dtc -@ -I dts -O dtb -o "$WORK/e0.dtbo" "$WORK/cape_noop_e0.dts"
dtc -@ -I dts -O dtb -o "$WORK/e1.dtbo" "$WORK/cape_noop_e1.dts"

ufdt_apply_overlay /home/qqqiuci/acepro-6.18/out_dtbs/sm8450-cape-full.dtb "$WORK/e0.dtbo" "$WORK/m0.dtb"
ufdt_apply_overlay /home/qqqiuci/acepro-6.18/out_dtbs/sm8450-cape-full.dtb "$WORK/e1.dtbo" "$WORK/m1.dtb"
echo "ufdt_apply_overlay e0 & e1 PASS!"

python3 /home/qqqiuci/kernel_workspace/kernel_platform/prebuilts/kernel-build-tools/linux-x86/bin/mkdtboimg.py create "$OUT_IMG/dtbo_618.img" --page_size=4096 "$WORK/e0.dtbo" --id=0 --rev=0 "$WORK/e1.dtbo" --id=0 --rev=0
truncate -s 25165824 "$OUT_IMG/dtbo_618.img"
cp "$OUT_IMG/dtbo_618.img" "$WIN_IMG/"
sha256sum "$OUT_IMG/dtbo_618.img"
