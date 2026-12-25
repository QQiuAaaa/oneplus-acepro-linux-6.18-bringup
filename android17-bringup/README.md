# OnePlus Ace Pro (PGP110 / SM8475 `cape`) — Linux 6.18 + Android 17 完整硬件适配归档

基于主线内核 **Linux 6.18.39 (GKI)** 与 **ColorOS 17 / Android 17 (`PYB110_17.0.2.301`)** 的一加 Ace Pro (`PGP110` / Qualcomm SM8475 `cape`) 完整外置内核模块源码、内核补丁、实机 DTB、构建/刷机脚本与 KernelSU 持久化脚本集合。

> **致谢 / Credits**: 本目录基于 [Shuaige77791/oneplus-acepro-linux-6.18-bringup](https://github.com/Shuaige77791/oneplus-acepro-linux-6.18-bringup) 的前期 6.18 bringup 成果继续推进，补齐了 Wi-Fi 控制、蓝牙控制与音频、NFC、屏下指纹、SLPI 传感器、高通视频硬解/硬编、FastRPC、触摸屏、相机、手电筒、扬声器外放与屏幕亮度线性化等全部核心硬件模块。

---

## 硬件状态总览

| 模块 | 状态 | 对应源码 / 方案 |
| --- | --- | --- |
| **基带 / SIM / MPSS (`qcom_rmtfs_uio.ko`)** | ✅ 正常 | `modules/rmtfs-uio-6.18/` (`qcom_rmtfs_uio.ko` v1.0 `/dev/uio0`) + `ksu-hooks/99-modem-boot.sh` (`remoteproc3` `modem.mdt`) |
| **5G NR_SA 数据 & VoLTE/VoNR 通话 (IPA + RMNET)** | ✅ 正常 | `modules/dataipa-6.18/` + `modules/datarmnet-6.18/` (6 个模块) + `kernel-patches/cape_final_live.dts` (`qcom,ipa@3e00000`) + `ksu-hooks/99-modem-boot.sh` (SELinux `nlmsg` 放行) |
| **Wi-Fi (`ath11k` / WCN6855)** | ✅ 正常 | `modules/wifi-ctrl-6.18/` (`cape_wifi_ctrl.ko`) + `qrtr-mhi.ko` + `ath11k_pci.ko` + `/lib/firmware/ath11k/` |
| **蓝牙控制面 (`qca` / HPNV21)** | ✅ 正常 | `hci_uart.ko` + `btqca.ko` + `/lib/firmware/qca/hpbtfw21.tlv` & `hpnv21.bin` |
| **蓝牙耳机音频 (SW A2DP)** | ✅ 正常 | `scripts/gen_swa2dp_audio_policy.py` + `ksu-hooks/98-bt-swa2dp.sh` (`audio.bluetooth.default.so`) |
| **NFC** | ✅ 正常 | `modules/nfc-6.18/` (`oplus_nfc.ko`) |
| **屏下指纹 (录入 & 解锁)** | ✅ 正常 | `modules/fingerprint-6.18/` (`oplus_fp_common.ko`, `uff_fp_driver.ko`) + 面板 HBM / `uiready` 支持 |
| **传感器 (33 个在线 / SLPI)** | ✅ 正常 | `modules/sensors-6.18/` (`oplus_bsp_sensor_feedback.ko`, `oplus_sensor.ko`, `ssc_interact.ko`) + `modules/fastrpc-6.18/` |
| **视频硬解 / 硬编与录像 (13 个 Codec)** | ✅ 正常 | `modules/video-driver-6.18/` (`msm_video.ko`, `CONFIG_ARCH_WAIPIO=y`, 非安全 `MSM_VIDC_BUF_ARP` + `IS_ERR_OR_NULL(heap)` 防护 + `DMA_BIT_MASK(31)`) |
| **FastRPC (ADSP / SLPI / CDSP)** | ✅ 正常 | `modules/fastrpc-6.18/` (`frpc-adsprpc.ko`, `/dev/adsprpc-smd`) |
| **扬声器外放 (AudioReach + 双 TFA9874)** | ✅ 正常 | `modules/audio-kernel-6.18/` (30 个模块) + `kernel-patches/cape_final_live.dts` (`gpio122/123` MI2S 修正) |
| **原生相机 (0.6x / 1x / 前置 / 微距)** | ✅ 正常 | `modules/camera-kernel-6.18/` (`camera.ko`) + `kernel-patches/0001-android17-6.18-cape-bringup.patch` (`camcc-sm8450.c`) |
| **第三方 / 工程相机** | ✅ 正常 | `scripts/patch_camx_global_swfd.py` + `ksu-hooks/98-camera-swfd.sh` (`camera.qcom.so` 单指令全局 SWFD) |
| **闪光灯 / 手电筒 (PM8350C)** | ✅ 正常 | `modules/leds-flash-6.18/` (`leds-qcom-flash.ko`) + `camera.ko` 4 档手电电流缩放 + DTB 4 通道 `led-sources` |
| **触摸屏 (Synaptics S3910)** | ✅ 正常 | `modules/touchpanel-6.18/` (`oplus_bsp_tp_tcm_S3910.ko` 等 4 个模块) |
| **显示与屏幕亮度调节 (RM692E5)** | ✅ 正常 | `kernel-patches/0001-android17-6.18-cape-bringup.patch` (`panel-oneplus-rm692e5.c` 双背光 + 13-bit→12-bit 线性化) + `modules/devinfo-lcd-6.18/` + `ksu-hooks/98-panel-backlight.sh` |
| **线性马达振感 (Haptics)** | ✅ 正常 | `modules/haptics-6.18/` (`qpnp-pbs.ko`, `qcom-hv-haptics.ko`) |
| **开机存储挂载** | ✅ 正常 | 开机即时挂载 |
| **人脸解锁录入** | ⚠️ 已知问题 | `vendor.oplus.hardware.biometrics.face@1.0-service` 开机卡在 `FaceInternalCleanupClient(userId=999)`（与相机驱动无关） |

---

## 目录结构

```text
android17-bringup/
├── README.md
├── docs/
│   └── BRINGUP_LOG.md                      # 全模块根因分析与修复记录
├── kernel-patches/
│   ├── 0001-android17-6.18-cape-bringup.patch        # 内核树完整 diff (camcc / panel / dts / oplus 头文件)
│   ├── 0002-panel-rm692e5-fp-fix-on-4c5808075.patch  # 合并上游 fix/fingerprint-20261223 后的指纹面板修复补丁
│   ├── include-soc-oplus-extra/                      # 新增的 OPLUS 兼容头文件
│   └── cape_final_live.dts                           # 实机验证通过的完整 vendor_boot_a DTB 反编译源码 (含 IPA 节点修正)
├── modules/                                          # 15 套外置内核模块完整源码 (已剔除构建产物)
│   ├── rmtfs-uio-6.18/                               # 基带 RMTFS UIO 驱动 (qcom_rmtfs_uio.ko)
│   ├── dataipa-6.18/                                 # 高通 IPA/GSI 驱动 (ipa_fmwk / gsim / ipam / ipanetm)
│   ├── datarmnet-6.18/                               # 高通 RMNET 驱动 (rmnet_ctl / rmnet_core)
│   ├── wifi-ctrl-6.18/                               # Wi-Fi 电源与控制 (cape_wifi_ctrl.ko)
│   ├── nfc-6.18/                           # NFC (oplus_nfc.ko)
│   ├── fingerprint-6.18/                   # 屏下指纹 (oplus_fp_common.ko + uff_fp_driver.ko)
│   ├── sensors-6.18/                       # 传感器与 SSC 交互 (oplus_sensor / ssc_interact)
│   ├── video-driver-6.18/                  # 高通视频硬解/硬编 (msm_video.ko)
│   ├── fastrpc-6.18/                       # 高通 FastRPC (frpc-adsprpc.ko)
│   ├── haptics-6.18/                       # X 轴线性马达 (qpnp-pbs + qcom-hv-haptics)
│   ├── leds-flash-6.18/                    # PM8350C 闪光灯驱动 (leds-qcom-flash.ko)
│   ├── devinfo-lcd-6.18/                   # /proc/devinfo/lcd 节点 (oplus_devinfo_lcd.ko)
│   ├── touchpanel-6.18/                    # S3910 触摸屏驱动
│   ├── camera-kernel-6.18/                 # 高通 CamX + OPLUS 相机/闪光灯驱动 (camera.ko)
│   └── audio-kernel-6.18/                  # AudioReach + 双 TFA9874 完整音频栈 (30 个模块)
├── patches/                                # 核心修复单文件速查副本
├── scripts/                                # 内核/外设/音频/DTBO/vendor_dlkm 构建、打包与刷机脚本
└── ksu-hooks/                              # KernelSU post-fs-data.d 持久化脚本
```

---

## 部署与刷机说明

> **安全提示**: 所有刷机流程仅操作 **Slot A** (`boot_a` / `vendor_boot_a` / `vendor_dlkm_a`)，**切勿修改 Slot B、ABL 或 `vbmeta*`，切勿清空 `/data`**，异常时可随时切回 Slot B 保底。

### 1. KernelSU 持久化脚本

将 `ksu-hooks/` 下的脚本推送到设备 `/data/adb/post-fs-data.d/` 并赋予可执行权限：

```bash
adb shell su -c "chmod 755 /data/adb/post-fs-data.d/98-*.sh"
```

- **第三方相机全局 SWFD**：运行 `scripts/patch_camx_global_swfd.py` 从设备原厂 `/vendor/lib64/hw/camera.qcom.so` 生成 `/data/adb/camera.qcom.swfd.so`，由 `98-camera-swfd.sh` 开机自动挂载。
- **蓝牙耳机 SW A2DP**：运行 `scripts/gen_swa2dp_audio_policy.py` 从设备 `/my_product/etc/audio_policy_configuration.xml` 生成 `/data/adb/my_product_audio_policy_swa2dp.xml`，由 `98-bt-swa2dp.sh` 开机自动挂载，并设置：
  ```bash
  adb shell su -c "setprop persist.bluetooth.a2dp_offload.disabled true"
  adb shell su -c "setprop persist.bluetooth.leaudio_offload.disabled true"
  ```
- **背光节点权限**：`98-panel-backlight.sh` 自动修正 `/sys/class/backlight/panel0-backlight/*` 的属主、权限与 SELinux 上下文。
- **基带冷启动与 5G/VoLTE 自动拉起**：将 `ksu-hooks/99-modem-boot.sh` 推送至 `/data/adb/service.d/99-modem-boot.sh`（`chmod 755`），并将编译剥离后的 6 个 IPA/RMNET `.ko` 放入 `/data/adb/ipa_kos/`，冷启动后自动启动 `remoteproc3`（`modem.mdt`）、加载 IPA/RMNET 模块、放行 Linux 6.18 SELinux `netlink_route_socket nlmsg` 扩展权限并重启 `vendor.ipacm` / `vendor.netmgrd` / `vendor.imsdaemon`（仅在 `uname -r == 6.18*` 下生效，不影响 5.10）。

### 2. 完整打包与刷入

使用 `scripts/rebuild_dlkm_618b.sh` 组装并标记 SELinux 上下文生成 `vendor_dlkm_a_618b.img`，再在 Recovery 下用 `scripts/flash_vendor_dlkm_slot_a_recovery.sh` 写入 `vendor_dlkm_a` 并校验 SHA-256。

各硬件模块的详细根因定位与修复记录见 [docs/BRINGUP_LOG.md](docs/BRINGUP_LOG.md)。
