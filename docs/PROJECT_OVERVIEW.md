# Mechrevo Toolbox 项目说明

> 版本 `1.1.13 (25)` · 更新于 2026-12-24

## 1. 项目定位

Mechrevo Toolbox 是一套面向 **机械革命（同方 / Uniwill 模具）黑苹果（Hackintosh）** 的原生 macOS 硬件控制中心。Windows 下机械革命依赖原厂控制中心与 EC/WMI 交互，macOS 下这些接口没有官方驱动；本项目通过自研零依赖内核驱动 + 原生 SwiftUI 应用，把性能模式、风扇、功耗墙、电池、背光、水冷等硬件控制能力补齐到 macOS，并提供菜单栏控制中心、桌面小组件、快捷键 HUD 与命令行工具。

设计参照 [thinkbook-toolbox](https://github.com/pandariayu/thinkbook-toolbox) 的原生 macOS 工具箱架构；硬件协议综合校准自 [OpenRevo](https://github.com/faintonce/open-revo)、[L-Mechrevo](https://github.com/LiangyuLu-lly/L-Mechrevo)、`tuxedo-drivers` 与 Linux 内核 `uniwill-laptop`，并针对本机实测逐项验证。

### 主要目标

| 目标 | 实现 |
|---|---|
| 零外部 kext 依赖 | 单一 `MechrevoEC.kext` 同时匹配 `INOU0000` 与 Uniwill WMI `PNP0C14`，无需 `VoodooWMI.kext` / `TongfangEnhancer.kext` |
| 写操作安全 | Ring-0 白名单（Hardware Blast Shield）拦截危险寄存器写入，客户端异常断开自动还原 `0x07C3` 门控位 |
| 原生体验 | SwiftUI + Liquid Glass 菜单栏面板（macOS 13–26 Tahoe）、全中文界面、桌面小组件、硬件快捷键 HUD |
| 可自动化 | `mrctl` 命令行覆盖状态查询、模式切换、风扇/功耗墙、电池、水冷与 EC 诊断 |

## 2. 适用硬件与验证环境

- **深度适配机型**：机械革命极光 Pro i7 4060 极速版，主板 `MECHREVO JIGUANGPRO SERIES GM5AR0O`，Intel Core i7-12650H + RTX 4060，macOS 13–26 Tahoe。
- **兼容范围**：采用同方 `INOU0000`（`ECRR`/`ECRW`）或 Uniwill WMI `PNP0C14`（`ABBC0F6F` / `ABBC0F72`）的机械革命笔记本（极光、蛟龙、旷世、翼龙、耀世、无界等）。不同 BIOS 的寄存器细节可能不同，新机型建议先用 `mrctl diag` 核对能力位。
- **外设**：
  - ITE 键盘/灯带 USB HID：`048D:CE00`（4 区键盘）、`048D:600B`（8291 键盘）、`048D:7001`（8233 海岸灯带）
  - 外置水冷：`CoolingSystem LCT21001 / LCT22002`，BLE Nordic UART Service（`6E400001`）
- **本机 Project ID**：`0x1A (26)`；模式键 WMI 事件码 `193 (0xC1)`。

## 3. 系统架构

```
┌─────────────────────────────────────────────────────────────┐
│  表现层  MechrevoToolbox.app                                 │
│  菜单栏控制中心 · 风扇曲线窗口 · 硬件总览 · 快捷键 HUD        │
│  MechrevoWidget.appex (macOS 14+) · mrctl CLI                │
└─────────────────────────────┬───────────────────────────────┘
                              │ @EnvironmentObject ToolboxModel
┌─────────────────────────────▼───────────────────────────────┐
│  领域层  MechrevoKit                                         │
│  MechrevoDevice · ECRegisters · ECConnection · FanCurve      │
│  Sensors · SystemTelemetry · IteHidLighting · CoolerController│
│  SystemInfo · WidgetSnapshot · Localization                  │
└──────┬───────────────────────┬─────────────────────┬─────────┘
       │ IOKit UserClient      │ IOHIDManager        │ CoreBluetooth
┌──────▼─────────────────┐ ┌───▼────────────┐ ┌──────▼──────────┐
│ MechrevoEC.kext        │ │ ITE USB HID    │ │ BLE NUS 水冷机  │
│ Ring-0 白名单防爆盾     │ │ 8291 / 8233 /  │ │ LCT22002        │
│ INOU0000 + WMI 双通道  │ │ 4 区 048D:CE00 │ │ 帧协议 FE..EF   │
│ WMI 热键事件通知       │ └────────────────┘ └─────────────────┘
└──────┬─────────────────┘
       │ ACPI: ECRR / ECRW / _WDG / _WED
┌──────▼───────────────────────────────────────────────────────┐
│  硬件 EC / WMI · CPU/GPU 温度 · 双风扇 · 电池 · 键盘 LED     │
└──────────────────────────────────────────────────────────────┘
```

### 内核驱动接口（`MechrevoEC.kext`）

| Selector | 功能 |
|---|---|
| 0 / 1 | 单字节 EC 读 / 写（写前过 `mrWriteAllowed` 白名单） |
| 2 / 3 | 批量读 / 写 |
| 4 | `GetCapabilities`（返回可用通道与能力位） |
| 5 | `EvaluateWMI`，仅放行 `func == 5 && arg == 0x0D / 0x0E` |
| 异步消息 | `kMRMessageWMIEvent = 0xE3FF8061`，推送机身快捷键事件码 |

白名单与安全规则详见 [`hardware-protocol.md`](hardware-protocol.md) 与 `kext/MechrevoSafety.h`。驱动仅允许 `admin` 组（gid 80）账户建立 UserClient 连接。

## 4. 目录结构

| 路径 | 说明 |
|---|---|
| `kext/` | `MechrevoEC.kext` 源码（`MechrevoEC.cpp/.hpp`、`MechrevoSafety.h`、`Info.plist`、`Makefile`） |
| `app/Sources/MechrevoKit/` | 可复用硬件层：EC 连接与寄存器、设备命令、传感器、风扇曲线、ITE HID 灯效、水冷 BLE 协议、系统信息、遥测、小组件快照、本地化 |
| `app/Sources/MechrevoToolbox/` | SwiftUI 菜单栏应用：`ToolboxModel` 状态机、`App.swift` 主面板、`PanelStyle` 卡片样式、`HUD.swift` 快捷键浮窗、`HardwareOverview.swift` 硬件总览、`FanControlWindow.swift` 曲线窗口、`SettingsView.swift` 设置、`Glass.swift` 液态玻璃材质 |
| `app/Sources/mrctl/` | 命令行工具入口（复用 `MechrevoKit`） |
| `app/Widget/` | `MechrevoWidget.appex`（WidgetKit 桌面小组件） |
| `app/Resources/` | `en.lproj` / `zh-Hans.lproj` 双语本地化 |
| `assets/` | 应用图标源图 |
| `tests/` | `test_kext_safety.cpp`（内核白名单单测）、`test_protocol_math.py`（协议数学与本地化键校验） |
| `docs/` | `hardware-protocol.md`（寄存器与协议参考）、本文件 |
| `build.sh` / `build_local.sh` | 完整构建 / 本地快速构建，产出 `dist/` |
| `make-dmg.sh` | 打包 DMG 并生成 `.sha256` 与 `.md5` |
| `.github/workflows/build.yml` | `macos-15` Runner 自动测试、构建、打包与按 tag 发布 Release |

## 5. 核心功能实现要点

### 5.1 四档性能模式与功耗墙

`MechrevoDevice.setPerformanceMode(_:customProfile:)` 按固定顺序写入 `0x0706`（`0x40` 常规 / `0x41` 自定义）、`0x0751`、`0x07AB`、`0x0767`、`0x045B`、`0x0787`。自定义档另写 `0x0783..0x0786`（PL1/PL2/PL4/TCC），强制 `PL1 ≤ PL2`、`PL4 ≥ PL2 + 20W`，防止同方主板触发 VRM BD PROCHOT 锁频 0.6 GHz。按键事件由 `ToolboxModel.handleHardwareWMIEvent` 处理，1.5 s 去抖，读回寄存器判断固件是否已自行切档，再决定重放写入或推进 `nextCycle`（办公 → 均衡 → 狂飙 → 自定义 → 办公）。

### 5.2 风扇控制与黑苹果热管联动

- 自动温控、一键强冷（`Fn+1` / `0x0751 bit6`）、手动定速 0–100%、16 段 `RamFan1p5` 硬件曲线（`0x0F00..0x0F5F`）。
- 手动定速将 0–95°C 区间写入目标占空比，96°C+ 区间填 `0xC8`（100%），即使软件退出仍有 EC 硬件高温熔断兜底。
- 默认开启 `0x07C5 bit7 = 0`：GPU 风扇随 CPU 温度调节。macOS 不驱动 NVIDIA RTX 4060，GPU 温度读数为 0°C，若独立控制会导致副风扇停转、共享热管积热。
- 副风扇低字节在 `0x046B` 与 `0x046D` 之间存在 BIOS 差异，`Sensors.swift` 自动探测并允许手动覆盖。

### 5.3 灯光系统

| 通道 | 设备 | 能力 |
|---|---|---|
| ITE 8291 键盘 | `048D:600B` | 8 字节 Feature Report；常亮/呼吸/彩虹/跑马等效果、方向、速度、亮度、保存到闪存；「游戏 / 正弦」无公开硬件 opcode，采用 `0x16` 逐键帧 10 FPS 软件渲染 |
| ITE 8233 海岸灯带 | `048D:7001` | 8 字节 Feature payload，控制包 `0x22/0x23/0x21`、颜色包 `0x14`；含「冲突」「流星」等效果 |
| ITE 4 区键盘 | `048D:CE00` | UsagePage `0xFF12`，8 字节报告，4 区颜色 + `0x08` 提交 |
| EC 背光 | `INOU0000` | 单区 RGB / 单白背光、亮度与快捷开关 |

灯光定时（键盘/灯带独立休眠分钟数）与校准模式在 `ToolboxModel` 中实现；输入监视器仅在休眠计时器 > 0 时安装，并做 0.5 s 节流，避免鼠标事件洪泛主线程。

### 5.4 外置水冷（BLE）

`CoolerController.swift` 实现 Nordic UART Service 帧协议 `FE CMD P1..P4 00 EF`，握手 `"sw"` 获取固件版本。支持水泵/风扇无极调速与档位、智慧/安静/均衡/最大散热策略、流量故障检测（`0x32` 每 3 s 查询，连续 2 次异常且连接 ≥ 8 s 才判故障）、加水/待机/熄屏/重设、水箱灯效果与 RGB 调色、宿主侧自动温控（水泵 > 76°C 拉满，风扇按 43/56/69/81°C 阶梯）。

### 5.5 电池、HUD 与硬件总览

- 充电阈值 60/80/100% 与 40–100% 自定义，可选 `0x07C3` 2.5 s 脉冲写入 EC 固件持久生效，客户端断开时内核自动还原门控位。
- `HUD.swift` 监听 WMI 快捷键（模式键、`Fn+1`、`Fn+F6/F7`、摄像头开关等），屏幕右上角弹出原生风格提示。
- `HardwareOverview.swift` 四标签页展示 CPU/GPU 温度与频率、双风扇转速/占空比、电池健康、各卷磁盘容量、水冷状态与 EC 能力位。
- 睡眠唤醒后自动重放性能模式、风扇模式与易失性 Fn 锁状态。

### 5.6 1.1.11 性能与结构优化

1.1.11 在不改变硬件协议与界面行为的前提下，集中解决主线程卡顿、无效轮询与重复代码：

- **灯效 HID 写入移出主线程**：新增 `LightingWriter` 串行队列（`com.mechrevo.toolbox.lighting`），键盘常亮/逐键/呼吸/软件特效/校准帧、调色板、写闪存、灯带、空闲睡眠关灯与唤醒重放全部改为后台执行；主线程先对 `@Published` 灯效状态做 `IteLightingPlan` 快照，后台 `applyIteLightingPlan` 消费。原先逐键写一次约 195 ms、灯带一次约 160 ms 的同步阻塞降到约 0。软件特效与校准帧通过 `submitFrame` 合并为最新一帧，HID 链路慢时丢弃过期帧而不积压。灯效空闲计时器、软件特效与校准定时器均改用 `Timer` 并加入 `RunLoop.main` 的 `.common` 模式，菜单/滑块跟踪期间不再停摆。
- **按需轮询与缓存**：`ToolboxModel.setDetailedPolling(_:)` 由 `HardwareOverviewWindow` 与 `SettingsView` 的 `onAppear/onDisappear` 维护，2 s 轮询只在总览或设置窗口可见时读取 `BatteryInfo` 与 `SystemTelemetry`；`gpuStats()` 每次 `read()` 只查询一次 IORegistry；`HardwareOverview` 缓存磁盘卷（10 s 节流）与 CPU 频率，并按 `hw.cpufrequency` → `hw.cpufrequency_max` → `kern.cp_frequency` 回退读取，修复了 CPU 频率格此前恒为「—」的问题。
- **去重**：`MechrevoKit` 新增共享传输层 `IteHidTransport`，统一 VID `0x048D` 的 IOHIDManager 缓存、设备匹配（`preferredUsage` 区分 `048D:7001` 灯带与 `048D:600B` 键盘共用的 `0xFF03` UsagePage）、加锁与报告节流，3 个 ITE 控制器只保留各自协议逻辑；`MechrevoDevice` 新增 `require8291()` / `send8291(_:)` / `requireLightBar()`；`ToolboxModel.perform(_:refreshAfter:onSuccess:)` 收拢 13 处重复的 `do/catch + lastError + refresh`。
- **回归测试**：`tests/test_protocol_math.py` 新增 `test_lighting_off_main_thread`，按白名单校验所有 `setIte8291*` 调用只出现在 `LightingWriter` 类体、`applyIteLightingPlan` 或 `lightingWriter.submit*` 闭包内，防止后续改动把 HID 写入挪回主线程。
- **分支形态**：同一批改动以两个分支提交——`main`（`57fae81`）包含上述全部内容并按扩展拆分为 `ToolboxModel+Cooler/LightBar/Lighting/Persistence.swift` 与 `ToolboxCards+Lighting/Cooler/Performance.swift`（`ToolboxModel.swift` 2405 → 1384 行、`App.swift` 2000 → 820 行）；`ab-only`（`ad73665`）只含性能与去重改动，保持单文件结构。两者 A+B 代码逐行等价，仅拆分与 `sensorTile` 显式传入 `scheme` 的签名差异。

### 5.7 1.1.12 水冷控制与界面迭代

1.1.12 聚焦外置水冷控制与菜单栏面板体验，不改变 EC / HID / BLE 硬件协议：

- **散热策略「自定义」与转速联动**：`CoolerStrategy` 新增 `custom`；`applyCoolerPumpCustom` / `applyCoolerFanCustom` / 关闭任一 Auto 开关时自动把策略切为 `custom`，两路都回到 Auto 时切回 `smart`；下拉主动选 `custom` 以当前生效占空比冻结自动档；`loadPreferences` 校准旧偏好中策略与泵/扇档位漂移。
- **设备身份行与界面重排**：`ToolboxCards+Cooler.swift` 新增独立设备信息行（完整设备名 + 「已连接」「水流正常/水流故障」状态胶囊，固件版本另起一行），顶部摘要精简；快捷操作上移至转速之后、灯效之前，改为 2×2 + 全宽「重设」，删除沉底设备名与冗余摘要属性。
- **品牌背景**：`PanelStyle.swift` 的 `PanelGlassBackground` 叠加 `MechrevoBrandBackdrop`（45° 机械斜纹、右上角品牌红斜切、右下低透明度 `MECHREVO` 水印），适配明暗与 Reduce Transparency，Canvas 受 Equatable 缓存。

### 5.8 1.1.13 实时功耗与占用率可视化

1.1.13 聚焦性能面板的数据可视化，不改变 EC / HID / BLE 硬件协议：

- **IOReport RAPL 实时功耗**：新增 `MechrevoKit/IOReportPowerReader.swift`，`dlopen` 加载 `/usr/lib/libIOReport.dylib`，订阅 `pmtelemetry_cpu / msr` 的 `MSR_IA32_PKG_ENERGY_STATUS` / `MSR_IA32_PP0_ENERGY_STATUS`，按 `Δ能量 / Δt / 65536` 输出 `LivePower(wholeWatts, packageWatts, coreWatts, source)`。`SystemTelemetryReader.read(battery:)` 每次采样经 `LivePower.compose(...)` 合成整机功耗（口径见 §5.8.1）。无需 root、kext 或辅助工具；RAPL PKG 空闲 ~8 W → 8 核满载 ~19 W，PP0 为核心细分。EC `0x044C / 0x0449` 联合标定后确认与 RAPL 非线性，不采用。
- **功耗模组**：`ToolboxCards+Performance.swift` 的传感器区改为 2×2 网格；功耗卡片含实时整机功耗条（`≈` 前缀表示估算，RAPL PKG 超过 PL1 转红）与 PL1/PL2/PL4 固定功耗墙条，标尺 `max(140 W, PL4)`，右上角为适配器额定功率；悬停提示给出整机功耗的合成来源。
- **占用率模组**：CPU / GPU / 内存 / 电池四条进度条，与功耗四条等高对齐。
- **按需轮询扩展**：`ToolboxModel.panelVisible` 由面板 `.onAppear/.onDisappear` 维护并并入 `wantDetailed`，面板可见时每 2 s 采集遥测，关闭后恢复按需；性能页滚动高度 392 → 494；中英文新增 `Power` / `Utilization` 词条。

#### 5.8.1 整机功耗口径（未发布）

本机 IOReport 全量 1596 个通道中只有 `pmtelemetry_cpu / msr` 带 ENERGY 计数，且仅 PKG / PP0 / PP1 / DDR 四个通道（PP1、DDR 恒为 0），**没有 PSYS / Platform 整机通道**；EC `0x0449 / 0x044C` 无公开定义且与 RAPL 非线性，不能作为功耗来源。因此 `LivePower.compose(packageWatts:coreWatts:battery:)` 分层取值：

| 场景 | `wholeWatts` | `source` |
|---|---|---|
| 电池放电（`Amperage < −50 mA` 且 `Voltage > 0`，且不低于 PKG） | 电池实测 `Voltage × \|Amperage\| / 1e6`，即整机 DC 实际功耗 | `.battery` |
| 插电 / 充电 / 满电静止 | RAPL PKG + `platformBaselineWatts`（5.0 W，含屏幕背光、内存、SSD、风扇、VRM 损耗、无线等非 CPU 域） | `.estimated` |
| 无 RAPL 采样 | `nil` | `.unavailable` |

- 估算值在 UI 显示 `≈` 前缀，悬停提示给出「CPU 封装 + 平台基线」合成式与「本平台无 PSYS 整机通道」说明。
- `Live` 条超过 PL1 变红的判定改用 RAPL PKG（PL1/PL2/PL4 是 CPU 封装功耗墙），不受平台基线影响。
- `SystemTelemetryReader.read(battery:)` 由 `ToolboxModel` 在同一次 2 s 轮询中传入已读取的 `BatteryInfo`，不新增 IORegistry 访问。

## 6. 已知限制与取舍

| 现象 | 原因与处理 |
|---|---|
| **机身模式键旁物理灯珠颜色不随性能模式变化** | 经 EC 全段读写 diff、ITE HID 枚举、WMI 事件与重启/睡眠/自定义档对照实验确认：该灯珠颜色由 EC 固件在初始化阶段设定，macOS 运行时不存在可控寄存器或 HID 通道。已在面板加入「软件灯珠指示器」（办公绿 / 均衡蓝 / 狂飙紫 / 自定义白）作为可见反馈；四档性能切换与 HUD 均正常。 |
| Windows 控制中心「LOGO 灯效」页未移植 | 本机无对应 LOGO 灯控制通道（ITE `048D:7001` 三通道实测无可见效果，EC 无稳定入口），不伪造无效控件。 |
| 「游戏 / 正弦」键盘灯效为软件渲染 | 无公开硬件 opcode，改用逐键帧下发（10 FPS），关闭面板时按休眠策略停止，避免持续占用。 |
| GPU 频率未显示 | macOS 下 NVIDIA 独显无驱动，无可靠的公开频率读取接口；不填伪造数值。 |
| 电池充电阈值默认不持久 | 需显式开启「2.5 秒脉冲写入 EC 固件」才会跨重启生效；不同 BIOS 表现可能不同。 |
| 固件重复 WMI 193 导致性能模式滚档 | 固件可能以 15 s / 208 s 间隔重复发模式事件，3 s 冷却挡不住 `handleHardwareWMIEvent` 的 `nextCycle` 逻辑；功耗墙 PL1/PL2/PL4 不受影响，后续版本修复。 |
| ITE 8291 `kbd on/level` 从熄灭状态点不亮 | `setBrightness` 未清 off 标志 `[0x08,0x00]`，需通过 `kbd color` / `kbd effect` 点亮；后续版本修复。 |
| 电池充电上限偶发 gate 未激活 | `0x07C3` 已为 4/5 时 pulse 跳过 2.5 s 等待，固件锁存竞态（20 轮循环 5 轮复现）；后续版本修复。 |
| GPU 实时功耗不可用 | 当前黑苹果环境 dGPU 未启用，AGPM 仅暴露 `PlimitNS`，IOReport 无功率通道；功耗模组实时条为整机功耗口径（电池实测，或 PKG + 平台基线估算），GPU 功耗未单独计入。 |
| 未经 Apple 公证 | 应用与驱动为 ad-hoc 自签名，首次打开需执行 `xattr -dr com.apple.quarantine /Applications/MechrevoToolbox.app`。 |

## 7. 构建、测试与 CI

```bash
bash build.sh          # kext + app + widget + mrctl → dist/
bash make-dmg.sh       # dist/MechrevoToolbox-<version>.dmg + .sha256 + .md5
python3 tests/test_protocol_math.py
clang++ -std=gnu++17 -O2 -Wall -Wextra -Werror -I kext tests/test_kext_safety.cpp -o /tmp/test_kext_safety && /tmp/test_kext_safety
```

`build_local.sh` 供开发期快速迭代，与 `build.sh` 的差异仅在于 SwiftPM 加了 `--disable-sandbox`；两个脚本各自的 Info.plist 里都写死了 `CFBundleShortVersionString` / `CFBundleVersion`，发版时需一起同步（当前均为 `1.1.13 (25)`），并包含外置水冷所需的蓝牙用途描述键。

`.github/workflows/build.yml` 在 `macos-15` Runner 上执行全部单测与构建，上传 `MechrevoToolbox-macOS` 构建产物；推送 `v*` tag 时自动创建 GitHub Release 并附上 DMG、校验文件、独立 kext zip 与 `mrctl`。

> 注意：Swift 嵌套 `map` 闭包在旧版 Runner 工具链上可能触发类型检查超时。`ToolboxModel.swift` 的软件灯效帧生成已拆分为显式循环与独立小函数，修改时请保持函数粒度，勿重新合并为深层嵌套闭包。

## 8. 版本演进

| 版本 | 主要内容 |
|---|---|
| 1.0.x | 双通道 EC/WMI 驱动、四档性能模式、风扇与曲线、电池阈值、菜单栏应用、小组件、`mrctl` |
| 1.1.0–1.1.2 | 水冷 LCT22002 BLE 协议与控制中心对齐、ITE 8291/8233 灯效、软件灯珠指示器 |
| 1.1.3 | 按 Windows 控制中心补齐灯光定时/校准、水冷策略/水箱灯、硬件总览 CPU 频率与磁盘容量 |
| 1.1.4 | 界面排版重构：分段标签、统一字段行、芯片/按钮网格、本地化键去重 |
| 1.1.5 | 按实机截图自适应滚动区高度，修复中文按钮换行 |
| 1.1.6 | 修复鼠标事件洪泛导致的界面卡顿，缓存玻璃渐变并去掉弹窗高度动画 |
| 1.1.7 | 全面汉化（含水冷枚举、单位与硬件状态），表单行对齐 |
| 1.1.8 | 传感器卡片标签与等高对齐；拆分 `softwareFrame()` 嵌套闭包使 CI 变绿；发布首个 GitHub Release |
| 1.1.9 | 性能模式写入期间冻结面板显示，修复模式选择在 EC 写入时乱跳 |
| 1.1.10 | 水冷 Flow Fault 改为连续 2 次新样本 + 连接 ≥ 8 s 且泵运行才确认；水冷心跳定时器改 `.common` RunLoop；温度缺失保持自动档位；水冷失败信息与动作按钮本地化；`mrctl cooler fan` 档位提前返回修复 |
| 1.1.11 | 性能与结构优化（详见 §5.6）：灯效 HID 写入迁到后台串行队列并合并软件特效帧；遥测/电池仅在总览与设置窗口可见时轮询、`gpuStats()` 只调一次、硬件总览缓存磁盘卷与 CPU 频率；去重抽取 `IteHidTransport`、`ToolboxModel.perform`、`require8291/send8291`；`main` 分支拆分 `ToolboxModel` 与 `App` 卡片为多文件，`ab-only` 分支保留单文件仅含 A+B |
| 1.1.12 | 水冷控制与界面迭代（详见 §5.7）：散热策略新增「自定义」并与泵/扇自动开关双向联动；水冷面板独立设备名称 + 状态行、快捷操作重排；菜单栏面板加入机械革命斜纹/品牌红切角/MECHREVO 水印背景 |
| 1.1.13 | 实时功耗与占用率可视化（详见 §5.8）：IOReport RAPL 实时 CPU 功耗（无需 root）、功耗模组（实时 + PL1/PL2/PL4 + 适配器）、占用率模组（CPU/GPU/内存/电池）；面板可见时启用 2 s 精细轮询 |

## 9. 参考与许可

GPL-3.0-or-later，详见 [`LICENSE`](../LICENSE)。硬件协议细节见 [`hardware-protocol.md`](hardware-protocol.md)。致谢清单见根目录 `README.md`。
