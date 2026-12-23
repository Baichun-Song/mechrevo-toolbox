## 机械革命黑苹果工具箱 / Mechrevo Toolbox 1.1.11

专为 **机械革命（同方 / Uniwill 模具）黑苹果（Hackintosh，macOS 13–26 Tahoe）** 打造的原生硬件控制套件，深度适配 **极光 Pro i7 4060 极速版 (`GM5AR0O`, i7-12650H + RTX 4060)** 及采用 `INOU0000` / `PNP0C14` (`ABBC0F6F` / `ABBC0F72`) 的同方现代模具。

### 1.1.11 更新说明
本次聚焦性能与结构整理，不改变硬件协议与界面行为：

- **灯效写入不再阻塞主线程**：ITE 8291 键盘（常亮 / 逐键 / 呼吸 / 软件特效 / 校准 / 调色板 / 写闪存）与 8233 灯带（效果 / 颜色 / 睡眠关灯 / 唤醒重放）的 HID 写入迁到后台串行队列 `LightingWriter`，软件特效帧合并为最新一帧。主线程单次阻塞从约 195 ms（逐键）与 160 ms（灯带）降到约 0。ITE 4 区键盘与 EC 背光的快捷背光开关（`applyKeyboardLighting`）仍走原有同步路径，未纳入本次改动。
- **按需轮询**：遥测与电池只在「硬件总览」或「设置」窗口可见时读取；`gpuStats()` 每次 `read()` 只查一次 IORegistry；硬件总览缓存磁盘卷（`onAppear` / 切回 Live 标签时刷新，10 s 节流）与 CPU 频率（首次解析后缓存），并修复 CPU 频率格恒为「—」的问题（`kern.cp_frequency` 在 macOS 不存在，按 `hw.cpufrequency` → `hw.cpufrequency_max` → `kern.cp_frequency` 回退）。
- **代码去重**：新增共享 ITE HID 传输层 `IteHidTransport`（3 个 ITE 控制器共用 IOHIDManager 缓存、匹配、加锁与报告节流）、`MechrevoDevice.require8291` / `send8291` / `requireLightBar`，以及 `ToolboxModel.perform`（收拢 9 处 `do/catch + lastError + refresh`）。
- **结构整理**：`ToolboxModel.swift` 与 `App.swift` 按扩展拆分为 `ToolboxModel+Cooler/LightBar/Lighting/Persistence`、`ToolboxCards+Cooler/Lighting/Performance`（`ab-only` 分支保留单文件形态，功能代码等价）。
- **回归测试**：`tests/test_protocol_math.py` 新增 `test_lighting_off_main_thread`，校验灯光 HID 写入不在主线程执行。

> 注：DMG 由 `hdiutil` 以 HFS+ 格式打包，卷内时间戳等元数据每次构建都不同，因此同一份源码重新打包得到的校验值不会与下方附件一致；请以本 Release 附件的实测校验值为准。

### 附件说明 / Downloads
- `MechrevoToolbox-1.1.11.dmg` — 完整安装包（含 `MechrevoToolbox.app`、`MechrevoWidget.appex`、`OpenCore kext/MechrevoEC.kext`、`Command line/mrctl` 与中文安装说明）
- `MechrevoToolbox-1.1.11.dmg.sha256` — DMG SHA-256 校验值
- `MechrevoToolbox-1.1.11.dmg.md5` — DMG MD5 校验值
- `MechrevoEC-1.1.11.kext.zip` — 独立 OpenCore 内核驱动包（零依赖，无需 `VoodooWMI.kext` / `TongfangEnhancer.kext`）
- `mrctl` — 独立命令行工具

### 核心亮点 / Highlights
- **零依赖双通道内核驱动 (`MechrevoEC.kext`)**：原生支持 `INOU0000` (`ECRR`/`ECRW`) + Uniwill WMI (`PNP0C14` `_WDG`/`_WED`)，内置 Ring-0 硬件防爆盾白名单与 `0x07C3` 断连自动恢复。
- **四档性能模式 & CPU 功耗墙**：办公 / 均衡 / 狂飙 / 自定义模式，支持 PL1/PL2/PL4（自动强制 `PL1 <= PL2` 且 `PL4 >= PL2 + 20W` 防 BD PROCHOT 锁频）与 Intel TCC 温度墙（75–100°C）。
- **全模式风扇控制**：自动 / 一键强冷（Fn+1）/ 手动定速（含 96°C+ 硬件 100% 熔断保护）/ 16 段 `RamFan1p5` 自定义曲线，默认开启黑苹果热管联动（GPU 风扇随 CPU 温度调节）。
- **原生 macOS 26 Tahoe 体验**：Liquid Glass 菜单栏控制中心、硬件热键浮窗 HUD、macOS 14+ 桌面小组件、睡眠唤醒自动恢复、电池充电阈值保护、ITE 4 区 USB HID / EC 键盘背光及硬件快捷开关。

### 快速安装 / Quick Install
1. 如 EFI 中已有 `TongfangEnhancer.kext` 或 `VoodooWMI.kext`，请先在 `config.plist` 中禁用。
2. 将 `MechrevoEC.kext` 放入 `EFI/OC/Kexts/` 并在 `config.plist -> Kernel -> Add` 启用（`Arch: x86_64`），建议先用 U 盘 EFI 测试后重启。
3. 打开 `.dmg` 将 `MechrevoToolbox.app` 拖入 `/Applications`，首次运行如提示未公证可执行：
   ```bash
   xattr -dr com.apple.quarantine /Applications/MechrevoToolbox.app
   ```
