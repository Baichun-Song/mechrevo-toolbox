## 机械革命黑苹果工具箱 / Mechrevo Toolbox 1.1.13

专为 **机械革命（同方 / Uniwill 模具）黑苹果（Hackintosh，macOS 13–26 Tahoe）** 打造的原生硬件控制套件，深度适配 **极光 Pro i7 4060 极速版 (`GM5AR0O`, i7-12650H + RTX 4060)** 及采用 `INOU0000` / `PNP0C14` (`ABBC0F6F` / `ABBC0F72`) 的同方现代模具。

### 1.1.13 更新说明

本次聚焦性能面板的数据可视化，新增实时 CPU 功耗与占用率模组，不改变 EC / HID / BLE 硬件协议：

- **性能面板新增「功耗」可视化模组**：在温度 / 风扇下方新增功耗卡片，包含实时 CPU 功耗条（绿色，超过 PL1 自动转红，显示到 0.1 W）与 `PL1 / PL2 / PL4` 三条固定功耗墙刻度条，右上角显示适配器额定功率；刻度条标尺随 PL4 自适应（最小 140 W）。
- **性能面板新增「占用率」可视化模组**：实时显示 CPU / GPU / 内存 / 电池四条占用条，与功耗模组 4 行等高对齐；右上角显示内存占用百分比。
- **实时 CPU 功耗数据源（无需 root）**：新增 `MechrevoKit/IOReportPowerReader.swift`，动态加载 `/usr/lib/libIOReport.dylib`，订阅 `pmtelemetry_cpu / msr` 的 Intel RAPL 能量计数器（`MSR_IA32_PKG_ENERGY_STATUS` 与 `MSR_IA32_PP0_ENERGY_STATUS`），按 `Δ能量 / Δt / 65536` 换算瞬时 Package / Core 瓦数，不依赖 kext 或辅助工具。实测空闲约 8 W、8 核满载约 19 W，随负载线性响应；EC `0x044C / 0x0449` 经联合标定确认与 RAPL 非线性，未采用。
- **面板打开即按需轮询**：`ToolboxModel` 新增 `panelVisible`，并入原有详细轮询条件；菜单栏面板可见时按 2 s 周期采集遥测，关闭后恢复按需，不影响 1.1.11 的按需轮询优化。
- **界面适配**：性能页滚动高度 392 → 494，新增中英文 `Power`（功耗）/ `Utilization`（占用率）/ `Live`（实时）词条。

> 注：DMG 由 `hdiutil` 以 HFS+ 格式打包，卷内时间戳等元数据每次构建都不同，因此同一份源码重新打包得到的校验值不会与下方附件一致；请以本 Release 附件的实测校验值为准。

### 已知问题（将在后续版本修复）
- **固件重复 WMI 193 导致性能模式滚档**：固件在较长间隔（约 15 s / 208 s）重复发送模式事件时，3 s 冷却无法拦截，可能把自定义档滚到下一档（不影响功耗墙 PL1/PL2/PL4 的手动设置）。
- **ITE 8291 `kbd on` / `kbd level` 从熄灭状态点不亮**：`setBrightness` 未清除 off 标志，需通过 `kbd color` / `kbd effect` 点亮。
- **电池充电上限偶发 gate 未激活**：`0x07C3` 已为 4/5 时 pulse 跳过 2.5 s 等待，固件锁存存在竞态（20 轮循环测试中 5 轮复现）。
- **App 与 `mrctl` 同时运行会争抢水冷 BLE**：使用 `mrctl cooler` 前请先退出菜单栏 App。
- **GPU 实时功耗暂不可用**：当前黑苹果环境 dGPU 未启用，AGPM 仅暴露 `PlimitNS`，无功率通道，因此只显示 CPU 实时功耗。

### 附件说明 / Downloads
- `MechrevoToolbox-1.1.13.dmg` — 完整安装包（含 `MechrevoToolbox.app`、`MechrevoWidget.appex`、`OpenCore kext/MechrevoEC.kext`、`Command line/mrctl` 与中文安装说明）
- `MechrevoToolbox-1.1.13.dmg.sha256` — DMG SHA-256 校验值
- `MechrevoToolbox-1.1.13.dmg.md5` — DMG MD5 校验值
- `MechrevoEC-1.1.13.kext.zip` — 独立 OpenCore 内核驱动包（零依赖，无需 `VoodooWMI.kext` / `TongfangEnhancer.kext`）
- `mrctl` — 独立命令行工具

### 核心亮点 / Highlights
- **零依赖双通道内核驱动 (`MechrevoEC.kext`)**：原生支持 `INOU0000` (`ECRR`/`ECRW`) + Uniwill WMI (`PNP0C14` `_WDG`/`_WED`)，内置 Ring-0 硬件防爆盾白名单与 `0x07C3` 断连自动恢复。
- **四档性能模式 & CPU 功耗墙**：办公 / 均衡 / 狂飙 / 自定义模式，支持 PL1/PL2/PL4（自动强制 `PL1 <= PL2` 且 `PL4 >= PL2 + 20W` 防 BD PROCHOT 锁频）与 Intel TCC 温度墙（75–100°C）。
- **全模式风扇控制**：自动 / 一键强冷（Fn+1）/ 手动定速（含 96°C+ 硬件 100% 熔断保护）/ 16 段 `RamFan1p5` 自定义曲线，默认开启黑苹果热管联动（GPU 风扇随 CPU 温度调节）。
- **原生 macOS 26 Tahoe 体验**：Liquid Glass 菜单栏控制中心（含机械革命品牌元素、实时功耗与占用率仪表）、硬件热键浮窗 HUD、macOS 14+ 桌面小组件、睡眠唤醒自动恢复、电池充电阈值保护、ITE 4 区 USB HID / EC 键盘背光及外置水冷 BLE 控制（含「自定义」散热策略与设备状态行）。

### 快速安装 / Quick Install
1. 如 EFI 中已有 `TongfangEnhancer.kext` 或 `VoodooWMI.kext`，请先在 `config.plist` 中禁用。
2. 将 `MechrevoEC.kext` 放入 `EFI/OC/Kexts/` 并在 `config.plist -> Kernel -> Add` 启用（`Arch: x86_64`），建议先用 U 盘 EFI 测试后重启。
3. 打开 `.dmg` 将 `MechrevoToolbox.app` 拖入 `/Applications`，首次运行如提示未公证可执行：
   ```bash
   xattr -dr com.apple.quarantine /Applications/MechrevoToolbox.app
   ```
