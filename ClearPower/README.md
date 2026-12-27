# ClearPower（机械革命 x86_64 适配版）

[English summary](#english-summary) · [更新说明](CHANGELOG.md) · [上游原始说明](README.upstream.md)

基于 ClearPower v0.7.1 源码适配 **Intel x86_64 + macOS 26.7.4**，作为 [Mechrevo Toolbox](../README.md) 的轻量 companion 应用与功能入口。与工具箱共用功耗估算、平台基线与屏幕校准，Sankey 数值同源。

## 适用硬件

- 机型：机械革命耀世 16 Ultra 2026（Intel x86_64，macOS 13–26）
- 电池：99 Wh（`AppleRawMaxCapacity = 6400 mAh`）
- 适配器：原装 **330 W SiC 圆口**（SMC `AdapterDetails.Watts` 报 60 W 为 USB-C PD 默认协商值，已映射为 330 W）
- 内核驱动：`MechrevoEC.kext`（`local_mechrevo_EC` UserClient）

## 与工具箱的集成

| 项目 | 行为 |
|---|---|
| 平台基线 | 共用 `~/Library/Application Support/ClearPower/platform_baseline.json` |
| 屏幕校准 | 共用 `~/Library/Application Support/ClearPower/display_cal.json`（100% 亮度 6.85 W） |
| 功耗正推 | 插电 `RAPL + 屏幕 + 基线`；拔电 `电压 × 电流` 实测；不逆推/反推 |
| 充电上限 | 菜单栏弹窗直接解除/设置上限；强制放电与电源模式交由工具箱 |
| Sankey | 绿色流带，默认展开，守恒误差 0 |

## 构建与安装（Intel x86_64）

```bash
cd ClearPower
swift test --arch x86_64 --disable-sandbox          # 34 项测试
scripts/build-app.sh                               # dist/ClearPower.app（ad-hoc 签名）
scripts/make-dmg.sh                                # dist/ClearPower-0.7.1-x86_64.dmg
sudo cp -R dist/ClearPower.app /Applications/
```

首次运行如被 Gatekeeper 拦截：`xattr -dr com.apple.quarantine /Applications/ClearPower.app`。
充电控制需安装特权 helper（应用设置内「Install…」）；勿与 AlDente / batt 等同时运行。

## English summary

Intel x86_64 / macOS 26.7.4 adaptation of ClearPower v0.7.1, shipped as the lightweight companion app of Mechrevo Toolbox. Adds `MechrevoEC` backend, 330 W SiC adapter mapping (SMC default 60 W), forward-computed power (`RAPL + display calibration + platform baseline`), AlDente-style 360 pt popover with green Sankey flow bands, and shared baseline files with the toolbox. See [CHANGELOG.md](CHANGELOG.md) for the full change log and verified measurements.

Upstream Apple Silicon documentation is kept in [README.upstream.md](README.upstream.md).
