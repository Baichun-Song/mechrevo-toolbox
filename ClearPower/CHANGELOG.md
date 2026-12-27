# ClearPower 更新说明（机械革命 x86_64 适配版）

## 2026-12-27 — 适配与集成（基于 v0.7.1）

### 平台适配
- 从 `ClearPower-0.7.1-arm64.dmg` 对应源码编译 **Intel x86_64**（`swift build --arch x86_64 --disable-sandbox`），ad-hoc 签名打包 `ClearPower-0.7.1-x86_64.dmg`，安装至 `/Applications/ClearPower.app`。
- 目标环境：机械革命耀世 16 Ultra 2026，Intel x86_64，macOS 26.7.4，99 Wh 电池，原装 330 W SiC 圆口适配器。

### 硬件接入与读数修正
- 新增 `MechrevoEC.swift`，经 `local_mechrevo_EC` UserClient 读取 EC 温度与硬件状态。
- 修正 `BatterySource.swift`：
  - `CurrentCapacity` 按 mAh 处理，新增 `bat_full_mah`；修复充电百分比、健康度与剩余时间误读。
  - 插电/放电电池功率由 `Voltage × InstantAmperage` 正推，符号区分充放电。
- 修正适配器识别：`AdapterDetails.Watts == 60` 为 USB-C PD 默认协商值，映射 `adapter_max_w = 330` 并保留 `adapter_smc_w = 60`；移除 60 W 上界截断，`estimate_capped = false`。

### 功耗估算与共享基线
- 新增 `PlatformBaseline.swift`、`IntelPowerEstimate.swift`：
  - 拔电时用电池实测 `电压 × 电流` 学习平台基线；插电时按 `RAPL + 屏幕校准 + 平台基线` 正推整机与适配器输入。
  - 严格正推核验，禁止逆推、反推或互推数据；Sankey 逐层守恒。
- 屏幕校准：`display_cal.json`，100% 亮度 6.85 W；与机械革命工具箱共用 `platform_baseline.json`、`display_cal.json`。
- `HelperClient.swift`：`startTopUp` 映射为解除充电上限；强制放电与电源模式交由工具箱统一控制。

### 界面（AlDente 风格）
- 新增 `Views/AlDenteCards.swift`：`ChargeBarView`（绿色电量条）、`StatusNoteCard`、`FlowBarsCard`、`BatteryInfoCard`。
- 重写 `Views/PopoverView.swift`：360 pt 宽弹窗，Sankey 默认展开；`HeightReporter` + `.fixedSize` 解决底部裁切。
- `Views/SankeyView.swift`：绿色渐变流带与守恒标注；`ClearPowerApp.swift` 菜单分级电量图标与充电闪电。
- `I18n.swift` 补齐中英文案；`WindowDisplayTests.swift` 断言宽度 400 → 360。

### 实测核验（99.63 W 插电快照）
| 项目 | 数值 |
|---|---|
| 适配器输入 ≈ | 99.6331 W |
| → 电池充电 | 15.3875 W |
| → 整机 | 84.2456 W |
| 整机 → CPU（RAPL PP0） | 7.5704 W |
| 整机 → 屏幕（校准） | 6.8500 W |
| 整机 → 其他（基线 68.0499 W） | 69.8252 W |

守恒：`99.6331 = 15.3875 + 84.2456`；`84.2456 = 7.5704 + 6.85 + 69.8252`（误差 0）。
拔电实测：`15.914 V × 6.121 A = 97.4096 W` 放电正推，无适配器节点。

### 验证
- `swift test --arch x86_64 --disable-sandbox`：34/34 通过。
- 与工具箱 `ToolboxSankeyModel` 对照：适配器/充电/整机/屏幕/其他完全一致；CPU 取 PP0 与工具箱 RAPL PKG 相差约 1.8 W，仅影响 CPU 与「其他」拆分。

### 文件变更摘要
- `Sources/MacBackend/`：`BatterySource.swift`、`Sampler.swift`、`PlatformBaseline.swift`、`IntelPowerEstimate.swift`、`MechrevoEC.swift`、`Engine.swift`、`PowerSensors.swift`
- `Sources/ClearPowerCore/`：`PlatformBaseline.swift`、`PowerModel.swift`、`I18n.swift`
- `Sources/ClearPowerApp/`：`PopoverView.swift`、`Views/AlDenteCards.swift`、`Views/SankeyView.swift`、`ClearPowerApp.swift`、`HelperClient.swift`
- `Tests/ClearPowerAppTests/WindowDisplayTests.swift`
