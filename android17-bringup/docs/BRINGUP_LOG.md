# OnePlus Ace Pro (PGP110 / SM8475) Linux 6.18 + ColorOS 17 全模块 Bringup 记录

本文档汇总基于 Linux 6.18.39 + ColorOS 17 (`PYB110_17.0.2.301`) 全套硬件模块的根因定位与最终修复方案。

---

## 1. Wi-Fi (WCN6855 / `ath11k`)

- **方案**：
  - 编译并加载 `modules/wifi-ctrl-6.18/` (`cape_wifi_ctrl.ko`) 负责 WCN6855 电源与控制时序，配合 `qrtr-mhi.ko` 与主线 `ath11k_pci.ko`。
  - 在 `vendor_dlkm` 的 `/lib/firmware/ath11k/WCN6855/hw2.1/` 打包完整固件，并通过 `debugfs` 为 `/lib/firmware/**` 打上 `u:object_r:vendor_firmware_file:s0` SELinux 标签，解决冷启动固件加载失败问题。

---

## 2. 蓝牙控制面与蓝牙耳机音频 (QCA HPNV21 + SW A2DP)

- **控制面**：
  - 使用 `hci_uart.ko` + `btqca.ko`，将 `hpbtfw21.tlv`、`hpnv21.bin` 打包进 `vendor_dlkm` `/lib/firmware/qca/` 并赋予 `vendor_firmware_file` SELinux 标签。
- **蓝牙耳机音频 (SW A2DP)**：
  - **根因**：ColorOS 17 优先读取 `/my_product/etc/audio_policy_configuration.xml`，其中将 `BT A2DP Out / Headphones / Speaker` 绑定在了 QTI `primary` 模块（PAL A2DP offload），导致蓝牙耳机连接后无声。
  - **修复**：使用 `scripts/gen_swa2dp_audio_policy.py` 将上述 A2DP 输出设备迁移至 `<module name="bluetooth" halVersion="2.0">`（`audio.bluetooth.default.so`），通过 `ksu-hooks/98-bt-swa2dp.sh` 开机 bind-mount，并设置 `persist.bluetooth.a2dp_offload.disabled=true`、`persist.bluetooth.leaudio_offload.disabled=true`。

---

## 3. NFC (`oplus_nfc.ko`)

- **方案**：
  - 将原厂 NFC 驱动适配到 Linux 6.18 内核接口（`modules/nfc-6.18/oplus_nfc_618.c`），在 `vendor_boot_a` DTB 中补齐 NFC 节点与引脚配置（见 `kernel-patches/cape_final_live.dts`），并在 `modules.load` 中早期加载。

---

## 4. 屏下指纹 (录入 & 解锁)

- **方案**：
  - 移植 `modules/fingerprint-6.18/` (`oplus_fp_common.ko`、`uff_fp_driver.ko`)，补齐 6.18 兼容头文件（`compat/fp_618_compat.h`、`compat/touchpanel_event_notify.h`）。
  - 在显示面板驱动 `panel-oneplus-rm692e5.c` 中打通指纹高亮 (HBM) 与 `uiready` 通知链路，配合 `modules/devinfo-lcd-6.18/` (`/proc/devinfo/lcd`) 与 S3910 触摸屏事件通知，指纹录入与锁屏解锁均正常工作。

---

## 5. 传感器 (33 个传感器在线 / SLPI)

- **方案**：
  - 移植 `modules/sensors-6.18/` (`oplus_bsp_sensor_feedback.ko`、`oplus_sensor.ko`、`ssc_interact.ko`)。
  - 使用高通外置 `modules/fastrpc-6.18/` (`frpc-adsprpc.ko`) 替代主线 `fastrpc.ko`，为 ADSP / SLPI / CDSP 提供完整 `/dev/adsprpc-smd` 通道，33 个传感器全部正常上线。

---

## 6. 视频硬解 / 硬编 (`msm_video.ko`，13 个 Codec)

- **方案**：
  - 移植高通外置视频驱动 `modules/video-driver-6.18/` (`msm_video.ko`)，在 `vendor_dlkm` 的 `modules.load` 中移除主线 `venus-core.ko` / `venus-dec.ko` / `venus-enc.ko` 避免冲突。
  - 补齐 6.18 兼容层（`compat_inc/`）与 DTB 视频节点，13 个硬件编解码器全部就绪。

---

## 7. FastRPC (`frpc-adsprpc.ko`)

- **关键修复**：
  - 针对主线 `qcom,fastrpc` DTB 补齐 `gcinfo[0].rhvm = {22, 37}`，解决 ADSP 加载 TFA9874 算法库 (`libtfadsp_rx.so` / `libtfadsp_tx.so`) 时触发 XPU Reset 的问题。
  - 关闭 `UBSAN_SANITIZE`，修复 unlocked dmabuf 与完整 CPU cache sync。

---

## 8. 扬声器外放 (AudioReach + 双 TFA9874)

定位并修复了 5 个叠加问题后，扬声器外放及冷启动自动加载完全恢复正常（完整源码见 `modules/audio-kernel-6.18/`）：

1. **`card_state` 权限不足** (`msm_common.c`)：`libagm.so` 以 `O_RDWR` 打开 `card_state`，将权限调整为 `0666`。
2. **主线 `arm-smmu` 忽略 `qcom,iommu-dma-addr-pool`** (`msm_audio_ion.c`)：显式设置 `dma_set_mask_and_coherent(dev, 0x1fffffffULL)`。
3. **`frpc-adsprpc.ko` 缺少 `gcinfo[0].rhvm`** (`adsprpc.c`)：补齐 `{22, 37}` 防止 XPU 复位。
4. **Linux 6.18 `sound/soc/soc-utils.c` `dummy_dma_open()` 缺陷** (`msm_common.c`)：在 `msm_common_snd_startup()` 中通过 `msm_common_dummy_hw` 补全 runtime hwparams。
5. **主线 `pinctrl-sm8450.c` 与下游 `pinctrl-cape.c` 引脚功能名互换** (`cape_final_live.dts`)：修正 `tert_mi2s_ws_active` (`gpio122 -> mi2s2_data0`) 与 `tert_mi2s_sd0_active` (`gpio123 -> mi2s2_ws`)，使 `tert_mi2s_pinctrl` 正常切换至 `aud_active`。

---

## 9. 相机 (原生相机 + 第三方/工程相机)

- **内核时钟修复** (`kernel-patches/0001-android17-6.18-cape-bringup.patch`)：在 `drivers/clk/qcom/camcc-sm8450.c` 中为 `bps_gdsc`、`ipe_0_gdsc`、`sbi_gdsc` 指定 `.parent = &titan_top_gdsc.pd` 并移除 `HW_CTRL`。
- **相机驱动** (`modules/camera-kernel-6.18/`)：移植 `camera.ko`，移除主线 `qcom-camss.ko`，实现原生相机 0.6x / 1x / 前置 / 微距预览拍照全正常。
- **第三方 / 工程相机全局 SWFD**：
  - 根因：6.18 下不存在 `/dev/synx_device`，非白名单应用会进入 `FDHwNode::PostPipelineCreate()` 触发 `SIGABRT`。
  - 修复：`scripts/patch_camx_global_swfd.py` 对 `/vendor/lib64/hw/camera.qcom.so` 偏移 `0x14cead8` 做单指令 ARM64 修补（`0xb9411388` → `0x1400000b` 即 `b 0x14ceb04`），无条件置位 `m_bNeedSWFD = 1`，由 `ksu-hooks/98-camera-swfd.sh` 开机自动挂载。

---

## 10. 闪光灯与手电筒 (PM8350C)

- **DTB** (`cape_final_live.dts`)：`led-controller@ee00/led-0` 启用 4 路电流通道 `led-sources = <0x01 0x02 0x03 0x04>`。
- **驱动** (`modules/leds-flash-6.18/` + `modules/camera-kernel-6.18/`)：使用干净的主线 `leds-qcom-flash.ko`；`cam_flash_core.c` 中 `QUERYCURR` 返回 `1500mA` 并在 `cam_flash_low()` 实现快捷开关 4 档电流缩放（40/60/80/110 mA）；`cam_flash_dev.c` 补齐 `CAM_FLUSH_REQ` 处理。

---

## 11. 屏幕亮度调节与触摸屏 (RM692E5 + S3910)

- **屏幕亮度** (`panel-oneplus-rm692e5.c`)：
  - 同时注册 `ae94000.dsi.0`（供 HWC / SELinux `genfscon`）与镜像节点 `panel0-backlight`（供 ColorOS `DisplayPanelInterface_Ext` / `sensors-hal`），并由 `ksu-hooks/98-panel-backlight.sh` 设置权限与标签。
  - 针对 ColorOS 下发的 13-bit 亮度值分段拐点（`0..2048 -> 0..3515`，`2048..8191 -> 3515..4045`）做逆映射线性化，输出平滑的 `1..4095` 12-bit DBV 曲线。
- **触摸屏** (`modules/touchpanel-6.18/`)：移植 Synaptics S3910 触摸驱动（4 个 `oplus_bsp_tp_*` 模块）。

---

## 12. 线性马达 (`modules/haptics-6.18/`)

- 移植 `qpnp-pbs.ko` + `qcom-hv-haptics.ko`，配合 DTB 中 `qcom,hv-haptics@f000` 与 `cl_brake@7c` 节点实现正常振感。

---

## 13. 已知遗留问题

- **人脸解锁录入无响应**：`vendor.oplus.hardware.biometrics.face@1.0-service` 在系统启动阶段卡死在 `BiometricScheduler` 的 `FaceInternalCleanupClient(userId=999)`，尚未进入相机打开阶段，属于生物识别服务侧独立问题。
