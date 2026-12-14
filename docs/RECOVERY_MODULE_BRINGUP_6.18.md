# Cape 6.18 Recovery 模块调试与 Android 接入

## 当前交付状态（2026-12-13）

当前 Slot A 的 `vendor_dlkm_a` 为充电状态上报版，SHA256 `823a7780f3723f0ffac69f49875d0a38b932842b8a4d59142d6424d991c10249`。相对已验证的 Wi-Fi、蓝牙、按键 DLKM，唯一文件改动为 `lib/modules/oplus_chg.ko`，用于修复 PMIC 固件充电类型到 Linux power_supply 类型的映射及变化通知。完整差异、限制和验证状态见文末“当前已刷入 DLKM 交付说明”。

本文记录 e312020c 上使用 Recovery 临时加载模块、定位故障、验证硬件通信，再打包镜像并回到 Android 验收的流程。设备为 OnePlus Ace Pro，SM8450 / Cape，目标内核为 6.18。

## 已验证基线

2026-12-12 Wi-Fi 验收通过后的镜像如下，文件位于 `C:\op618_work\display_compat_rollback_20261212`。

| 分区 | 文件 | SHA256 |
| --- | --- | --- |
| vendor_a | vendor_a_6.18_brightness_wifi_20261212.img | 23300198f5d93b43a2fccb59d90c835482a424da824342b9aed8994f076f2a49 |
| vendor_dlkm_a | vendor_dlkm_6.18_wifi_firmware_hal_20261212.img | 0c664677e6e9a00a1b4e33343d7df7e3422655c610ff937bedb254416c7eb358 |

Wi-Fi 已完成 Android 5 GHz WPA3-SAE 自动连接、DHCP、VALIDATED、两次关闭重连、网关 30 次 ping 零丢包、DNS、HTTPS、休眠唤醒和局域网 8 MiB 下载校验。局域网测试约 5.33 MB/s。6.6 的参考验收范围止于扫描。

## 工作目录与工具

| 项目 | 路径 |
| --- | --- |
| Windows 工作目录 | C:\op618_work |
| WSL 发行版 | dev，root |
| 内核源码 | /var/tmp/android17-6.18 |
| 内核输出 | /var/tmp/android17-6.18/out-gki |
| 内核工具链 | /opt/qcom66/toolchain/clang-r510928/bin |
| 临时模块构建 | /var/tmp/cape-services-20261212 |
| Android NDK | /opt/ndk/android-ndk-r23b/toolchains/llvm/prebuilt/linux-x86_64/bin |
| ADB | C:\Users\Administrator\AppData\Local\Temp\op66-platform-tools-8464922d\platform-tools\adb.exe |

PowerShell 中把复杂 WSL 操作写入独立 `.sh` 再执行，避免跨 shell 的变量展开和引号转换。设备每次重启后的 `transport_id` 都可能变化，重新执行 `adb devices -l` 后选定当前连接。

## 进入 Recovery 并记录状态

1. Android 下先保存 `logcat -b all`、目标服务 `dumpsys`、`getevent -lp`、相关系统属性。
2. 使用无 USB 串口的 vendor_boot 进入 Recovery，确认 ADB root、启动模式和槽位。
3. 记录 `uname -a`、`/proc/modules`、`/proc/cmdline`、`getenforce` 和镜像 SHA256。
4. 挂载 debugfs，检查延迟探测、设备绑定、IRQ 和运行中的设备树。

```sh
id
getprop ro.bootmode
getprop ro.boot.slot_suffix
getenforce
uname -a
cat /proc/modules
mount -t debugfs none /sys/kernel/debug
cat /sys/kernel/debug/devices_deferred
```

本设备默认经 Recovery 执行刷写。Recovery 的 ADB 排障确有进程抢占时，先确认并结束占用设备的 ADB 实例，再重新连接。

Recovery 图形进程在当前环境反复退出并产生显示 SMMU 日志，调试服务时可以执行 `stop recovery` 停止它，避免日志覆盖。记录该操作，完成调试后按计划重启。

## 原厂数据只读提取

根据实际文件系统挂载，vendor 为 EROFS，当前 vendor_dlkm 为 ext4。固件分区 bluetooth 为 FAT。persist 使用 ext4 的 `ro,noload`。

```sh
mkdir -p /tmp/vendor-ro /tmp/dlkm-ro /tmp/bt-fw-ro /tmp/persist-ro
mount -t erofs -o ro /dev/block/mapper/vendor_a /tmp/vendor-ro
mount -t ext4 -o ro,noload /dev/block/mapper/vendor_dlkm_a /tmp/dlkm-ro
mount -t vfat -o ro /dev/block/by-name/bluetooth_a /tmp/bt-fw-ro
mount -t ext4 -o ro,noload /dev/block/by-name/persist /tmp/persist-ro
```

保存文件的来源、字节数、SHA256 和选择条件。Wi-Fi BDF 使用项目、区域、芯片制造工艺匹配的原厂板级文件。校准数据在 persist 中保持只读提取。

## 构建与依赖

使用运行中内核对应的源码、配置、生成头文件和符号表构建候选模块。

```sh
export PATH=/opt/qcom66/toolchain/clang-r510928/bin:/usr/sbin:/usr/bin:/sbin:/bin
make -C /var/tmp/android17-6.18 O=out-gki M=/var/tmp/cape-services-20261212/keys \
    ARCH=arm64 LLVM=1 LLVM_IAS=1 -j6 modules
llvm-strip --strip-debug /var/tmp/cape-services-20261212/keys/*.ko
modinfo /var/tmp/cape-services-20261212/keys/qcom-pon.ko
modprobe --show-modversions /var/tmp/cape-services-20261212/keys/qcom-pon.ko
```

逐个将导入符号 CRC 与 `out-gki/vmlinux.symvers` 及本轮依赖模块的 `Module.symvers` 对照。打包前保留模块 SHA256、构建日志和依赖顺序。

`insmod` 失败后立即检查 `dmesg`。Android 工具可能将未解析符号显示为 `No such file or directory`，此时继续查依赖。蓝牙实际使用的顺序如下。

```sh
insmod /tmp/dlkm-ro/lib/modules/rfkill.ko
insmod /tmp/dlkm-ro/lib/modules/bluetooth.ko
insmod /tmp/dlkm-ro/lib/modules/btqca.ko
insmod /tmp/dlkm-ro/lib/modules/btbcm.ko
insmod /tmp/dlkm-ro/lib/modules/pwrseq-core.ko
insmod /tmp/dlkm-ro/lib/modules/pwrseq-qcom-wcn.ko
insmod /tmp/dlkm-ro/lib/modules/hci_uart.ko
```

已经加载的依赖保留即可。每次替换模块先确认引用计数和消费者，按消费者到提供者的顺序解绑与卸载，再按提供者到消费者的顺序加载。

## 单轮实验

每轮使用独立目录和明确的候选 SHA256。一次只改变一个待验证因素，记录开始和结束的 `/proc/uptime`，保留完整相关日志。

同一设备由一个执行者控制。早期 Wi-Fi 测试曾发生两个聊天同时改写 `/tmp/wifi-fw` 并 bind/unbind，导致固件与 BDF 组合混合。受影响样本需要重新按干净组合验证。

推荐记录表如下。

| 轮次 | 模块 SHA256 | 固件 SHA256 | DT 属性 | 操作 | 结果与日志 |
| --- | --- | --- | --- | --- | --- |
| 示例 | 指定候选 | 指定 patch 与 NVM | 当前运行树 | bind、up、扫描 | 返回码、事件、时间戳 |

固件可以先复制到 tmpfs，并设置 `firmware_class.path`，在卸载或解绑消费者后重新初始化。

```sh
mkdir -p /tmp/cape-bt-fw/qca
cp /tmp/bt-fw-ro/image/hpbtfw21.tlv /tmp/cape-bt-fw/qca/
cp /tmp/bt-fw-ro/image/hpnv21.bin /tmp/cape-bt-fw/qca/
echo /tmp/cape-bt-fw > /sys/module/firmware_class/parameters/path
```

Recovery 的旧 SELinux 策略对 tmpfs 固件读取和 6.18 的固件权限检查会产生拒绝。需要区分路径不存在、文件 open 被拒和 `system firmware_load` 被拒。

本次使用短暂 permissive 完成硬件对照，并在 PowerShell `finally` 中恢复 Enforcing。每轮结束读取 `getenforce` 验证。Android 正式镜像需在 Enforcing 下验收。

```powershell
try {
    & $adb -t $transport shell 'setenforce 0; /tmp/cape-hci-probe up'
} finally {
    & $adb -t $transport shell 'setenforce 1; getenforce'
}
```

## Wi-Fi 本次定位

1. Cape 的外部 19.2 MHz PCIe PHY 需要原厂寄存器初始化序列，修正在 `drivers/phy/qualcomm/phy-qcom-qmp-pcie.c`。
2. 原厂 HSP2.0 固件在 `WMI_VDEV_SET_WMM_PARAMS_CMDID`，即 20493 后稳定崩溃。使用 PDEV WMM 命令 16390 后通过扫描、VDEV、连接和数据验证。
3. 兼容条件限制为 `oneplus,cape` 且固件构建包含 `WLAN.HSP.2.0-01667`。PDEV WMM 为无线电级设置，MU EDCA 返回 `-EOPNOTSUPP`。
4. 原厂 HAL 还需要 `/dev/wlan` 的 ON、OFF、WAIT_FOR_READY 控制，加入 `cape_wifi_ctrl.ko` 对接。
5. QRTR-MHI 先于 ath11k PCI 加载，固件路径先于模块加载配置。
6. 固件安装到 `/vendor_dlkm/lib/firmware/ath11k/WCN6855/hw2.1` 并标记 `vendor_firmware_file`。补齐 kernel 的 `system firmware_load` 权限后，Android Enforcing 验收通过。

发布模块位于 `/var/tmp/cape-services-20261212/wifi/ath11k-release`。`ath11k-debug` 保留失败实验。

| 固件 | SHA256 |
| --- | --- |
| amss.bin | ecd2c10dc76138e97741f40f6c7fa93e834eebf76622bce9edcf1e63e810968c |
| m3.bin | 170d1a26128da6bec2c8e4c4f54e9ad11a7dfc192278b6644f8737eee82814a7 |
| board.bin，ODM bdwlan.b0c 完整 ELF | 245fa6e452ea120a3a1c6d0b779f5488d2e9643d37b652d2ffcdf8e071bd9a99 |
| regdb.bin | b793d72b06475a021ddd9021d54821591199128f96d0948372ab9f1c36a23431 |

## 按键本次定位

运行树存在 PMK8350 的 `pon@1300` 及已启用的 pwrkey、resin 子节点，但 `CONFIG_POWER_RESET_QCOM_PON` 关闭，PON 父节点没有驱动创建子设备。

临时构建并加载 `reboot-mode.ko`、`qcom-pon.ko` 后，新增 `pmic_pwrkey` 和 `pmic_resin` 输入设备。连同既有 gpio-keys，系统可以注册 KEY_POWER、KEY_VOLUMEUP、KEY_VOLUMEDOWN。

`arch/arm64/configs/cape-full.fragment` 已加入 `CONFIG_POWER_RESET_QCOM_PON=m`，该选项自动选择 REBOOT_MODE。候选 DLKM 加入两个模块及加载依赖。物理键映射以实际按压事件继续核实。

## 蓝牙本次定位

WCN6855 在 `uart20` 上通过 serdev 注册 hci0。原厂 Qualcomm HAL 依赖 `/dev/ttyHS0` 和 `/dev/btpower`，目标内核使用 Linux HCI 管理 UART。

Recovery 读取的芯片信息如下。

| 字段 | 值 |
| --- | --- |
| Product ID | 0x13 |
| SoC version | 0x400c0210 |
| ROM version | 0x0201 |
| 原始 patch version | 0x38e6 |
| patch 文件 | qca/hpbtfw21.tlv |
| NVM 文件 | qca/hpnv21.bin |

| 蓝牙固件 | SHA256 |
| --- | --- |
| hpbtfw21.tlv | 5692eaf49d40a6fc447f07a1429a40dea6f522c3e23604c1960f75e9a71e1594 |
| hpnv21.bin | cec9f60bc6fb1d406538c3b356055f882119afffc8546e44d469b56bb5e6d6d7 |

固件下载后日志出现 `QCA setup on UART is completed`。RAW 和 HCI_USER_CHANNEL 均已通过 Reset、Read Local Version、Read BD_ADDR。Classic Inquiry、LE scan parameter、LE scan enable/disable 返回成功，Recovery 测试期间尚未收到周边设备广播。

Android 接入采用 AIDL v1 `android.hardware.bluetooth.IBluetoothHci/default`，通过 HCI_USER_CHANNEL 与内核交换 H4 包，内核负责电源、UART 和固件加载。接口取自 Android hardware/interfaces 的冻结 v1，hash 为 `f0eb2eb6d3b970cef8fb1b6e22c4ec39a4da5119`。

首轮 Android 验证中，蓝牙进程停在 `BLE_TURNING_ON`。UID1002 日志显示它持续等待 `vendor.qti.hardware.btconfigstore@2.0::IBTConfigStore/default`。原厂 QTI 进程同时提供配置服务，需要保留它并让 AIDL 负责新的 HCI 接口。NDK 生成代码需启用 `BINDER_STABILITY_SUPPORT`，确保服务及回调通过 VINTF 稳定性检查。

服务源文件为 `cape_bluetooth_service_20261212.cpp`，构建脚本为 `build_cape_bluetooth_20261212.sh`。正式验收结果将在末尾补记。

设备的 persist 中缺少 `bluetooth/.bt_nv.bin`，原厂 `bt_nv_cmd(0, 1, ...)` 返回失败。NVM 模板会返回 `00:00:00:00:5A:AD`。服务按原厂启动属性、原厂 NV、`/data/vendor/bluetooth/cape_bdaddr` 顺序选择地址。前两项缺失且持久化文件为空时，使用 `getrandom` 生成本地管理单播地址，锁定文件后写入并 fsync。通过 `0xfc14` 写入控制器，再 Reset 和 Read BD_ADDR 回读校验。该回退方案使用本机持久化地址，设备原厂唯一地址尚未取到。

Recovery 已验证 `0xfc14` 接收大端地址，Read BD_ADDR 返回小端序，Reset 后保持。测试地址只用于本轮 RAM 中验证，正式服务使用持久化来源。

## 打包与刷写

1. 从已通过镜像复制候选，修改已验证模块、固件、加载元数据和对应 HAL 文件。
2. ext4 使用 `e2fsck -fn`，EROFS 使用 `fsck.erofs`。镜像容量与目标 `blockdev --getsize64` 对照。
3. 挂载候选与基线，输出文件差异，核对文件权限、属主、SELinux xattr 和模块 CRC。
4. SELinux 合并编译通过后，在 Android Enforcing 下检查实际 AVC。
5. 传输镜像到 Recovery 的 `/tmp` 后核对 SHA256，再写目标槽位。
6. 写入后按镜像字节数回读并校验 SHA256。
7. 回 Android 前清 misc 前 65536 字节并验证，再重启。

```sh
sha256sum /tmp/candidate.img
blockdev --getsize64 /dev/block/mapper/vendor_dlkm_a
blockdev --setrw /dev/block/mapper/vendor_dlkm_a
dd if=/tmp/candidate.img of=/dev/block/mapper/vendor_dlkm_a bs=4M conv=fsync
sync
head -c IMAGE_BYTES /dev/block/mapper/vendor_dlkm_a | sha256sum
dd if=/dev/zero of=/dev/block/by-name/misc bs=4096 count=16 conv=fsync
head -c 65536 /dev/block/by-name/misc | sha256sum
```

misc 清零区域应为 `de2f256064a0af797747c2b97505dc0b9f3df0de4f489eac731c23ae9ca9cc31`。

本次策略编译沿用已有 Android 17 系统策略与 API32 vendor 策略组合，使用 secilc `-N` 绕过组合中已有的 neverallow 冲突。该编译选择需要在交接时保留说明，运行时以 Enforcing 与实际 AVC 为准。

涉及 DTB 重建时，`sm8450-cape.dtb` 必须使用 `DTC_FLAGS=-@` 并检查 `__symbols__`，再验证当前 DTBO 合并。

## 验收层级

| 层级 | Wi-Fi | 蓝牙 | 按键 |
| --- | --- | --- | --- |
| 探测 | PCIe、固件、wlan0 | UART、固件、hci0 | 父驱动、子设备、event 节点 |
| 协议 | 扫描、认证、DHCP | HCI 命令、扫描结果 | 实际按下和释放 |
| Android | HAL、VALIDATED、传输 | 系统开关、扫描、配对、ACL | InputReader、音量与唤醒 |
| 生命周期 | 关闭重连、休眠唤醒 | 关闭重开、休眠、重连 | 按压、长按、唤醒 |

每级保存证据并填写结果。外设配对、音频等需要对应设备完成实际测试。

## Android 验收进度

修订版 vendor 于 2026-12-12 刷入并回读校验成功，Android 完成启动，SELinux Enforcing。蓝牙进入 ON，初始 7 次退出的问题消失，当轮蓝牙崩溃计数为 0。通过锁屏控制中心执行一次 OFF 到 ON 成功。Android 的 BluetoothRemoteDevices 发现 3 个周边设备，包含 DUAL 和 LE 类型。Wi-Fi 自动恢复原有 5 GHz 连接。

InputReader 已启用 gpio-keys、pmic_pwrkey、pmic_resin，分别使用既有 gpio-keys.kl 与 Generic.kl，识别 KEY_VOLUMEDOWN、KEY_POWER、KEY_VOLUMEUP。Recovery 实体按压抓到三个按键完整 DOWN、UP，映射全部正确。证据文件为 `display_compat_rollback_20261212/keys-rec-physical-events-20261212.log`，事件时间分别为 306.822 至 307.007、307.985 至 308.203、308.977 至 309.169 秒。

## 最终蓝牙与按键镜像

| 镜像 | 字节数 | SHA256 |
| --- | --- | --- |
| vendor_a_6.18_wifi_bt_keys_20261212.img | 730132480 | e5ace71cc65c2e2d0e1aa5ac8e6a6bf2296a8bbd7d92608e96f8002240dc1ce3 |
| vendor_dlkm_6.18_wifi_bt_keys_20261212.img | 159444992 | bbcd0c48d4ae9f086806981df2c565cee6026c2f2d6e4a5da6558735584357c1 |

2026-12-12 21 时重新校验最终 vendor-v3 与 DLKM，差异符合预期。`verify_cape_bt_keys_images_20261212.sh` 默认检查 vendor-v3，也接受第一个参数指定候选。

蓝牙在 20:45 的日志中收到本地 SSP 接受，随后出现 BONDED、加密成功、SDP_SUCCESS 与 11 个 UUID。连接随后由本地空闲路径断开。用户仍报告扫描与连接失败，完整蓝牙验收待继续。最终地址回退方案的重启持久性待验证。

2026-12-12 离线复核补记。原厂 Classic Inquiry 直接通过 GD HCI 虚调用排队，绕过 shim 的常见命令打印。缺少 `Sending command INQUIRY` 日志不足以证明未发命令。20:45:46.212 与 20:45:52.387 已收到 Classic Extended Inquiry Result 并上报 iPhone。iPhone 的 PAN 被共享关闭路径主动断开，HFP client 以 UNKNOWN 策略拒绝入站连接，随后 L2CAP 空闲断开 ACL。扫描延长与显示延迟接管的离线候选、证据、校验和未验收项目见 `C:\op618_work\OFFLINE_BT_DISPLAY_20261212.md`。

## SuperVOOC 状态上报定位

用户实测 SuperVOOC 握手成功、以快充速度充电。无线 ADB 取得同一启动现场，boot ID 为 `dbfb0bea-0db7-4e54-ac6c-cc2bc03fd3f7`。日志归档为 `display_compat_rollback_20261212/charging-bt-bugreport-20261212.zip`，解包位于 WSL `/var/tmp/cape-charging-fault-20261212/bugreport`。

现场证据如下。

- 内核 827.920 秒记录 `chg_en=1, suspend=0, usb_in_status=1`，USB 温度约 29 摄氏度。
- 充电驱动内部 CHGR 记录充电器类型 5、VBUS 5000 mV。随后原厂充电服务记录 `mVoocCharging=1`、快充类型 2、`mChargerVoltage=10000`。
- 电池电量从 16% 持续升至 37%，电池与双充电泵电流在日志中更新。
- `/sys/class/power_supply/usb/type` 持续为 `Unknown`。healthd 明确记录 `usb: Unknown power supply type`，HIDL HealthInfo 报告 CHARGING，但 AC、USB、Wireless 在线状态全部为 0。Android PlugType 为 0。
- 适配代码使用内核 `POWER_SUPPLY_USB_TYPE_APPLE_BRICK_ID` 与固件返回值直接比较。6.6 该值为 9，6.18 在它前面新增两个 SPR AVS 类型，现值为 11。现场固件返回 9，进入 default 并保留 Unknown。

因果链为固定 PMIC 固件 ABI 值 9进入旧代码，6.18 枚举比较失配，USB power_supply 类型保留 Unknown，healthd 无法归类在线电源，Android 插电标志为 0，电池小图标缺失。充电器电压在原厂私有接口中已有 10000 mV 记录，系统级 dumpsys 中仍为 0，该字段的传递路径仍需刷入后核实。

修复将固件值 9命名为固定 ABI 常量，类型分类映射到 USB_DCP。仅在 Linux USB_TYPE 属性出口转换为当前内核枚举，同时把 HVDCP 三种扩展映射为 DCP，把固件 PD_SDP 映射为 SDP。插拔、APSD 完成和 GLINK 恢复时重新安排类型刷新，类型改变后发出 power_supply_changed。类型通知按变化触发，避免与属性读取形成重复工作。

healthd 的 BatteryMonitor::init 只在启动时按 type 枚举充电源，Unknown 类型会跳过。因此 USB power_supply 注册和空载状态使用 USB 类型，online 仍取真实插入状态，确保未插线开机也可被 healthd 发现。插入后继续根据实际识别结果更新 DCP、PD 等类型。

候选只替换最终蓝牙按键 DLKM 中的 `lib/modules/oplus_chg.ko`，已验证导入符号、导入 CRC 与基线一致，ext4 检查通过，文件差异仅有该模块。

| 产物 | SHA256 |
| --- | --- |
| oplus_chg.ko | 0ba5528c768c390695b2cc337f9bfef607ec920a07acc189cc52363c94264bbb |
| vendor_dlkm_6.18_charging_report_20261212.img | 823a7780f3723f0ffac69f49875d0a38b932842b8a4d59142d6424d991c10249 |

构建及打包执行 `wsl -d dev -u root -- bash /mnt/c/op618_work/build_cape_charging_report_20261212.sh`。脚本从基线镜像提取 PMIC GLINK 与 qcom_common 导出 CRC，提供给 modpost，再执行模块导入对照、单文件差异检查与 e2fsck。

设备进入无串口 Recovery 后，执行 `C:\op618_work\flash_cape_charging_report_recovery_20261212.ps1`。脚本核对 root、Recovery、Slot A、镜像容量及本地和传输哈希，写 vendor_dlkm_a 并回读，清 misc 并核对后重启 Android。2026-12-13 已完成写入，分区回读 SHA256 为 `823a7780f3723f0ffac69f49875d0a38b932842b8a4d59142d6424d991c10249`，与候选镜像一致。

Android 验证应覆盖普通 USB、普通充电器和 SuperVOOC 的插入、拔出、重新插入。核对 usb/type、usb/usb_type、usb/online、usb/voltage_now、HealthInfo 与 dumpsys battery 的插电状态和实际图标。USB 描述符故障仍待重新接 PC 后抓取枚举日志。蓝牙扫描、配对与实际连接验收继续保留待办。

日志另有 system_server 读取 battery/capacity 的 EACCES，当前 battery-charger 新路径标签为通用 sysfs。该权限问题需要独立核对标签，当前候选先修复已确认的类型 ABI 与通知链。

## 当前已刷入 DLKM 交付说明

2026-12-13 Slot A 的 `vendor_dlkm_a` 为 `vendor_dlkm_6.18_charging_report_20261212.img`，大小 159444992 字节，SHA256 `823a7780f3723f0ffac69f49875d0a38b932842b8a4d59142d6424d991c10249`。写入后整镜像回读哈希匹配。设备重启前已将 `misc` 前 65536 字节清零并验证。

该镜像以 Wi-Fi、蓝牙和按键候选 `bbcd0c48d4ae9f086806981df2c565cee6026c2f2d6e4a5da6558735584357c1` 为基线。相对该基线，文件系统差异只有 `lib/modules/oplus_chg.ko`。该模块 SHA256 为 `0ba5528c768c390695b2cc337f9bfef607ec920a07acc189cc52363c94264bbb`，构建后导入符号及 CRC 与基线相同，镜像通过 `e2fsck -fn`。

本次实际新增修复在充电状态上报链。PMIC 固件固定 ABI 值 9 映射到当前内核的 USB DCP 类型，HVDCP 变体映射到 DCP，PD_SDP 映射到 SDP。插拔、APSD 完成和 GLINK 恢复后刷新类型，类型变化时通知 power_supply，避免 Android healthd 将正在充电的设备识别为未插电。SuperVOOC 握手和快充协议驱动未改动，修复的是 Android 读取的充电器类型及状态通知。

镜像保留上述基线已有的 Wi-Fi 模块与固件接入、蓝牙 HCI/AIDL 接入和按键 PON 模块。它没有合入 `OFFLINE_BT_DISPLAY_20261212.md` 中的首帧显示接管候选，也没有延迟显示 SMMU attach、面板 probe 电源保持或 DPU runtime-PM 保持改动。`modules.options` 为 `options msm op66_early_drm_client=1`，保留基线早期 DRM client 行为。`arm_smmu_device_reset()` 不由这次 `oplus_chg.ko` 修改触及，也没有证据表明它与本次充电上报改动有关。

设备虽已启动 Android，用户报告面板仍黑。当前能确认的是 DLKM 写入与回读哈希正确，不能据此认定显示已恢复。充电状态的 Android UI 仍需用普通充电器和 SuperVOOC 分别实测插入、拔出、重连及电量图标。离线显示候选 `1fefc00f42e25ff379fae4ef89007bcc0838a6d41e228028a0060da018c04d49` 与本次活动 DLKM 不同，不应当作本次已刷入内容。
