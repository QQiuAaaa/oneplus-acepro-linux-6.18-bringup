# OnePlus Ace Pro (`PLK110` / `cape` / `ovaltine_21841`) — Linux 6.18.39 Bring-Up Technical Notes

本文档记录了各子系统适配过程中的关键避坑点、`vendor_a` 最小修改清单，以及音频栈最后 1% 的续接指南。

---

## 1. 原厂分区最小改动清单（不含 `boot`/`vendor_boot`/`dtbo`/`vendor_dlkm`）

经与原厂镜像全量 EROFS diff 核验：`system_a`、`product_a`、`odm_a` **完全未修改**；仅 `vendor_a` 有 20 个文件的最小化适配：
- **显示 / HWC3**：HWC3 composer 与背光控制适配
- **蓝牙**：`android.hardware.bluetooth-service.cape`（AIDL v1）
- **模块加载与固件路径**：`vendor_modprobe.sh` 与 `firmware_class.path`
- **SoundTrigger**：临时禁用避免启动阻塞
- **传感器**：`sensors.ssc.so` 超时规避补丁（待后续 SLPI/SSC 适配后可移除）

---

## 2. 关键问题与修复记录（Pitfalls & Fixes）

### 2.1 显示无缝衔接 + 零花屏闪线
- 对齐 6.6 逻辑，保持 `op66fb` 控制台直到 Android 首帧提交后再由 DRM/MSM 接管，避免早期面板复位。
- DSI 链路稳定在 1100 Mbps，配合 KGSL `gen7_start` 的 `GEN7_CP_AHB_CNTL = 0x1` 修复，彻底消除开机后花屏闪线。

### 2.2 GPU 硬件 DCVS 调频（220–900 MHz）
- **根因**：旧版 `msm_kgsl.ko` 在 `kgsl_618_shims.c` 中保留了 8 个 stub 化的 `qcom_scm_dcvs_*` 函数，遮蔽了 `vmlinux` 中的真实 TrustZone DCVS 符号，导致 GPU 锁死在最低频。
- **修复**：移除这 8 个 stub 并从 `/var/tmp/kgsl-6.18` 重编（500/500 CRC PASS），同时保留 `GEN7_CP_AHB_CNTL = 0x1`。
- **实测**：Recovery 与 Android 下均验证 `tz_init ret=0 core=1 ca=1`，频率在 `220 → 580 → 900 MHz` 动态切换。

### 2.3 USB 热插拔与 ADB
- **根因**：DTB 启用了 `dr_mode="otg"` + `usb-role-switch`，但内核未启用 `CONFIG_UCSI_PMIC_GLINK`，导致主机端报“未知 USB 设备（设备描述符请求失败）”。
- **修复**：cmdLine 保持 `g_serial.enable=0`，编译并注入 `ucsi_glink.ko`（38/38 CRC PASS）。热插拔与 ADB 完全恢复。

### 2.4 电池电量与 SuperVOOC
- 修复 `oplus_chg.ko` 开机初期 SOC 跳变问题，开机直出真实电量与电压（如 `100% / 4291 mV`）。
- 实测满电（100%）时 SuperVOOC 不触发握手并非 bug，而是原厂 `oplus_voocphy.c` 中 `VOOC_HIGH_SOC = 90` 的保护阈值所致。

### 2.5 线性马达（Haptics）
- 移植 `qpnp-pbs.ko` + `qcom-hv-haptics.ko`，在 `vendor_boot` DTB 的 PM8350B 下补齐 `qcom,pbs@1900`、`qcom,hv-haptics@f000` 及 `cl_brake@7c`。
- Recovery 300ms `FF_CONSTANT` 与 Android 系统震动实测均通过。

### 2.6 音频栈（5.10 原厂 AudioReach + 双 TFA9874，99% 就绪）
- **真实硬件拓扑**（源自原厂 `cape_audio_overlay_common.dtsi` & `ovaltine_21841_audio_overlay_common.dtsi`）：
  - 双扬声器**不是** `wsa883x`，而是挂在 `i2c@a94000`（`qupv3_se13_i2c` / 6.18 下为 `i2c13` → 总线 `2`）上的两颗 NXP **`TFA9874` SmartPA**（`tfa98xx@34` `gpio50` 声道 0 + `tfa98xx@35` `gpio51` 声道 1），走 `tert_mi2s`（`gpio121..124`）。
  - 主 Codec 为 `wcd938x`，挂在 `rx_swr_master`（`swr1`）与 `va_swr_master`（`swr2`），复位脚 `gpio43`。
  - 原厂 `vendor_a` 运行 Qualcomm **AudioReach** HAL（`AGMIPC@1.0-service`、`libar-pal.so`、`libagm.so`），需要 `/dev/aud_pasthru_adsp` 与 `waipio-mtp-snd-card`。
- **已解决的 6.18 兼容性问题**：
  - 禁用冲突的主线 DTB 节点 `/soc/pinctrl@3440000` 与 `/soc/remoteproc@3000000/glink-edge/gpr`；
  - 从 `modules.load` 移除 7 个冲突的主线音频模块（`regmap-sdw.ko`、`soundwire-bus.ko`、`snd-soc-wcd-classh.ko`、`snd-soc-wcd-common.ko`、`snd-soc-wcd-mbhc.ko`、`snd-soc-wcd938x-sdw.ko`、`snd-soc-wcd938x.ko`）；
  - 在 `/aliases` 中补齐 `swr0..swr3`，解决 SoundWire `rx_swr_ctrl` 因 `bus_num` 冲突报 `-ENOSPC`；
  - 全套 29 个 5.10 模块（28 个 AudioReach + `tfa98xx-v6_dlkm.ko`）全部通过 6.18 编译与 CRC 校验并在 Android 下加载成功，且 `gpr`、`/dev/aud_pasthru_adsp`、`lpass-cdc`、`rx/tx/va-macro`、`swr1/swr2`、`wcd938x-slave`（RX+TX）、双 `tfa98xx`（`2-0034`/`2-0035`）均已绑定。
- **最后 1% 待完成项**：
  1. 在 Recovery 下 `insmod` 抓完整 `dmesg`，定位 `wcd938x_codec`（`wcd938x_probe` / `wcd938x_bind`）未绑定的具体报错行；
  2. 移植 5.10 `vendor/oplus/kernel/audio/asoc/audio_extend_drv.c` 并开启 `CONFIG_AUDIO_EXTEND_DRV`，在 DTB 中补入 `oplus,audio-drv` 节点（`oplus,speaker-i2s-id = <2>`、`oplus,speaker-codec-name = "tfa98xx.2-0034", "tfa98xx.2-0035"`、`oplus,speaker-codec-dai-name = "tfa98xx-aif-2-34", "tfa98xx-aif-2-35"`），使 `waipio-asoc-snd` 将 `TERT_MI2S` 正确绑定至双 TFA9874。
