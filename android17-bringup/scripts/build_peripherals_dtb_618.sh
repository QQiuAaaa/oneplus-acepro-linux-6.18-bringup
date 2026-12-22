#!/usr/bin/env bash
set -euo pipefail

export PATH="/opt/android-ndk-r29/toolchains/llvm/prebuilt/linux-x86_64/bin:/home/qqqiuci/kernel_workspace/kernel_platform/prebuilts/kernel-build-tools/linux-x86/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

OP_SRC=/home/qqqiuci/kernel_workspace
OUT_DIR=/home/qqqiuci/acepro-6.18/out_dtbs
WORK=/dev/shm/cape_periph_dtb

rm -rf "$WORK"
mkdir -p "$WORK" "$OUT_DIR"

echo "=== [1] Build cape_nfc_overlay.dtbo (SN110T on &i2c9 @ 0x28 + oplus-nfc-chipset) ==="
cat > "$WORK/cape_nfc_overlay.dts" <<'EOF'
/dts-v1/;
/plugin/;

&tlmm {
	nfc_int_active: nfc-int-active-state {
		pins = "gpio46";
		function = "gpio";
		drive-strength = <2>;
		bias-pull-down;
		input-enable;
	};
	nfc_int_suspend: nfc-int-suspend-state {
		pins = "gpio46";
		function = "gpio";
		drive-strength = <2>;
		bias-pull-down;
		input-enable;
	};
	nfc_enable_active: nfc-enable-active-state {
		pins = "gpio34", "gpio45";
		function = "gpio";
		drive-strength = <2>;
		bias-disable;
	};
	nfc_enable_suspend: nfc-enable-suspend-state {
		pins = "gpio34", "gpio45";
		function = "gpio";
		drive-strength = <2>;
		bias-disable;
	};
};

&soc {
	nfc_chipset {
		compatible = "oplus-nfc-chipset";
		chipset-21841 = "SN110T";
		chipset-21842 = "SN110T";
	};
};

&i2c9 {
	status = "okay";
	clock-frequency = <400000>;
	#address-cells = <1>;
	#size-cells = <0>;

	nq@28 {
		compatible = "qcom,sn-nci";
		reg = <0x28>;
		qcom,sn-irq-gpios = <&tlmm 46 0x00>;
		qcom,sn-ven-gpios = <&tlmm 34 0x00>;
		qcom,sn-firm-gpios = <&tlmm 45 0x00>;
		qcom,sn-clkreq-gpios = <&tlmm 35 0x00>;
		qcom,sn-vdd-1p8-supply = <&vreg_s10b_1p8>;
		qcom,sn-vdd-1p8-voltage = <1800000 1800000>;
		qcom,sn-vdd-1p8-current = <157000>;
		interrupt-parent = <&tlmm>;
		interrupts = <46 0>;
		interrupt-names = "nfc_irq";
		pinctrl-names = "nfc_active", "nfc_suspend";
		pinctrl-0 = <&nfc_int_active &nfc_enable_active>;
		pinctrl-1 = <&nfc_int_suspend &nfc_enable_suspend>;
	};
};
EOF

dtc -@ -Wno-unit_address_vs_reg -Wno-avoid_unnecessary_addr_size -Wno-reg_format \
    -Wno-graph_child_address -Wno-simple_bus_reg -Wno-interrupt_provider \
    -I dts -O dtb -o "$OUT_DIR/cape_nfc_overlay.dtbo" "$WORK/cape_nfc_overlay.dts"

echo "=== [2] Build cape_fp_overlay.dtbo (OPLUS UFF optical fingerprint + pm8350c ldo11) ==="
cat > "$WORK/cape_fp_overlay.dts" <<'EOF'
/dts-v1/;
/plugin/;

&tlmm {
	fp_irq_gpio_default: fp-irq-gpio-default-state {
		pins = "gpio40";
		function = "gpio";
		drive-strength = <2>;
		bias-disable;
		input-enable;
	};
	fp_reset_gpio_default: fp-reset-gpio-default-state {
		pins = "gpio41";
		function = "gpio";
		drive-strength = <2>;
		bias-disable;
		output-low;
	};
};

&soc {
	fingerprint_dev {
		status = "okay";
		compatible = "oplus,fp_spi";
		interrupt-parent = <&tlmm>;
		interrupts = <40 0>;
		power-mode = <1>;
		ldo-supply = <&vreg_l9c_2p96>;
		ldo-config = <3000000 3000000 150000>;
		uff,gpio_irq = <&tlmm 40 0x1>;
		uff,gpio_reset = <&tlmm 41 0x0>;
		pinctrl-names = "default";
		pinctrl-0 = <&fp_irq_gpio_default &fp_reset_gpio_default>;
		notify_tpinfo_flag = <1>;
		power-num = <1>;
		power_source_1 {
			power-mode = <1>;
			power-name = "ldo";
			power-config = "ldo-config";
			delay-time = <0>;
		};
	};
};
EOF

dtc -@ -Wno-unit_address_vs_reg -Wno-avoid_unnecessary_addr_size -Wno-reg_format \
    -Wno-graph_child_address -Wno-simple_bus_reg -Wno-interrupt_provider \
    -I dts -O dtb -o "$OUT_DIR/cape_fp_overlay.dtbo" "$WORK/cape_fp_overlay.dts"

echo "=== [3] Build cape_sensor_overlay.dtbo (OPLUS SLPI sensor_fb / ssc_interactive / oplus_sensor) ==="
cat > "$WORK/cape_sensor_overlay.dts" <<'EOF'
/dts-v1/;
/plugin/;
EOF
cat "$OP_SRC/kernel_platform/qcom/proprietary/devicetree/oplus/sensor/ovaltine-oplus-sensor.dtsi" >> "$WORK/cape_sensor_overlay.dts"
sed -i 's/\r$//' "$WORK/cape_sensor_overlay.dts"

dtc -@ -Wno-unit_address_vs_reg -Wno-avoid_unnecessary_addr_size -Wno-reg_format \
    -Wno-graph_child_address -Wno-simple_bus_reg -Wno-interrupt_provider \
    -I dts -O dtb -o "$OUT_DIR/cape_sensor_overlay.dtbo" "$WORK/cape_sensor_overlay.dts"

echo "=== [4] Merge ALL overlays (audio + nfc + fp + sensor) onto sm8450-cape-audio.dtb ==="
if [ -f "$OUT_DIR/sm8450-cape-audio.dtb" ]; then
    ufdt_apply_overlay "$OUT_DIR/sm8450-cape-audio.dtb" "$OUT_DIR/cape_nfc_overlay.dtbo" "$WORK/m1.dtb"
    ufdt_apply_overlay "$WORK/m1.dtb" "$OUT_DIR/cape_fp_overlay.dtbo" "$WORK/m2.dtb"
    ufdt_apply_overlay "$WORK/m2.dtb" "$OUT_DIR/cape_sensor_overlay.dtbo" "$OUT_DIR/sm8450-cape-full.dtb"
    ls -lh "$OUT_DIR"/cape_*_overlay.dtbo "$OUT_DIR/sm8450-cape-full.dtb"
fi
