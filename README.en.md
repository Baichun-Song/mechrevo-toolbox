# Mechrevo Toolbox for macOS (Hackintosh)

**English** | [简体中文](README.md)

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
- **Real-time whole-machine power (synced to ab-only)**: the performance card gains a power tile — a `Live` whole-machine bar (IOReport RAPL, no root) plus fixed `PL1 / PL2 / PL4` limit bars. Whole-machine figure: measured battery discharge (`Voltage × |Amperage|`) while on battery, otherwise RAPL PKG + a 5 W platform baseline (`≈` marks the estimate; hover for the formula). This platform has no PSYS channel.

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
| `build.sh` · `make-dmg.sh` · `.github/workflows/build.yml` | Build, DMG packaging and GitHub Actions CI |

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

### Release Checksums (v1.1.11)

These checksums correspond to `MechrevoToolbox-1.1.11.dmg` attached to [GitHub Release v1.1.11](https://github.com/Baichun-Song/mechrevo-toolbox/releases/tag/v1.1.11) (built by CI on `macos-15`; the `.sha256` / `.md5` checksum files are attached alongside):

| File | Algorithm | Checksum |
|---|---|---|
| `MechrevoToolbox-1.1.11.dmg` | MD5 | `3b5566b0f0c691c110b5c6b69d4ef488` |
| `MechrevoToolbox-1.1.11.dmg` | SHA-256 | `1ac514895c7306a180eac491fb2bfaf7228fffa6f49ef8224948c33675e6825a` |

#### Download and verify the Release asset (full steps)

For v1.1.11, run in a macOS terminal:

```bash
mkdir -p ~/Downloads/MechrevoToolbox-1.1.11 && cd ~/Downloads/MechrevoToolbox-1.1.11
BASE="https://github.com/Baichun-Song/mechrevo-toolbox/releases/download/v1.1.11"

# 1. Download the DMG and checksum files (-L follows redirects; add -C - to resume on flaky networks)
curl -L -O "$BASE/MechrevoToolbox-1.1.11.dmg"
curl -L -O "$BASE/MechrevoToolbox-1.1.11.dmg.sha256"
curl -L -O "$BASE/MechrevoToolbox-1.1.11.dmg.md5"

# 2. Confirm the file size matches the Release metadata (should be 4076761 bytes)
stat -f%z MechrevoToolbox-1.1.11.dmg

# 3. Compute MD5 and SHA-256
md5 -q MechrevoToolbox-1.1.11.dmg
shasum -a 256 MechrevoToolbox-1.1.11.dmg

# 4. Verify against the .sha256 file shipped with the Release (should print OK)
shasum -a 256 -c MechrevoToolbox-1.1.11.dmg.sha256

# 5. Compare with the .md5 file (should print MATCH)
[ "$(md5 -q MechrevoToolbox-1.1.11.dmg)" = "$(cat MechrevoToolbox-1.1.11.dmg.md5)" ] && echo MATCH || echo MISMATCH

# 6. Validate DMG image integrity (the last line should read checksum is VALID)
hdiutil verify MechrevoToolbox-1.1.11.dmg
```

Expected output (local run on 2026-12-23 after a full 4,076,761-byte download; consistent with the CI log and the checksum files attached to the Release):

```text
4076761
3b5566b0f0c691c110b5c6b69d4ef488
1ac514895c7306a180eac491fb2bfaf7228fffa6f49ef8224948c33675e6825a  MechrevoToolbox-1.1.11.dmg
MechrevoToolbox-1.1.11.dmg: OK
MATCH
hdiutil: verify: checksum of "MechrevoToolbox-1.1.11.dmg" is VALID   # last line of hdiutil verify (preceded by CRC32 lines)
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
