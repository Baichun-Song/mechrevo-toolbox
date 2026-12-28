# Mechrevo Toolbox（机械革命黑苹果工具箱）

[English](README.en.md) | **简体中文**

> **本分支（`main`）为 Intel x86_64 版**，仅适用于 Intel 平台的机械革命黑苹果笔记本（含 `MechrevoEC.kext`、`mrctl` 与 ClearPower 的 x86_64 构建）；Apple Silicon 机型不适用。

专为 **机械革命（同方 / Uniwill 模具）黑苹果（Hackintosh）** 打造的原生 macOS 硬件控制中心，架构与界面风格参考 [thinkbook-toolbox](https://github.com/pandariayu/thinkbook-toolbox)，硬件底层协议综合校准自 [OpenRevo](https://github.com/faintonce/open-revo)、[L-Mechrevo](https://github.com/LiangyuLu-lly/L-Mechrevo)、`tuxedo-drivers` 与 Linux 内核 `uniwill-laptop`。

针对 **机械革命极光 Pro i7 4060 极速版（主板 `MECHREVO JIGUANGPRO SERIES GM5AR0O`，Intel Core i7-12650H + RTX 4060，macOS 13–26 Tahoe）** 进行了深度适配，同样兼容大多数采用同方 `INOU0000` / `PNP0C14` (`ABBC0F6F` / `ABBC0F72`) ACPI 接口的机械革命笔记本（极光、蛟龙、旷世、翼龙、耀世、无界等）。

---

## 核心功能

- **零依赖内核驱动 (`MechrevoEC.kext`)**
  - 原生匹配同方 `INOU0000`（`ECRR`/`ECRW`）与 Uniwill WMI `PNP0C14`（自动解析 `_WDG` 表获取管理通道 `ABBC0F6F` 与热键事件通道 `ABBC0F72`），**无需安装 `VoodooWMI.kext` 或 `TongfangEnhancer.kext`**。
  - **Ring-0 内核安全防爆盾（Hardware Blast Shield）**：严格白名单过滤读写寄存器，自动拦截危险操作（例如禁止 `0x0F5F = 0x00` 引发 5000 RPM 看门狗锁死、禁止 `0x0786 = 0x00` 触发热关机、仅允许写 `0xFF` 到 `0x0770`），并在客户端异常断开时自动还原 `0x07C3` 门控位。
- **四档性能模式切换**
  - **办公模式 (Office)** / **均衡模式 (Balanced)** / **狂飙模式 (Turbo)** / **自定义模式 (Custom)**，机身模式键与软件面板双向联动，附快捷键 HUD 与面板「软件灯珠指示器」。
  - 自定义模式支持调节 **CPU PL1 / PL2 / PL4 功耗墙** 与 **Intel TCC 温度墙（75–100°C）**，自动强制 `PL1 ≤ PL2` 且 `PL4 ≥ PL2 + 20W`，防止同方主板触发 VRM BD PROCHOT 锁频 0.6 GHz。
- **完整风扇控制与黑苹果热管联动**
  - **自动温控 (Auto)** / **一键强冷 (Max Boost / Fn+1)** / **手动定速 (Manual 0–100%)** / **16 段硬件自定义风扇曲线 (RamFan1p5)**。
  - 手动定速模式写入 96°C+ 硬件高温 100% 熔断保护表，即使软件退出或电脑满载，EC 硬件仍会兜底拉满风扇。
  - **黑苹果专属优化**：默认开启 **「GPU 风扇随 CPU 温度联动」**，解决 macOS 屏蔽 NVIDIA RTX 4060 独显后 GPU 温度恒为 0°C 导致副风扇停转、共享热管积热的问题。
  - 支持双风扇转速、占空比与 CPU/GPU 实时温度监控（内置 `0x046B` / `0x046D` 副风扇低字节自动探测与手动切换）。
- **原生 macOS 26 Tahoe 体验**
  - 菜单栏液态玻璃（Liquid Glass）控制面板（兼容 macOS 13–26），支持浅色 / 深色 / 自动外观、菜单栏温度显示与中英双语界面。
  - **硬件快捷键浮窗 HUD**：监听机身 Q 键切换模式、`Fn+1` 一键强冷、`Fn+F6/F7` 键盘背光、摄像头物理开关等 WMI 事件，在屏幕右上角弹出原生风格透明提示条。
  - **macOS 14+ 桌面小组件 (`MechrevoWidget.appex`)**：小号 / 中号桌面小组件实时呈现 CPU 温度仪表盘、性能模式、双风扇转速与充电上限。
  - **睡眠唤醒自动恢复**：睡眠恢复后自动重新下发性能模式、风扇模式与易失性 Fn 锁状态。
- **电池养护、背光与快捷开关**
  - **电池充电阈值**：预设 60% / 80% / 100% 及 40–100% 自定义上限，支持可选 `0x07C3` 2.5 秒脉冲写入 EC 固件持久化；内置 `AppleSmartBattery` 健康度与功耗读取。
  - **键盘背光与灯效自动适配**：原生 `IOHIDManager` 支持 ITE 8291 键盘（`048D:600B`）、ITE 8233 海岸灯带（`048D:7001`）与 ITE 4 区键盘（`048D:CE00`），提供效果、方向、速度、亮度、定时休眠、校准与保存到闪存；另兼容 EC 单区 RGB 与单白背光。
  - **硬件快捷开关**：Fn 锁、Win/Command 键锁、关机 USB 供电、通电自动开机、摄像头硬件断电开关。
- **外置水冷支持**：通过 BLE Nordic UART 协议对接 `CoolingSystem LCT22002`，支持水泵/风扇无极调速与档位、散热策略、加水/待机/熄屏/重设、流量故障检测、水箱灯效果与 RGB 调色、宿主侧自动温控。
- **硬件总览窗口**：四标签页汇总 CPU/GPU 温度与频率、双风扇转速与占空比、电池健康、各卷磁盘容量与 EC 能力位。
- **完整命令行工具 (`mrctl`)**：方便脚本自动化、实时监控与 EC 诊断；全中文界面（可切换英文）。
- **电源流 Sankey 与实测/正推功耗**：主面板与独立电源窗口共用 `ToolboxSankeyModel`，按电池实测 `电压 × 电流` 与 `RAPL PKG + 屏幕校准 + 平台基线` 正推适配器输入、充电与整机分流，守恒误差 0；预设 PL1/PL2/PL4 随性能模式实时切换，原装 330 W SiC 圆口适配器不再被 SMC 默认 60 W 截断；水冷散热策略独立于性能模式。
- **轻量 companion 应用 (`ClearPower/`)**：AlDente 风格菜单栏电量/充电限制弹窗与绿色 Sankey 流带，与工具箱共用 `platform_baseline.json` 与 `display_cal.json`，可作为独立入口使用。

---

## 项目说明

本项目由零依赖内核驱动 `MechrevoEC.kext`、共享硬件层 `MechrevoKit`、SwiftUI 菜单栏应用、桌面小组件与 `mrctl` 命令行工具组成；除 ACPI EC / WMI 外，还通过 `IOHIDManager` 与 `CoreBluetooth` 分别对接 ITE 灯效与外置水冷。

```text
菜单栏应用 / 小组件 / mrctl
        │  ToolboxModel
MechrevoKit（EC 连接 · 传感器 · 风扇曲线 · ITE HID · 水冷 BLE）
        │  IOKit UserClient          │ IOHIDManager      │ CoreBluetooth
MechrevoEC.kext（Ring-0 白名单）     ITE 键盘/灯带      LCT22002 水冷
        │  ACPI ECRR/ECRW · _WDG/_WED
同方 EC / WMI 硬件
```

| 目录 | 职责 |
|---|---|
| `kext/` | 内核驱动与白名单安全防爆盾 |
| `app/Sources/MechrevoKit/` | EC 寄存器、设备命令、传感器、风扇曲线、ITE HID、水冷 BLE、遥测与本地化 |
| `app/Sources/MechrevoToolbox/` | 菜单栏 UI、状态机、HUD、硬件总览、风扇曲线窗口、设置 |
| `app/Sources/mrctl/` · `app/Widget/` | 命令行工具与 WidgetKit 桌面小组件 |
| `tests/` · `docs/` | 内核白名单/协议单测与硬件协议文档 |
| `ClearPower/` | 轻量 companion 应用源码（Intel x86_64 适配，AlDente 风格弹窗与 Sankey，与主应用共享功耗基线）；详见 [ClearPower 更新说明](ClearPower/CHANGELOG.md) |
| `build.sh` · `make-dmg.sh` · `.github/workflows/build.yml` | 构建、DMG 打包与 GitHub Actions CI |

### 当前 main（未发布同步）

- **修复 WMI 193 自动滚档**：移除 `0x1A` 项目码的 `nextCycle` 滚档，固件自发重发 193/168 时仅按 EC 实际状态同步，不再自动切换性能模式。
- **PL1/PL2/PL4 随模式切换**：`MechrevoDevice.readState()` 增读三组预设 PL 寄存器，功耗卡片按当前模式显示（办公 45/45/145 W、均衡 75/85/145 W、狂暴 210/210/210 W、自定义读 `0x0783..0x0785`）；`mrctl status` 输出 `Active Limits` / `Preset Limits` / `Custom Limits`。
- **330 W 适配器修正**：SMC `AdapterDetails.Watts = 60` 是 USB-C PD 默认协商值，统一映射为原装 330 W SiC 圆口额定功率，不再以 60 W 截断插电估算。
- **电源流 Sankey 与共享基线**：新增 `PlatformBaseline.swift`、`PowerEstimates.swift`、`PowerFlowEstimator.swift`、`PowerFlowModel.swift`、`PowerFlowView.swift`、`PowerFlowMeters.swift`、`ToolboxCards+Power.swift`；拔电放电实测学习基线，插电按 `RAPL + 屏幕 + 基线` 正推，Sankey 守恒。
- **水冷散热策略六档独立控制**：更安静 / 安静 / 均衡 / 最大 / 智慧控制 / 自定义，不与性能模式联动；固定档风扇由低到高为 30 / 40 / 60 / 90%（「最大」90%），智慧控制按 43 / 56 / 69 °C 依次升至 40 / 60 / 90%，仅温度达到 85 °C 及以上才升至 100%；以上风扇规则在「自定义」下豁免（0–100% 原样下发）；仅「自定义」显示水泵电压与无级泵速/风扇滑块（1% 步进），非自定义档隐藏转速与电压选项；「最大」下发原厂原生 Max 帧 `FE 1C 01 02 00 00 00 EF`；「连接成功自动注水」默认开启，每次 BLE 握手成功后自动下发 `FE 19 01 04 50` 注水 68 秒并自动停止，可在快捷操作区勾选关闭。
- **收录 ClearPower 轻量组件**：源码位于 `ClearPower/`，与工具箱共用 `~/Library/Application Support/ClearPower/platform_baseline.json` 与 `display_cal.json`。
- **水箱灯全用例实测与通道互斥修复**：10 种预设（关灯、青色常亮/呼吸、多彩、七彩呼吸、自定义常亮/呼吸、旋转光斑、风扇旋转、风扇彩虹）全部实机抓帧核验；每个预设同时显式下发 `0x1E` 头灯与 `0x33` 风扇灯，消除模式切换残留；青色预设统一 `#00D2FF` 与色板一致；勾选任意复选框可直接接管独占模式，点色板/RGB 滑杆自动升级为自定义常亮或自定义呼吸。详见 **[水箱灯使用说明](docs/WATER_TANK_LIGHT.md)**（[English](docs/WATER_TANK_LIGHT.en.md)）。

### 1.1.13 更新说明

本次聚焦性能面板的数据可视化，新增实时 CPU 功耗与占用率模组，不改变 EC / HID / BLE 硬件协议：

- **功耗可视化模组**：性能页温度 / 风扇下方新增功耗卡片，包含实时 CPU 功耗条（绿色，超过 PL1 自动转红，精确到 0.1 W）与 `PL1 / PL2 / PL4` 三条固定功耗墙刻度条，右上角显示适配器额定功率；刻度标尺随 PL4 自适应（最小 140 W）。
- **占用率可视化模组**：实时显示 CPU / GPU / 内存 / 电池四条占用条，与功耗模组 4 行等高对齐；右上角显示内存占用百分比。
- **无需 root 的实时整机功耗**：新增 `MechrevoKit/IOReportPowerReader.swift`，动态加载 `/usr/lib/libIOReport.dylib`，订阅 `pmtelemetry_cpu / msr` 的 Intel RAPL 能量计数器（`MSR_IA32_PKG_ENERGY_STATUS` 等），按 `Δ能量 / Δt / 65536` 换算瞬时瓦数。本机无 PSYS 整机通道，`LivePower.compose` 分层合成整机功耗：电池放电时取电池实测 `电压 × 电流`；插电时取 RAPL PKG + 5 W 平台基线（显示 `≈` 估算值，悬停提示给出合成式）。实测 PKG 空闲约 8 W、8 核满载约 19 W，随负载线性响应；不依赖 kext 或辅助工具。EC `0x044C / 0x0449` 经联合标定确认与 RAPL 非线性，未采用。
- **面板打开即按需轮询**：`ToolboxModel` 新增 `panelVisible`，菜单栏面板可见时按 2 s 周期采集遥测，关闭后恢复按需，不影响 1.1.11 的按需轮询优化。
- **界面适配与本地化**：性能页滚动高度 392 → 494，新增中英文 `Power`（功耗）/ `Utilization`（占用率）/ `Live`（实时）词条。

已知问题：WMI 193 滚档已在当前 main 修复；其余（ITE 8291 `kbd on/level` 从熄灭状态点不亮、电池充电上限偶发 gate 未激活、App 与 `mrctl` 争抢水冷 BLE、GPU 实时功耗在 dGPU 未启用时无 IOReport 功率通道）将在后续版本修复。详见 [1.1.13 Release Notes](docs/release-notes-v1.1.13.md)。

### 1.1.12 更新说明

本次聚焦外置水冷控制与菜单栏界面体验，不改变 EC / HID / BLE 硬件协议：

- **散热策略新增「自定义」并与转速控件双向联动**：手动拖泵/扇滑块、调泵电压或关闭任一「自动」开关时，策略自动切为「自定义」；两路都回到「自动」时自动切回「智慧控制」。在下拉中主动选「自定义」会以当前生效占空比冻结自动档，不会突变转速；启动时校准旧版本遗留的策略与档位不一致。
- **水冷界面重排与设备状态独立展示**：新增独立设备信息行，完整显示设备名称（如 `CoolingSystem LCT22002`），后跟「已连接」「水流正常 / 水流故障」状态胶囊；固件版本移至下一行，顶部摘要精简为连接状态与「断开」按钮。
- **快捷操作位置与布局优化**：快捷操作上移至转速调节之后、折叠式水冷灯效之前，改为 2 列 × 2 行 + 全宽「重设」，消除空缺格与沉底设备名。
- **机械革命品牌背景元素**：菜单栏面板叠加 45° 机械斜纹、右上角品牌红斜切角与右下低透明度 `MECHREVO` 水印；适配深色/浅色与「减弱透明度」，Canvas 随 Equatable 缓存。

已知问题（将在后续版本修复）：固件重复 WMI 193 导致性能模式滚档、ITE 8291 `kbd on/level` 从熄灭状态点不亮、电池充电上限偶发 gate 未激活、App 与 `mrctl` 争抢水冷 BLE。详见 [1.1.12 Release Notes](docs/release-notes-v1.1.12.md)。

### 1.1.11 更新说明

1.1.11 聚焦性能与结构整理，不改变硬件协议与界面行为：

- **灯效写入不再阻塞主线程**：ITE 8291 键盘（常亮/逐键/呼吸/软件特效/校准/调色板/写闪存）与 8233 灯带（效果/颜色/睡眠关灯/唤醒重放）的 HID 写入迁到后台串行队列 `LightingWriter`，软件特效帧合并为最新一帧；主线程单次阻塞从约 195 ms（逐键）与 160 ms（灯带）降到约 0。ITE 4 区键盘与 EC 背光的快捷背光开关（`applyKeyboardLighting`）仍走原有同步路径，未纳入本次改动。
- **按需轮询**：遥测与电池只在「硬件总览」或「设置」窗口可见时读取；`gpuStats()` 每次 `read()` 只查一次 IORegistry；硬件总览缓存磁盘卷（`onAppear`/切回 Live 标签时刷新，10 s 节流）与 CPU 频率（首次解析后缓存），并修复 CPU 频率格恒为「—」的问题（`kern.cp_frequency` 在 macOS 不存在，按 `hw.cpufrequency` → `hw.cpufrequency_max` → `kern.cp_frequency` 回退）。
- **代码去重**：新增共享 ITE HID 传输层 `IteHidTransport`（3 个 ITE 控制器共用 IOHIDManager 缓存、匹配、加锁与报告节流）、`MechrevoDevice.require8291/send8291/requireLightBar`，以及 `ToolboxModel.perform`（收拢 9 处 `do/catch + lastError + refresh`）。
- **分支形态**：`main`（`57fae81`）在以上基础上把 `ToolboxModel.swift` / `App.swift` 按扩展拆为多个文件；`ab-only`（`ad73665`）仅含性能与去重改动、保持单文件。两者功能代码等价；后续的文档提交不改变该差异。
- 回归测试：`python3 tests/test_protocol_math.py` 新增 `test_lighting_off_main_thread` 校验灯光 HID 写入不在主线程执行。

完整架构、寄存器与协议要点、已知限制及版本演进见 **[docs/PROJECT_OVERVIEW.md](docs/PROJECT_OVERVIEW.md)**，寄存器逐项说明见 **[docs/hardware-protocol.md](docs/hardware-protocol.md)**。

## 编译构建（在 macOS 上）

由于内核扩展（`.kext`）和 macOS 应用（`.app` / `.appex` / `.dmg`）依赖 Apple macOS SDK 与 Swift 工具链，可通过以下两种方式之一编译：

### 方式一：直接在你的黑苹果 macOS 上编译

确保已安装 Xcode Command Line Tools（`xcode-select --install`），在项目根目录执行：

```bash
cd mechrevo-toolbox
bash build.sh
bash make-dmg.sh
```

编译产物位于 `dist/` 目录：
- `dist/MechrevoEC.kext` — OpenCore 内核驱动
- `dist/MechrevoToolbox.app` — 菜单栏应用（内含 `MechrevoWidget.appex` 桌面小组件）
- `dist/mrctl` — 命令行工具
- `dist/MechrevoToolbox-<版本号>.dmg` — 完整安装包镜像，以及 `.sha256` / `.md5` 校验文件（当前版本 `1.1.13`）

### 发行包校验值（v1.1.13）

以下校验值对应 [GitHub Release v1.1.13](https://github.com/Baichun-Song/mechrevo-toolbox/releases/tag/v1.1.13) 附件中的 `MechrevoToolbox-1.1.13.dmg`（由 `build.sh` / `make-dmg.sh` 打包，同目录下附有 `.sha256` / `.md5` 校验文件）：

| 文件 | 算法 | 校验值 |
|---|---|---|
| `MechrevoToolbox-1.1.13.dmg` | MD5 | `e14c92099d35a9dcd3d9f4c922fe7c3e` |
| `MechrevoToolbox-1.1.13.dmg` | SHA-256 | `5f2d45c6b10246260e72f57dc983b7b6e0f7fd20ea1f8e7b5e9247fbfa30c34b` |

#### 下载并校验 Release 附件（完整步骤）

以 v1.1.13 为例，在 macOS 终端中执行：

```bash
mkdir -p ~/Downloads/MechrevoToolbox-1.1.13 && cd ~/Downloads/MechrevoToolbox-1.1.13
BASE="https://github.com/Baichun-Song/mechrevo-toolbox/releases/download/v1.1.13"

# 1. 下载 DMG 与校验文件（-L 跟随重定向；网络不稳时可加 -C - 断点续传）
curl -L -O "$BASE/MechrevoToolbox-1.1.13.dmg"
curl -L -O "$BASE/MechrevoToolbox-1.1.13.dmg.sha256"
curl -L -O "$BASE/MechrevoToolbox-1.1.13.dmg.md5"

# 2. 确认文件大小与 Release 元数据一致（应为 4828301 字节）
stat -f%z MechrevoToolbox-1.1.13.dmg

# 3. 计算 MD5 与 SHA-256
md5 -q MechrevoToolbox-1.1.13.dmg
shasum -a 256 MechrevoToolbox-1.1.13.dmg

# 4. 用 Release 附带的 .sha256 文件自动比对（应输出 OK）
shasum -a 256 -c MechrevoToolbox-1.1.13.dmg.sha256

# 5. 与 .md5 文件比对（应输出 MATCH）
[ "$(md5 -q MechrevoToolbox-1.1.13.dmg)" = "$(cat MechrevoToolbox-1.1.13.dmg.md5)" ] && echo MATCH || echo MISMATCH

# 6. 验证 DMG 镜像完整性（末尾应输出 checksum is VALID）
hdiutil verify MechrevoToolbox-1.1.13.dmg
```

预期输出（2026-12-24 本地实测，与 Release 附带校验文件一致）：

```text
4828301
e14c92099d35a9dcd3d9f4c922fe7c3e
5f2d45c6b10246260e72f57dc983b7b6e0f7fd20ea1f8e7b5e9247fbfa30c34b  MechrevoToolbox-1.1.13.dmg
MechrevoToolbox-1.1.13.dmg: OK
MATCH
hdiutil: verify: checksum of "MechrevoToolbox-1.1.13.dmg" is VALID   # hdiutil verify 的末行（其余为 CRC32 校验行）
```

> 注：DMG 由 `hdiutil` 以 HFS+ 格式打包，卷内时间戳等元数据每次构建都不同，因此自行重新打包得到的校验值不会与上表一致；请以 Release 附件的校验值为准。

### 方式二：通过 GitHub Actions 云端自动编译

将本仓库推送至 GitHub 后，`.github/workflows/build.yml` 会在 `macos-15` Runner 上自动运行内核安全单元测试并打包 `dist/` 产物，直接在 Actions 页面下载 `MechrevoToolbox-macOS` 即可。

---

## 安装指南（OpenCore）

### 1. 安装 `MechrevoEC.kext`

> **冲突提示**：如果你的 EFI 中已加载 `TongfangEnhancer.kext` 或 `VoodooWMI.kext`，请先在 `config.plist` 中将其 `Enabled` 改为 `false`，避免争抢 `INOU0000` / `PNP0C14` ACPI 节点。建议先在 U 盘测试 EFI 中验证。

1. 将 `MechrevoEC.kext` 复制到 `EFI/OC/Kexts/`。
2. 在 `EFI/OC/config.plist` 的 `Kernel -> Add` 中加入如下条目：

```xml
<dict>
    <key>Arch</key>
    <string>x86_64</string>
    <key>BundlePath</key>
    <string>MechrevoEC.kext</string>
    <key>Comment</key>
    <string>Mechrevo / Tongfang EC &amp; WMI driver</string>
    <key>Enabled</key>
    <true/>
    <key>ExecutablePath</key>
    <string>Contents/MacOS/MechrevoEC</string>
    <key>MaxKernel</key>
    <string></string>
    <key>MinKernel</key>
    <string></string>
    <key>PlistPath</key>
    <string>Contents/Info.plist</string>
</dict>
```

3. 保存并重启 macOS。可在终端验证驱动是否成功加载：

```bash
kextstat | grep -i mechrevo
ioreg -l -w0 | grep -E "local_mechrevo_(EC|WMI)"
```

### 2. 安装应用与桌面小组件

1. 将 `MechrevoToolbox.app` 拖入 `/Applications`（应用程序）并打开。
2. 若 macOS 提示“无法验证开发者”，可执行：
   ```bash
   xattr -dr com.apple.quarantine /Applications/MechrevoToolbox.app
   ```
3. **管理员权限**：基于安全策略，`MechrevoEC.kext` 仅允许 `admin` 组（gid 80）账户连接 UserClient。
4. **桌面小组件（macOS 14+）**：右键桌面 → 编辑小组件 → 搜索 **“机械革命”** 或 **“Mechrevo”** 添加小号 / 中号状态卡片。

---

## 命令行 `mrctl` 示例

```bash
mrctl status                         # 查看机型、驱动通道、模式、温度、双风扇转速与电池状态
mrctl perf office                    # 切换至办公模式
mrctl perf balanced                  # 切换至均衡模式
mrctl perf turbo                     # 切换至狂飙模式
mrctl fan boost on                   # 开启一键强冷 (100%)
mrctl fan manual 55 55               # 锁定双风扇 55%（96°C 自动触发硬件 100% 保护）
mrctl fan curve quiet                # 写入静音 16 段硬件风扇曲线（默认 GPU 跟随 CPU 温度）
mrctl fan auto                       # 恢复 EC 自动风扇控制
mrctl tdp 55 75 115 92               # 自定义功耗墙：PL1=55W PL2=75W PL4=115W TCC=92°C
mrctl battery 80 --pulse             # 设置 80% 充电上限并通过 2.5s 脉冲写入 EC 持久化
mrctl battery off                    # 恢复 100% 充满
mrctl fnlock on                      # 开启 Fn 锁
mrctl kbd color 00D2FF 3             # 设置键盘青色常亮（亮度 3/4）
mrctl kbd rainbow 4                  # 设置键盘彩虹波浪（亮度 4/4）
mrctl sensors watch 1                # 每秒刷新温度与风扇转速
mrctl keys                           # 实时监听机身 WMI 快捷键事件码
mrctl diag                           # 输出完整硬件与 EC 寄存器诊断快照
```

---

## 常见问题排查

1. **驱动显示离线 (`Driver Offline`)**
   - 检查 `kextstat | grep mechrevo` 确认 kext 已注入。
   - 检查 `ioreg -l | grep -iE "INOU0000|PNP0C14"` 确认主板 DSDT 存在同方 ACPI 设备。
   - 检查是否仍启用了旧版 `TongfangEnhancer.kext` / `VoodooWMI.kext`。
2. **GPU 风扇转速读数为 0 或异常偏大**
   - 前往 **设置 → 通用 → GPU 风扇转速低字节寄存器**，在 `自动识别` / `0x046B` / `0x046D` 间切换测试（也可通过 `mrctl sensors --gpu-low 0x046D` 测试）。
3. **重启后电池充电阈值失效**
   - 在 **设置 → 电池** 中开启 **「写入 EC 固件持久生效（2.5 秒脉冲）」** 后重新点选 60% / 80%。
4. **风扇曲线不生效**
   - 执行 `mrctl diag` 查看 `Universal Fan Ctrl (0x078E bit 6)` 与 `Uniwill Project ID`；若该位为 `No`，极少数老 BIOS 仅支持 `Auto` 与 `Max Boost (Fn+1)`。
5. **机身模式键旁的物理灯珠颜色不随模式变化**
   - 经 EC 全段 diff、ITE HID、WMI 与重启/睡眠对照实验确认：该灯珠由 EC 固件在初始化阶段设色，macOS 运行时无可控寄存器或 HID 通道。面板已内置「软件灯珠指示器」（办公绿 / 均衡蓝 / 狂飙紫 / 自定义白）提供对应反馈；四档性能切换与 HUD 不受影响。

---

## 开源致谢与许可

本项目采用 **GPL-3.0-or-later** 开源协议发布。致谢以下社区项目提供的架构灵感与协议验证：
- [pandariayu/thinkbook-toolbox](https://github.com/pandariayu/thinkbook-toolbox) — macOS 原生菜单栏工具箱架构、Liquid Glass 面板与小组件设计范式
- [faintonce/open-revo](https://github.com/faintonce/open-revo) — 机械革命现代模具 EC 寄存器表、安全防爆盾、RamFan1p5 16 段曲线与 ITE 4 区键盘协议
- [LiangyuLu-lly/L-Mechrevo](https://github.com/LiangyuLu-lly/L-Mechrevo) — 同方 `INOU` ACPI 通道、转速防毛刺算法与 `0x07C3` 电池门控持久化验证
- [tuxedo-drivers](https://gitlab.com/tuxedocomputers/development/packages/tuxedo-drivers) & Linux `uniwill-laptop` — 同方通用风扇控制与 WMI 协议参考
