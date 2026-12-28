# Mechrevo Toolbox for macOS (Hackintosh)

**English** | [简体中文](README.md)

> **This branch (`main`) is the Intel x86_64 edition**, only for Intel-based Mechrevo Hackintosh laptops (including x86_64 builds of `MechrevoEC.kext`, `mrctl`, and ClearPower); not applicable to Apple Silicon machines.

Native macOS hardware control suite for **Mechrevo / Tongfang (Uniwill)** Hackintosh laptops — designed in the style of [thinkbook-toolbox](https://github.com/pandariayu/thinkbook-toolbox) and backed by verified Tongfang EC/WMI/HID protocols from [OpenRevo](https://github.com/faintonce/open-revo), [L-Mechrevo](https://github.com/LiangyuLu-lly/L-Mechrevo), `tuxedo-drivers`, and the Linux `uniwill-laptop` driver.

Built and tuned for **Mechrevo Jiguang Pro i7 4060 (`MECHREVO JIGUANGPRO SERIES GM5AR0O`, Intel Core i7-12650H, macOS 13–26 Tahoe)** and compatible Tongfang laptops exposing `INOU0000` and/or Uniwill WMI (`PNP0C14` / `ABBC0F6F` / `ABBC0F72`).

## Features

- **Zero-dependency kernel driver (`MechrevoEC.kext`)**: Dual-transport ACPI driver supporting both `\_SB.INOU` (`INOU0000` `ECRR`/`ECRW`) and Uniwill WMI (`PNP0C14` `_WDG` dynamic GUID parser + `_WED` hotkey events). Enforces a ring-0 Hardware Blast Shield whitelist, admin-only UserClient access, and automatic `0x07C3` gate restore on disconnect.
- **Performance Modes**: Office, Balanced, Turbo, and Custom (with PL1 / PL2 / PL4 power limit sliders, enforced `PL1 ≤ PL2` and `PL4 ≥ PL2 + 20W`, and Intel TCC thermal ceiling 75–100°C), synchronized with the chassis mode key, hotkey HUD, and a software mode-lamp indicator.
- **Fan Control**: Auto, Max Boost (`Fn+1`), Manual Fixed Speed (0–100% with automatic 96°C+ 100% hardware emergency fail-safe), and interactive 16-step `RamFan1p5` Fan Curve editor with Hackintosh **Link GPU fan to CPU temperature** mode (compensates for disabled NVIDIA dGPU reporting 0°C on macOS).
- **Native UI & Desktop Widget**: macOS 26 Tahoe Liquid Glass menu bar panel (compatible with macOS 13–26), top-right hardware hotkey HUD, sleep/wake restoration, English & Simplified Chinese UI, and macOS 14+ Small/Medium `MechrevoWidget.appex`.
- **Battery, Lighting & Switches**: Hardware charge limit (60%/80%/100% or custom 40–100%, optional 2.5s `0x07C3` firmware pulse), native `IOHIDManager` ITE 8291 keyboard (`048D:600B`), 8233 coastline light bar (`048D:7001`) and 4-zone RGB (`048D:CE00`) with effects, sleep timers and calibration, plus EC RGB/white backlight, Fn Lock, Win Key Lock, Always-on USB, AC Auto-Boot, and Camera hardware cutoff.
- **External Water Cooler**: BLE Nordic UART protocol for `CoolingSystem LCT22002` — stepless pump/fan speed, cooling strategies, water fill / standby / reset, flow-fault detection, reservoir RGB lighting and host-side auto thermal control.
- **Hardware Overview & Full CLI (`mrctl`)**: Four-tab overview of CPU/GPU temperature & frequency, dual fan RPM/duty, battery health, disk capacity and EC capabilities; scriptable hardware control, live sensor streaming, WMI hotkey monitor and EC diagnostics.
- **Power Flow Sankey & Forward-Computed Power**: Main panel and standalone power window share `ToolboxSankeyModel`, deriving adapter input, battery charging and whole-machine split from measured `Voltage × |Amperage|` on DC and `RAPL PKG + display calibration + platform baseline` on AC with zero conservation error. Preset PL1/PL2/PL4 follow the active performance mode; the stock 330 W SiC round-barrel adapter is no longer clamped to the SMC default 60 W; the water-cooler cooling strategy is independent of performance mode.
- **Lightweight Companion App (`ClearPower/`)**: AlDente-style menu bar popover with charge limit, green Sankey flow bands, sharing `platform_baseline.json` and `display_cal.json` with the toolbox.

## Project Overview

The project consists of a zero-dependency kernel driver (`MechrevoEC.kext`), a shared hardware layer (`MechrevoKit`), a SwiftUI menu bar app, a WidgetKit desktop widget, and the `mrctl` CLI. Alongside ACPI EC/WMI it uses `IOHIDManager` for ITE lighting and `CoreBluetooth` for the water cooler.

```text
Menu bar app / Widget / mrctl
        │  ToolboxModel
MechrevoKit (EC · Sensors · FanCurve · IteHidLighting · CoolerController)
        │  IOKit UserClient        │ IOHIDManager      │ CoreBluetooth
MechrevoEC.kext (Ring-0 shield)    ITE keyboard/bar    LCT22002 cooler
        │  ACPI ECRR/ECRW · _WDG/_WED
Tongfang EC / WMI hardware
```

| Directory | Purpose |
|---|---|
| `kext/` | Kernel driver and Ring-0 Hardware Blast Shield whitelist |
| `app/Sources/MechrevoKit/` | EC registers, device commands, sensors, fan curves, ITE HID, cooler BLE, telemetry, localization |
| `app/Sources/MechrevoToolbox/` | Menu bar UI, state machine, hotkey HUD, hardware overview, fan curve window, settings |
| `app/Sources/mrctl/` · `app/Widget/` | CLI tool and desktop widget |
| `tests/` · `docs/` | Kernel safety / protocol tests and hardware protocol docs |
| `ClearPower/` | Lightweight companion app sources (Intel x86_64 adaptation, AlDente-style popover + Sankey, shared power baseline); see [ClearPower changelog](ClearPower/CHANGELOG.md) |
| `build.sh` · `make-dmg.sh` · `.github/workflows/build.yml` | Build, DMG packaging and GitHub Actions CI |

### Current `main` (unreleased sync)

- **Fix WMI 193 mode cycling**: removed `nextCycle` on project code `0x1A`; spontaneous 193/168 repeats now only sync to actual EC state.
- **PL1/PL2/PL4 follow performance mode**: `MechrevoDevice.readState()` reads all three preset PL registers; the power card shows the active mode's limits (Office 45/45/145 W, Balanced 75/85/145 W, Turbo 210/210/210 W, Custom `0x0783..0x0785`); `mrctl status` prints `Active Limits` / `Preset Limits` / `Custom Limits`.
- **330 W adapter fix**: SMC `AdapterDetails.Watts = 60` is the USB-C PD default negotiation; mapped to the stock 330 W SiC round-barrel rating and no longer clamps AC estimates.
- **Power Flow Sankey & shared baseline**: added `PlatformBaseline.swift`, `PowerEstimates.swift`, `PowerFlowEstimator.swift`, `PowerFlowModel.swift`, `PowerFlowView.swift`, `PowerFlowMeters.swift`, `ToolboxCards+Power.swift`; baseline learned from battery discharge, AC forward-computed from `RAPL + display + baseline`.
- **Six independent water-cooler cooling strategies**: Quieter / Quiet / Balanced / Max / Smart Control / Custom, decoupled from performance mode. Only **Custom** exposes the pump voltage selector and stepless pump/fan sliders (0–100%, 1% steps); other strategies hide those controls. **Max** sends the OEM native Max frame `FE 1C 01 02 00 00 00 EF`. **Auto-Prime on Connect** is enabled by default: every successful BLE handshake sends `FE 19 01 04 50` and stops automatically after 68 s; disable it via the Actions checkbox.
- **Added ClearPower companion**: sources under `ClearPower/`, sharing `~/Library/Application Support/ClearPower/platform_baseline.json` and `display_cal.json`.
- **Water-tank light: all use cases verified & channel exclusivity fixed**: all 10 presets (Off, Cyan Solid/Breathing, Colorful, Colorful Breathing, Custom Solid/Breathing, Rotating Spot, Fan Spin, Fan Rainbow) were hardware-captured; each preset now explicitly writes both head (`0x1E`) and fan (`0x33`) LEDs to prevent stale channels on mode switch; cyan presets match the `#00D2FF` swatch; clicking any checkbox takes over from exclusive fan modes, and picking a color auto-promotes to Custom Solid/Breathing. See the [Water Tank Light Guide](docs/WATER_TANK_LIGHT.en.md) ([简体中文](docs/WATER_TANK_LIGHT.md)).

### 1.1.13 Release Notes

1.1.13 focuses on performance-panel data visualisation, adding real-time CPU power and utilization gauges without changing EC / HID / BLE hardware protocols:

- **Power gauge tile**: below Temperature / Fans, a new power card shows the live CPU power bar (green, turns red above PL1, 0.1 W resolution) plus fixed PL1 / PL2 / PL4 limit bars, with the AC adapter rating in the corner; the bar scale adapts to PL4 (minimum 140 W).
- **Utilization gauge tile**: live CPU / GPU / Memory / Battery bars aligned with the four power rows, with the memory percentage in the corner.
- **Real-time whole-machine power without root**: new `MechrevoKit/IOReportPowerReader.swift` dynamically loads `/usr/lib/libIOReport.dylib` and subscribes to the `pmtelemetry_cpu / msr` Intel RAPL energy counters (`MSR_IA32_PKG_ENERGY_STATUS`, `MSR_IA32_PP0_ENERGY_STATUS`), computing instantaneous package/core watts as `Δenergy / Δt / 65536`. As this platform exposes no PSYS channel, `LivePower.compose` layers the whole-machine figure: measured battery discharge (`Voltage × |Amperage|`) while on battery, otherwise RAPL PKG + a 5 W platform baseline shown with a `≈` estimate marker and an explanatory tooltip. No kext or helper required; measured ~8 W idle → ~19 W under 8-core load (PKG). EC `0x044C / 0x0449` were cross-calibrated and found non-linear versus RAPL, so they are not used.
- **On-demand polling when the panel is open**: `ToolboxModel.panelVisible` joins the detailed-polling condition, so telemetry refreshes every 2 s while the menu bar panel is visible and falls back to on-demand when closed, preserving the 1.1.11 optimisation.
- **Layout & localisation**: performance tab scroll height 392 → 494; new `Power` / `Utilization` / `Live` strings in both Chinese and English.

Known issues: WMI 193 cycling is fixed on current `main`; remaining (ITE 8291 `kbd on/level` failing to wake from off, an occasional battery-charge gate race, BLE contention between the App and `mrctl cooler`, and no live GPU power channel while the dGPU is not enabled) will be fixed later. See [1.1.13 Release Notes](docs/release-notes-v1.1.13.md).

### 1.1.12 Release Notes

1.1.12 focuses on external water-cooler controls and menu bar UI, without changing EC / HID / BLE hardware protocols:

- **Custom cooling strategy with two-way speed sync**: dragging the pump/fan slider, changing pump voltage or turning off either Auto pill switches the strategy dropdown to **Custom**; turning both back to Auto switches it to **Smart Control**. Choosing **Custom** from the dropdown freezes the current auto gears into manual sliders without a sudden duty change, and legacy preferences with a mismatched strategy are reconciled on launch.
- **Dedicated device identity + status row**: the full device name (e.g. `CoolingSystem LCT22002`) is shown with **Connected** / **Flow OK** or **Flow Fault** status pills right after it; firmware version moves to its own line and the header summary is simplified.
- **Quick actions reorganized**: moved above the collapsed cooler lighting section and arranged as a 2×2 grid plus a full-width **Reset**, eliminating the empty grid cell and the stray device name at the bottom.
- **Mechrevo brand backdrop**: 45° machined grooves, a brand-red bevel cut at the top-right, and a subtle `MECHREVO` wordmark at the bottom-right; adapts to dark/light schemes and Reduce Transparency, with the Canvas cached by Equatable.

Known issues (to be fixed in a later release): firmware WMI 193 repeats causing performance-mode cycling, ITE 8291 `kbd on/level` failing to wake from off, an occasional battery-charge gate race, and BLE contention between the App and `mrctl cooler`. See [1.1.12 Release Notes](docs/release-notes-v1.1.12.md).

### 1.1.11 Release Notes

1.1.11 focuses on performance and code hygiene without changing hardware protocols or UI behaviour:

- **Lighting HID writes off the main thread**: ITE 8291 keyboard writes (static/per-key/breathing/software effects/calibration/palette/flash save) and 8233 light-bar writes (effect/color/sleep-off/wake replay) now run on a serial `LightingWriter` queue, and software-effect frames are coalesced to the newest frame; main-thread stalls of ~195 ms (per-key) and ~160 ms (light bar) drop to ~0. The quick backlight toggle for the ITE 4-zone keyboard and EC backlight (`applyKeyboardLighting`) still uses its original synchronous path and is not part of this change.
- **On-demand polling**: battery and telemetry are only read while the Hardware Overview or Settings window is visible; `gpuStats()` performs one IORegistry lookup per `read()`; Hardware Overview caches disk volumes (refreshed on appear / returning to the Live tab, 10 s throttle) and CPU frequency (resolved once), and fixes the CPU-frequency cell (tries `hw.cpufrequency` → `hw.cpufrequency_max` → `kern.cp_frequency`).
- **Deduplication**: shared `IteHidTransport` (IOHIDManager cache, matching, locking and report pacing for the three ITE controllers), `MechrevoDevice.require8291/send8291/requireLightBar`, and `ToolboxModel.perform` (collapses 9 `do/catch + lastError + refresh` blocks).
- **Branches**: `main` (`57fae81`) additionally splits `ToolboxModel.swift` / `App.swift` into extension files; `ab-only` (`ad73665`) carries the same performance + dedup changes in the original single-file layout. The two branches are functionally equivalent; later documentation commits do not change that.
- Regression test: `test_lighting_off_main_thread` in `tests/test_protocol_math.py` asserts that lighting HID writes stay off the main thread.

Full architecture, known limitations and version history: **[docs/PROJECT_OVERVIEW.md](docs/PROJECT_OVERVIEW.md)** (Chinese), register-level reference: **[docs/hardware-protocol.md](docs/hardware-protocol.md)**.

> Known limitation: the physical LED next to the chassis mode key is initialized by EC firmware with no runtime control path on macOS, so its color does not track performance modes. A software mode-lamp indicator in the menu bar panel provides the corresponding color feedback.

## Build on macOS

Requires macOS with Xcode Command Line Tools (`xcode-select --install`):

```bash
bash build.sh
bash make-dmg.sh
```

Or push to GitHub to build automatically via [`.github/workflows/build.yml`](.github/workflows/build.yml) (`runs-on: macos-15`).

### Release Checksums (v1.1.13)

These checksums correspond to `MechrevoToolbox-1.1.13.dmg` attached to [GitHub Release v1.1.13](https://github.com/Baichun-Song/mechrevo-toolbox/releases/tag/v1.1.13) (packed with `build.sh` / `make-dmg.sh`; the `.sha256` / `.md5` checksum files are attached alongside):

| File | Algorithm | Checksum |
|---|---|---|
| `MechrevoToolbox-1.1.13.dmg` | MD5 | `e14c92099d35a9dcd3d9f4c922fe7c3e` |
| `MechrevoToolbox-1.1.13.dmg` | SHA-256 | `5f2d45c6b10246260e72f57dc983b7b6e0f7fd20ea1f8e7b5e9247fbfa30c34b` |

#### Download and verify the Release asset (full steps)

For v1.1.13, run in a macOS terminal:

```bash
mkdir -p ~/Downloads/MechrevoToolbox-1.1.13 && cd ~/Downloads/MechrevoToolbox-1.1.13
BASE="https://github.com/Baichun-Song/mechrevo-toolbox/releases/download/v1.1.13"

# 1. Download the DMG and checksum files (-L follows redirects; add -C - to resume on flaky networks)
curl -L -O "$BASE/MechrevoToolbox-1.1.13.dmg"
curl -L -O "$BASE/MechrevoToolbox-1.1.13.dmg.sha256"
curl -L -O "$BASE/MechrevoToolbox-1.1.13.dmg.md5"

# 2. Confirm the file size matches the Release metadata (should be 4828301 bytes)
stat -f%z MechrevoToolbox-1.1.13.dmg

# 3. Compute MD5 and SHA-256
md5 -q MechrevoToolbox-1.1.13.dmg
shasum -a 256 MechrevoToolbox-1.1.13.dmg

# 4. Verify against the .sha256 file shipped with the Release (should print OK)
shasum -a 256 -c MechrevoToolbox-1.1.13.dmg.sha256

# 5. Compare with the .md5 file (should print MATCH)
[ "$(md5 -q MechrevoToolbox-1.1.13.dmg)" = "$(cat MechrevoToolbox-1.1.13.dmg.md5)" ] && echo MATCH || echo MISMATCH

# 6. Validate DMG image integrity (the last line should read checksum is VALID)
hdiutil verify MechrevoToolbox-1.1.13.dmg
```

Expected output (local verification on 2026-12-24, consistent with the checksum files attached to the Release):

```text
4828301
e14c92099d35a9dcd3d9f4c922fe7c3e
5f2d45c6b10246260e72f57dc983b7b6e0f7fd20ea1f8e7b5e9247fbfa30c34b  MechrevoToolbox-1.1.13.dmg
MechrevoToolbox-1.1.13.dmg: OK
MATCH
hdiutil: verify: checksum of "MechrevoToolbox-1.1.13.dmg" is VALID   # last line of hdiutil verify (preceded by CRC32 lines)
```

> Note: the DMG is packed with `hdiutil` as HFS+, so volume timestamps and other metadata differ on every build — a local rebuild will not match the values above. Treat the checksums of the Release assets as authoritative.

## Install via OpenCore

1. Disable `TongfangEnhancer.kext` / `VoodooWMI.kext` if present to avoid ACPI matching conflicts.
2. Copy `dist/MechrevoEC.kext` to `EFI/OC/Kexts/` and add it to `config.plist` → `Kernel → Add` (`Arch: x86_64`).
3. Reboot, drag `dist/MechrevoToolbox.app` into `/Applications`, and clear quarantine if needed:
   ```bash
   xattr -dr com.apple.quarantine /Applications/MechrevoToolbox.app
   ```

## License

GPL-3.0-or-later. See [`LICENSE`](LICENSE) and [`docs/hardware-protocol.md`](docs/hardware-protocol.md).
