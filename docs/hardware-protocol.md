# Tongfang / Uniwill EC, WMI & HID Hardware Protocol Reference

This document summarizes the verified hardware protocol implemented by `MechrevoEC.kext` and `MechrevoKit` for Mechrevo / Tongfang (Uniwill) laptops such as `MECHREVO JIGUANGPRO SERIES GM5AR0O` (Intel Core i7-12650H + RTX 4060).

## 1. ACPI Transports in `MechrevoEC.kext`

| Priority | ACPI Device | Methods | Address Range | Notes |
| --- | --- | --- | --- | --- |
| 1 (Primary) | `INOU0000` (`\_SB.INOU`) | `ECRR(addr)`, `ECRW(addr, val)` | `0x0000..0x0FFF` | `ECRW` returns void; `IOSleep(6)` pacing prevents EC IBF overrun |
| 2 (Companion / Fallback) | `PNP0C14` (`\_SB.AMW0`) | `_WDG` → `WM<objId>(0, 4, buf8)` | `0x0000..0x0FFF`, `0x1800..0x18FF` | GUID `ABBC0F6F-8EA1-11D1-00A0-C90629100000`; `buf[0..1]=addr`, `buf[2..3]=val`, `buf[5]=func (0=write, 1=read)` |
| Hotkey Events | `PNP0C14` (`\_SB.AMW0`) | `WE<notifyId>(1)`, `_WED(notifyId)` | Event codes (`UInt32`) | GUID `ABBC0F72-8EA1-11D1-00A0-C90629100000`; delivered via `kMRMessageWMIEvent = 0xE3FF8061` |

## 2. Kernel Ring-0 Hardware Blast Shield (`kext/MechrevoSafety.h`)

All UserClient reads and writes pass through `mrReadAllowed` / `mrWriteAllowed` before touching ACPI:

1. **Strict Register Whitelist**: Arbitrary EC RAM writes (e.g., battery calibration flash, BIOS lock bits, power rail GPIOs) are rejected with `kIOReturnBadArgument`.
2. **RamFan1p5 Watchdog Guard (`0x0F5F`)**: Must stay in `[0xA0, 0xC8]`. Writing `0x00` to `0x0F5F` triggers an unrecoverable 5000 RPM EC watchdog panic on Tongfang firmware.
3. **Fan Duty Bounds (`0x0F20..0x0F2F`, `0x0F50..0x0F5E`, `0x1804`, `0x1809`)**: Clamped to `0..200` (`0x00..0xC8`, where `200 = 100%`).
4. **Intel TCC Thermal Ceiling (`0x0786`)**: Rejects `0x00` (which can trigger immediate thermal shutdown on Intel EC firmware).
5. **Custom Mode Selector (`0x0706`)**: Only `64` (`0x40`, factory) or `65` (`0x41`, custom) permitted.
6. **Fan Ramp Rate (`0x0787`)**: Rejects `0x00` (stalls EC ramp timer); valid values have bit 7 set (`0x81..0x8F`).
7. **ROMID Override (`0x0770`)**: Only `0xFF` (reset override) permitted.
8. **Battery Gate Failsafe (`0x07C3`)**: Kernel tracks the original value before any software pulse and restores it automatically if the client crashes or disconnects before restoring.
9. **Admin Privilege Check**: `clientHasPrivilege(task, kIOClientPrivilegeAdministrator)` plus admin group (`gid 80`) verification on `initWithTask`.

## 3. Verified Register Map

### Telemetry (`0x0400..0x04FF`)
- `0x043E` — CPU temperature (°C)
- `0x044F` — GPU temperature (°C; reads `0` when dGPU is disabled in macOS)
- `0x045B` — Silent/Office trigger (`1` = Office, `0` = Balanced/Turbo/Custom)
- `0x0464` / `0x0465` — CPU fan RPM (big-endian 16-bit; `< 150` = stopped baseline, `>= 8000` rejected)
- `0x046C` + (`0x046B` or `0x046D`) — GPU fan RPM (big-endian 16-bit; low byte varies by BIOS variant, auto-detected by `Sensors.swift`)

### Performance Modes & Power Limits (`0x0700..0x07FF`)
- `0x0706` — `64` factory / `65` custom (**must be written to `65` BEFORE `0x07AB`/`0x0767` when entering Custom mode**)
- `0x0741` — `APExist` (bit 0) / `APActive` (bit 7)
- `0x0751` — Mode / FanBoost clamp (`0xA0` Office, `0x00` Balanced, `0x10` Turbo, bit 6 `0x40` FanBoost)
- `0x07AB` — Mode index (`bits[4:1]`: `0x00` Office/Balanced, `0x10` Turbo/Custom; preserve `0xE1` Logo bits)
- `0x0767` — Trigger byte (bit 0 WinLock, bit 3 Silent, bit 4 USB Always-On, bit 5 PWM Latch, bit 7 Rainbow)
- `0x0783..0x0785` — Custom PL1 / PL2 / PL4 (Watts). Software enforces `PL1 <= PL2` and `PL4 >= PL2 + 20W`.
- `0x0786` — Custom Intel TCC (`0x80 | ((TjMax - targetC) & 0x7F)` when active; never `0x00`)
- `0x0787` — Fan ramp rate (`0x83` smooth 300 ms, `0x81` fast 100 ms)

### Fan Control (`0x078E`, `0x07C5`, `0x07C6`, `0x0F00..0x0F5F`, `0x1804/0x1809`)
- `0x078E` bit 6 (`0x40`) — Universal EC Fan Control / RamFan1p5 capability flag
- `0x07C5` bit 7 (`0x80`) — `0` = GPU fan tracks CPU temp (recommended on Hackintosh), `1` = independent CPU/GPU tables
- `0x07C6` bit 2 (`0x04`) — Latch / activate `0x0F00..0x0F5F` table
- `0x0F00..0x0F2F` — CPU UpT (16B), DownT (16B), Duty (16B, `0..200`)
- `0x0F30..0x0F5F` — GPU UpT (16B), DownT (16B), Duty (13B) + MaxThresh1 (`0x0F5D`), MaxThresh2 (`0x0F5E`), TableCtrl (`0x0F5F >= 0xA0`)
- Manual fixed mode places target fixed duty in Zone 0 (`0..95°C`, mapping `0% → 1` to avoid the EC 3-minute 30% spin-up quirk) and fills Zones 1..15 (`96°C+`) with `0xC8` (100% hardware thermal fail-safe).

### Battery, Quick Switches & Keyboard Lighting
- `0x07B9` / `0x07D0` / `0x07A6` / `0x07C3` — Charge limit upper (`0` = 100%, strip bit 7 on read), lower (`upper - 5`), protection mode (`0x01`/`0x11`/`0x21`, preserving bit 3 touchpad flag), optional 2.5s persistence gate `0x07C3 = 0x04`.
- `0x074E` bit 4 — Fn Lock (volatile across cold reboot)
- `0x0768` bit 0 / `0x0767` bit 0 — Win Lock status / toggle
- `0x0767` bit 4 — Always-on USB (preserves `0x0726` bit 3 AC Recovery)
- `0x0726` bit 3 — AC Auto-Boot
- `0x0727` bit 3 — Camera hardware cutoff (`0` = ON, `1` = OFF)
- ITE 4-Zone USB HID (`048D:CE00`, UsagePage `0xFF12`) — 8-byte Feature Report (`reportID = 0`) with `0x14` zone color packets and `0x08` commit packet (`save = 0`, 20 ms pacing).

### External Water Cooler (CoolingSystem LCT21001 / LCT22002, BLE NUS)
- Service `6E400001-…`, TX (write) `6E400002-…`, RX (notify) `6E400003-…`. Handshake: ASCII `"sw"`; firmware replies with a plain UTF-8 version string.
- Command frame: `FE CMD ON P1 P2 P3 P4 00 EF` (8 bytes).
- Pump `0x1C`: `[FE, 1C, on, voltageCode, duty, 0, 0, EF]`. Voltage codes: `0=11V, 1=12V, 2=7V, 3=8V`. Gears: 45 % = `FE 1C 01 07 2D`, 60 % = `FE 1C 01 07 3C`, Max = `FE 1C 01 02 00` (7 V rail unless noted). `duty` 0–100 is accepted for stepless control (default 7 V rail).
- Fan `0x1B`: `[FE, 1B, on, duty, 0, 0, 0, EF]`, `duty` 0–100 stepless. Windows gears: 40/50/60/90/100 %.
- Host-side Auto: pump `> 76 °C → Max` (hysteresis 78 / 73 °C), fan steps at 43/56/69/81 °C → 40/50/60/90/100 % (2–3 °C hysteresis).
- Flow meter query `0x32` every 3 s; reply `FE 31/32 .. state .. EF`, state `0x02` = OK, otherwise FAULT. Host confirms Flow Fault only after **2 consecutive bad replies** and **≥ 8 s connected**; pump-off meter errors are ignored. Every reply counts as a new sample even when the value does not change (the 0x31 push also counts).
- Lighting: head `0x1E on r g b mode` (0 static, 1 breathe, 2 colorful, 3 breathe-color, 4 rotating spot), fan `0x33 on r g b mode` (4 fan spin, 5 fan rainbow on LCT22002). Each preset writes both channels explicitly to prevent residual light; cyan presets use `#00D2FF`. Full frame table & usage: [水箱灯使用说明](WATER_TANK_LIGHT.md) / [Water Tank Light Guide](WATER_TANK_LIGHT.en.md). Water fill `0x19 01 04 50` / stop `0x19 00 04`; sleep `0x19 00 01`; line-off `0x38`; system `0x1A`; reset `0x1F`.
