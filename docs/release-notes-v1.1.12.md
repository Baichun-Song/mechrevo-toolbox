## 机械革命黑苹果工具箱 / Mechrevo Toolbox 1.1.12

专为 **机械革命（同方 / Uniwill 模具）黑苹果（Hackintosh，macOS 13–26 Tahoe）** 打造的原生硬件控制套件，深度适配 **极光 Pro i7 4060 极速版 (`GM5AR0O`, i7-12650H + RTX 4060)** 及采用 `INOU0000` / `PNP0C14` (`ABBC0F6F` / `ABBC0F72`) 的同方现代模具。

### 1.1.12 更新说明
本次聚焦外置水冷控制与菜单栏界面体验，不改变 EC / HID / BLE 硬件协议：

- **散热策略新增「自定义」并与转速控件双向联动**：手动拖泵/扇滑块、调整泵电压或关闭任一「自动」开关时，散热策略自动切为「自定义」；两路都回到「自动」时自动切回「智慧控制」。在下拉中主动选择「自定义」会以当前生效占空比把自动档冻结为手动，不会突变转速。应用启动时会校准旧版本遗留的策略与泵/扇档位不一致问题。
- **水冷界面重排与设备状态独立展示**：新增独立设备信息行，完整显示设备名称（如 `CoolingSystem LCT22002`），后跟「已连接」「水流正常 / 水流故障」状态胶囊；固件版本移至下一行，不再挤占设备名。顶部摘要精简为连接状态与「断开」按钮。
- **快捷操作位置与布局优化**：快捷操作上移至转速调节之后、折叠式水冷灯效之前，改为 2 列 × 2 行（注水/停止注水、关闭水泵、待机、关机信号）+ 全宽「重设」，消除空缺格与沉底设备名。
- **机械革命品牌背景元素**：菜单栏面板叠加 45° 机械斜纹、右上角品牌红斜切角与右下低透明度 `MECHREVO` 水印；适配深色/浅色与「减弱透明度」辅助功能，Canvas 随背景 Equatable 缓存，不随传感器刷新重绘。

> 注：DMG 由 `hdiutil` 以 HFS+ 格式打包，卷内时间戳等元数据每次构建都不同，因此同一份源码重新打包得到的校验值不会与下方附件一致；请以本 Release 附件的实测校验值为准。

### 已知问题（将在后续版本修复）
- **固件重复 WMI 193 导致性能模式滚档**：固件在较长间隔（约 15 s / 208 s）重复发送模式事件时，3 s 冷却无法拦截，可能把自定义档滚到下一档（不影响功耗墙 PL1/PL2/PL4 的手动设置）。
- **ITE 8291 `kbd on` / `kbd level` 从熄灭状态点不亮**：`setBrightness` 未清除 off 标志，需通过 `kbd color` / `kbd effect` 点亮。
- **电池充电上限偶发 gate 未激活**：`0x07C3` 已为 4/5 时 pulse 跳过 2.5 s 等待，固件锁存存在竞态（20 轮循环测试中 5 轮复现）。
- **App 与 `mrctl` 同时运行会争抢水冷 BLE**：使用 `mrctl cooler` 前请先退出菜单栏 App。

### 附件说明 / Downloads
- `MechrevoToolbox-1.1.12.dmg` — 完整安装包（含 `MechrevoToolbox.app`、`MechrevoWidget.appex`、`OpenCore kext/MechrevoEC.kext`、`Command line/mrctl` 与中文安装说明）
- `MechrevoToolbox-1.1.12.dmg.sha256` — DMG SHA-256 校验值
- `MechrevoToolbox-1.1.12.dmg.md5` — DMG MD5 校验值
- `MechrevoEC-1.1.12.kext.zip` — 独立 OpenCore 内核驱动包（零依赖，无需 `VoodooWMI.kext` / `TongfangEnhancer.kext`）
- `mrctl` — 独立命令行工具

### 核心亮点 / Highlights
- **零依赖双通道内核驱动 (`MechrevoEC.kext`)**：原生支持 `INOU0000` (`ECRR`/`ECRW`) + Uniwill WMI (`PNP0C14` `_WDG`/`_WED`)，内置 Ring-0 硬件防爆盾白名单与 `0x07C3` 断连自动恢复。
- **四档性能模式 & CPU 功耗墙**：办公 / 均衡 / 狂飙 / 自定义模式，支持 PL1/PL2/PL4（自动强制 `PL1 <= PL2` 且 `PL4 >= PL2 + 20W` 防 BD PROCHOT 锁频）与 Intel TCC 温度墙（75–100°C）。
- **全模式风扇控制**：自动 / 一键强冷（Fn+1）/ 手动定速（含 96°C+ 硬件 100% 熔断保护）/ 16 段 `RamFan1p5` 自定义曲线，默认开启黑苹果热管联动（GPU 风扇随 CPU 温度调节）。
- **原生 macOS 26 Tahoe 体验**：Liquid Glass 菜单栏控制中心（含机械革命品牌元素）、硬件热键浮窗 HUD、macOS 14+ 桌面小组件、睡眠唤醒自动恢复、电池充电阈值保护、ITE 4 区 USB HID / EC 键盘背光及外置水冷 BLE 控制。

### 快速安装 / Quick Install
1. 如 EFI 中已有 `TongfangEnhancer.kext` 或 `VoodooWMI.kext`，请先在 `config.plist` 中禁用。
2. 将 `MechrevoEC.kext` 放入 `EFI/OC/Kexts/` 并在 `config.plist -> Kernel -> Add` 启用（`Arch: x86_64`），建议先用 U 盘 EFI 测试后重启。
3. 打开 `.dmg` 将 `MechrevoToolbox.app` 拖入 `/Applications`，首次运行如提示未公证可执行：
   ```bash
   xattr -dr com.apple.quarantine /Applications/MechrevoToolbox.app
   ```
