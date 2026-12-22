# OnePlus Ace Pro (PGP110 / SM8475 `cape`) — Linux 6.18 + Android 17 Bringup

基于主线内核 **Linux 6.18.39 (GKI)** 与 **ColorOS 17 / Android 17 (`PYB110_17.0.2.301`)** 的一加 Ace Pro (`PGP110` / Qualcomm SM8475 `cape`) 硬件适配补丁、DTB 修复说明、构建/刷机脚本与 KernelSU 持久化脚本集合。

> **致谢 / Credits**: 本项目基于 [Shuaige77791/oneplus-acepro-linux-6.18-bringup](https://github.com/Shuaige77791/oneplus-acepro-linux-6.18-bringup) 的前期 6.18 bringup 成果继续推进，在此基础上完成了音频外放、蓝牙音频、闪光灯/手电筒、屏幕亮度线性化、全局第三方相机兼容等关键硬件模块适配。

---

## 硬件状态总览

| 模块 | 状态 | 说明 |
| --- | --- | --- |
| 触摸 / 显示 / 亮度调节 | 正常 | 双背光节点 (`ae94000.dsi.0` + `panel0-backlight`) + RM692E5 13-bit → 12-bit 分段线性化曲线 |
| Wi-Fi (`ath11k` / WCN6855) | 正常 | 冷启动自动加载 |
| 蓝牙 (`qca` / HPNV21) | 正常 | 控制面正常；蓝牙耳机音频通过 SW A2DP (`audio.bluetooth.default.so`) 路由 |
| 扬声器外放 (双 TFA9874) | 正常 | AudioReach + AGMIPC + PAL + AudioFlinger，冷启动自动加载 |
| 闪光灯 / 手电筒 (PM8350C) | 正常 | DTB 4 通道 `led-sources = <1 2 3 4>` + 4 档亮度电流缩放 + `CAM_FLUSH_REQ` |
| 原生相机 (0.6x / 1x / 前置 / 微距) | 正常 | 预览、拍照、镜头切换正常 |
| 第三方 / 工程相机 | 正常 | `camera.qcom.so` 单指令全局 SWFD 补丁 (KernelSU `post-fs-data.d` 挂载) |
| 屏下指纹 (录入 & 解锁) | 正常 | 正常录入与解锁 |
| 线性马达振感 | 正常 | 正常振动 |
| NFC | 正常 | 正常 |
| 传感器 (33 个在线) | 正常 | 全部在线 |
| 视频硬解 / 硬编 (13 个 Codec) | 正常 | 正常 |
| 开机存储挂载 | 正常 | 开机即时挂载 |
| 人脸解锁录入 | 已知问题 | `vendor.oplus.hardware.biometrics.face@1.0-service` 在开机时卡在 `BiometricScheduler` 的 `FaceInternalCleanupClient(userId=999)`（与相机驱动无关） |

---

## 目录结构

```text
oneplus-acepro-6.18-android17/
├── README.md
├── docs/
│   └── BRINGUP_LOG.md                 # 各硬件模块根因分析与修复详解
├── patches/
│   ├── audio/
│   │   ├── msm_common.c               # card_state 0666 + Linux 6.18 dummy_dma_open 修复
│   │   └── msm_audio_ion.c            # arm-smmu 32-bit DMA 掩码修复 (0x1fffffff)
│   ├── camera/
│   │   ├── cam_flash_core.c           # QUERYCURR=1500mA + 手电筒 4 档缩放
│   │   └── cam_flash_dev.c            # 新增 CAM_FLUSH_REQ 处理
│   ├── dtb/
│   │   └── cape_618_dtb_notes.dts     # vendor_boot_a DTB 修复说明 (tert_mi2s + 4 通道闪光灯)
│   ├── fastrpc/
│   │   └── adsprpc.c                  # gcinfo[0].rhvm={22,37} + CPU cache sync + unlocked dmabuf
│   └── kernel/
│       └── panel-oneplus-rm692e5.c    # 双背光镜像 + 13-bit→12-bit 亮度曲线线性化
├── scripts/
│   ├── rebuild_dlkm_618b.sh           # 重新打包 vendor_dlkm_a 镜像
│   ├── flash_vendor_dlkm_slot_a_recovery.sh  # Recovery 下写入 vendor_dlkm_a 并校验 SHA-256
│   ├── patch_camx_global_swfd.py      # 生成 camera.qcom.so 全局 SWFD 补丁副本
│   └── gen_swa2dp_audio_policy.py     # 生成 SW A2DP 的 audio_policy_configuration.xml
└── ksu-hooks/
    ├── 98-camera-swfd.sh              # KernelSU post-fs-data.d: 挂载全局 SWFD camera.qcom.so
    ├── 98-panel-backlight.sh          # KernelSU post-fs-data.d: 设置 panel0-backlight 权限与 SELinux 上下文
    └── 98-bt-swa2dp.sh                # KernelSU post-fs-data.d: 挂载 SW A2DP 音频策略
```

---

## 使用与刷机说明

> **安全提示**: 本项目所有刷机流程仅操作 **Slot A** (`boot_a` / `vendor_boot_a` / `vendor_dlkm_a`)，**切勿修改 Slot B、ABL 或 `vbmeta*`，切勿清空 `/data`**，这样在异常时随时可切回 Slot B 保底。

### 1. KernelSU 持久化脚本部署

将 `ksu-hooks/` 下的脚本推送到设备 `/data/adb/post-fs-data.d/` 并赋予可执行权限：

```bash
adb shell su -c "chmod 755 /data/adb/post-fs-data.d/98-*.sh"
```

- **第三方相机全局 SWFD 补丁**: 运行 `scripts/patch_camx_global_swfd.py` 从设备原厂 `/vendor/lib64/hw/camera.qcom.so` 生成 `/data/adb/camera.qcom.swfd.so`，由 `98-camera-swfd.sh` 开机自动 bind-mount。
- **蓝牙耳机 SW A2DP**: 运行 `scripts/gen_swa2dp_audio_policy.py` 从设备 `/my_product/etc/audio_policy_configuration.xml` 生成 `/data/adb/my_product_audio_policy_swa2dp.xml`，由 `98-bt-swa2dp.sh` 开机自动 bind-mount，并配合：
  ```bash
  adb shell su -c "setprop persist.bluetooth.a2dp_offload.disabled true"
  adb shell su -c "setprop persist.bluetooth.leaudio_offload.disabled true"
  ```
- **屏幕背光节点权限**: `98-panel-backlight.sh` 自动修正 `/sys/class/backlight/panel0-backlight/*` 的属主 (`system:graphics`)、权限 (`0666`) 及 SELinux 标签 (`u:object_r:vendor_sysfs_graphics:s0`)。

### 2. 预编译镜像说明

本仓库不提交体积过大的 `.img` / `.ko` / 原厂闭源 `.so` 二进制文件。如需预编译镜像（`vendor_boot_a` + `vendor_dlkm_a`），请查看 GitHub Releases（若已发布）或使用 `scripts/rebuild_dlkm_618b.sh` 自行打包。

详细调试记录与各模块根因见 [docs/BRINGUP_LOG.md](docs/BRINGUP_LOG.md)。
