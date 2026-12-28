# External Water Cooler — Tank Light Guide

[简体中文](WATER_TANK_LIGHT.md) | **English**

Applies to the `CoolingSystem LCT22002` external water cooler (firmware verified `v2.0.0.4`). This guide covers every common tank-light use case, the hardware frames captured from `~/Library/Logs/MechrevoToolbox/cooler-tx.log`, checkbox exclusivity, RGB behavior, and `mrctl` examples. All frames are also verified by `python3 tests/test_protocol_math.py`.

## 1. LED channels

Nordic UART Service (`6E400001-B5A3-F393-E0A9-E50E24DCCA9E`), 8-byte frames `FE cmd on p1 p2 p3 mode EF`:

| Channel | Cmd | Details |
|---|---|---|
| Tank / pump head LED | `0x1E` | `on R G B mode`; mode `0` static, `1` breathe, `2` colorful, `3` colorful breathe, `4` rotating spot |
| Fan LED | `0x33` | `on R G B mode`; mode `4` fan spin, `5` fan rainbow (LCT22002); `0` off |

Every preset explicitly writes **both** channels, so switching between tank-only and fan-only modes never leaves a stale LED channel lit. Cyan presets use `LEDColor.cyan = #00D2FF`, matching the cyan swatch exactly.

## 2. UI entry

Open the **Water Cooling** window → **Water Tank Light**:

- Blue badge on the right shows the active mode (`Colorful`, `Colorful Breathing`, `Fan Rainbow`, `Cyan Breathing`, `Custom Solid`, `Off`, …), next to an independent **Light On / Light Off** power button.
- Four checkboxes: **Breathing**, **Colorful**, **Rotate**, **Rainbow** (labeled 彩虹波浪 in Chinese).
- **RGB Color** disclosure: 7 swatches, `R/G/B` 0–255 sliders, live HEX readout.
- The octagon tank icon in **Monitor** previews breathing, rainbow, rotating spot and water-priming waves in real time. Priming does not affect the LED frames.

## 3. Common use cases (all hardware-verified)

Example custom color `#FF8032`.

| # | Use case | Action | Active mode | Head `0x1E` | Fan `0x33` |
|---|---|---|---|---|---|
| 1 | Off | Uncheck all | Off | `FE 1E 00 00 00 00 00 EF` | `FE 33 00 00 00 00 00 EF` |
| 2 | Cyan Solid | `mrctl cooler light cyan-static` | Cyan Solid | `FE 1E 01 00 D2 FF 00 EF` | `FE 33 00 00 00 00 00 EF` |
| 3 | Cyan Breathing | Check Breathing with cyan color, or `mrctl cooler light cyan-breath` | Cyan Breathing | `FE 1E 01 00 D2 FF 01 EF` | `FE 33 00 00 00 00 00 EF` |
| 4 | Colorful | Check Colorful | Colorful | `FE 1E 01 00 00 00 02 EF` | `FE 33 00 00 00 00 00 EF` |
| 5 | Colorful Breathing | Check Breathing + Colorful | Colorful Breathing | `FE 1E 01 00 00 00 03 EF` | `FE 33 00 00 00 00 00 EF` |
| 6 | Custom Solid | Click swatch / drag sliders while off | Custom Solid | `FE 1E 01 FF 80 32 00 EF` | `FE 33 00 00 00 00 00 EF` |
| 7 | Custom Breathing | Check Breathing in Custom Solid, or pick color in breathing | Custom Breathing | `FE 1E 01 FF 80 32 01 EF` | `FE 33 00 00 00 00 00 EF` |
| 8 | Rotating Spot | Check Rotate | Rotating Spot | `FE 1E 01 00 00 00 04 EF` | `FE 33 01 00 00 00 04 EF` |
| 9 | Fan Spin | `mrctl cooler light fan-spin` | Fan Spin | `FE 1E 00 00 00 00 00 EF` | `FE 33 01 00 00 00 04 EF` |
| 10 | Fan Rainbow | Check Rainbow | Fan Rainbow | `FE 1E 00 00 00 00 00 EF` | `FE 33 01 00 00 00 05 EF` |

## 3.1 Non-preset basics: light on / light off / reset

These operations do **not** select a preset; they use independent power/control frames.

| Action | UI entry | Captured frame | Behavior |
|---|---|---|---|
| **Light Off** | `Light Off` next to the Water Tank Light badge, or uncheck all boxes | `FE 1E 00 00 00 00 00 EF` + `FE 33 00 00 00 00 00 EF` | Clears only the `on` bits. The dedicated switch **remembers** the profile and RGB color (badge shows `Off`, monitor preview dims). |
| **Light On** | `Light On` next to the badge, or check a box / pick a swatch | Replays the remembered profile, e.g. `FE 1E 01 FF 2D 2D 01 EF` + `FE 33 00 00 00 00 00 EF` | Restores the exact previous mode and color. If the profile itself was `Off` (unchecking all boxes), defaults to `Cyan Solid`. |
| **Reset (reboot)** | Reset row → `Reset` | `FE 1F 00 00 00 00 00 EF` | Reboots the cooler; see below. |

**Power switch vs. unchecking all**: `Light Off` keeps `coolerLightProfile` / `coolerLightColor` (persisted across app restarts), while unchecking all boxes changes the profile itself to `Off`. Both emit the same off frames.

Dedicated button capture (Custom Breathing `#FF2D2D`): `1798468820.721` **Light Off** → `FE 1E 00 00 00 00 00 EF` + `FE 33 00 00 00 00 00 EF`, badge becomes `Off` while the Breathing checkbox stays checked; `1798468828.220` **Light On** → `FE 1E 01 FF 2D 2D 01 EF` + `FE 33 00 00 00 00 00 EF`, badge returns to `Custom Breathing`. **Pump Off** emits `FE 1C 00 00 00 00 00 EF` with no LED frames, so the light keeps working.

**Reset (`0x1F`) hardware behavior**: ~0.1 s after `FE 1F 00 00 00 00 00 EF`, the 3 s `FE 32` heartbeat stops, BLE disconnects and the cooler **stops advertising** (`mrctl cooler scan` finds nothing); the panel reports "Cooler not found — power it on with the blue LED blinking, then retry." Power-cycle the cooler / make its blue LED blink to enter pairing mode, then reconnect.

> Fix note: before the fix, `coolerReset()` still wrote `FE 19 01 04 50` (prime) and `FE 1B 01 1E` (fan 30 %) into the dead link and never re-sent the LED frames, leaving the badge out of sync with hardware. It now stops writing after `0x1F`, keeps auto-reconnect enabled, and `applyCoolerAll()` restores strategy, both LED channels and auto-prime once the link comes back.

Other non-preset CLI controls:

```bash
mrctl cooler sleep                 # standby FE 19 00 01 00 00 00 EF
mrctl cooler lineoff               # line-off FE 38 00 00 00 00 00 EF
mrctl cooler system on|off         # system output FE 1A 01/00 00 00 00 00 EF
mrctl cooler prime start|stop      # priming FE 19 01 04 50 / FE 19 00 04
mrctl cooler reset                 # hardware reset FE 1F 00 00 00 00 00 EF (drops BLE)
```

The panel's Reset row also exposes **Pump Off** (`FE 1C 00 00 00 00 00 EF`), **Sleep**, **Line-Off** and **Reset**; these are independent of the LED channels and are restored from `coolerLightOn` / `coolerLightProfile` on reconnect.

## 4. Checkbox priority

All 16 checkbox combinations resolve to exactly one firmware mode, and the checkboxes are written back to match:

`Rainbow` → `Fan Rainbow`; `Rotate` → `Rotating Spot`; `Breathing + Colorful` → `Colorful Breathing`; `Colorful` → `Colorful`; `Breathing` → `Cyan Breathing` (when `#00D2FF`) or `Custom Breathing`; none → `Off`.

Clicking a checkbox while an exclusive fan mode is active switches directly to that mode (e.g. checking Colorful while Rainbow is on clears Rainbow instead of doing nothing).

## 5. RGB swatches and auto-promotion

Swatches: White `#FFFFFF`, Cyan `#00D2FF`, Blue `#2878FF`, Green `#1EDC78`, Orange `#FF7814`, Purple `#AA46FF`, Red `#FF2D2D`.

- In any breathing mode → promotes to **Custom Breathing** (keeps breathing, applies the new RGB).
- In any other mode (Off, Solid, Colorful, Rotate, Fan Spin, Fan Rainbow) → promotes to **Custom Solid**.
- Slider writes are coalesced (0.15 s) so dragging never floods the BLE link.

## 6. Persistence and reconnect

Mode, color, the independent `coolerLightOn` power switch and checkbox state are saved in `UserDefaults` and restored on every BLE handshake via `applyCoolerAll()` (verified `FE 1E 01 00 D2 FF 01 EF` + `FE 33 00 00 00 00 00 EF`), followed by automatic priming `FE 19 01 04 50` (68 s) when enabled. Quitting and relaunching the app restores the same frames (`1798468850.777`: `FE 1E 01 FF 2D 2D 01 EF` + `FE 33 00 00 00 00 00 EF`).

## 7. `mrctl` examples

Quit the menu bar app first and update `/usr/local/bin/mrctl` from the freshly built `dist/mrctl` (older binaries still send `#00FFFF` for cyan). `cooler light` is BLE-only and needs no `sudo`:

```bash
mrctl cooler light cyan-static
mrctl cooler light cyan-breath
mrctl cooler light colorful
mrctl cooler light colorful-breath
mrctl cooler light custom-static FF8032
mrctl cooler light custom-breath FF8032
mrctl cooler light rotate
mrctl cooler light fan-spin
mrctl cooler light fan-rainbow
mrctl cooler light off
```

Raw single-channel commands (no mutual-exclusion guarantees):

```bash
mrctl cooler led head 00D2FF --mode breathe
mrctl cooler led fan off
```

## 8. Troubleshooting

- **No light controls**: connect `CoolingSystem LCT22002` over BLE first.
- **UI / hardware mismatch**: inspect the latest `FE 1E` and `FE 33` lines in `~/Library/Logs/MechrevoToolbox/cooler-tx.log`; each preset emits both.
- **Rotate / Rainbow has no effect**: fan LEDs (`0x33 mode=4/5`) exist only on `LCT22002`, not older `LCT21001`.
- **Regression test**: `python3 tests/test_protocol_math.py` (`test_cooler_tank_light_profiles` and `test_cooler_light_power_and_reset`).
