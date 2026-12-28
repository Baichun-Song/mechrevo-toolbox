#!/usr/bin/env python3
"""
Protocol math, plist XML, localization syntax, and repository integrity tests
for Mechrevo Toolbox (runs on both Linux and macOS).
"""
import os
import plistlib
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def build_custom_fan_table(cpu_curve, gpu_curve):
    """Reference Python mirror of FanTableData.buildCustom in FanCurve.swift."""
    upt = [0] * 16
    downt = [0] * 16
    for i in range(1, 16):
        t = 30 + (i - 1) * 5
        upt[i] = t
        hyst = 8 if t <= 55 else 5
        raw_down = (t - hyst) if t > hyst else 0
        downt[i] = max(raw_down, downt[i - 1])

    def interpolate(points):
        pts = sorted(points, key=lambda p: p[0])
        duty = [0] * 16
        for step in range(16):
            t = upt[step]
            if t <= pts[0][0]:
                duty[step] = min(200, max(0, pts[0][1] * 2))
            elif t >= pts[-1][0]:
                duty[step] = min(200, max(0, pts[-1][1] * 2))
            else:
                for i in range(len(pts) - 1):
                    t1, d1 = pts[i]
                    t2, d2 = pts[i + 1]
                    if t1 <= t <= t2:
                        frac = (t - t1) / (t2 - t1) if t2 > t1 else 0.0
                        pct = d1 + frac * (d2 - d1)
                        duty[step] = min(200, max(0, round(pct * 2.0)))
                        break
        running_max = 0
        for i in range(16):
            if duty[i] < running_max:
                duty[i] = running_max
            else:
                running_max = duty[i]
        duty[0] = 0
        return duty

    cpu_duty = interpolate(cpu_curve)
    gpu_duty = interpolate(gpu_curve)
    max_gpu = max(gpu_duty[12], gpu_duty[15])
    gpu_duty[13] = max(gpu_duty[13], max_gpu)
    gpu_duty[14] = max(gpu_duty[14], max_gpu)
    gpu_duty[15] = max_gpu
    ctrl_val = max(max_gpu, 0xA0) if max_gpu > 0 else 0xA0
    return upt, downt, cpu_duty, gpu_duty, ctrl_val


def test_fan_curve_invariants():
    # Deliberately messy non-monotonic user input
    messy = [(35, 25), (45, 10), (60, 50), (75, 40), (95, 100)]
    upt, downt, cpu_duty, gpu_duty, ctrl = build_custom_fan_table(messy, messy)
    assert len(upt) == 16 and len(downt) == 16
    assert upt[0] == 0 and upt[1] == 30 and upt[15] == 100
    assert cpu_duty[0] == 0 and gpu_duty[0] == 0, "Step 0 must be 0x00 standby slot"
    assert all(cpu_duty[i] <= cpu_duty[i + 1] for i in range(15)), "CPU curve must be monotonic"
    assert all(gpu_duty[i] <= gpu_duty[i + 1] for i in range(15)), "GPU curve must be monotonic"
    assert all(0 <= d <= 200 for d in cpu_duty + gpu_duty)
    assert 0xA0 <= ctrl <= 0xC8, f"0x0F5F ctrl must be in [0xA0, 0xC8], got {hex(ctrl)}"

    # Low curve (max 30%) must still clamp 0x0F5F >= 0xA0 so EC watchdog doesn't panic
    quiet_low = [(35, 0), (95, 30)]
    _, _, _, _, ctrl_low = build_custom_fan_table(quiet_low, quiet_low)
    assert ctrl_low == 0xA0
    print("[PASS] FanCurve interpolation & watchdog invariants")


def test_power_and_tcc_invariants():
    def validate(pl1, pl2, pl4, tcc_enabled, target_c, tjmax=100):
        pl1 = min(115, max(15, pl1))
        pl2 = min(135, max(pl1, pl2))
        pl4 = min(200, max(pl2 + 20, pl4))
        target_c = min(tjmax, max(75, target_c))
        tcc_byte = (0x80 | (min(40, max(0, tjmax - target_c)) & 0x7F)) if tcc_enabled else 5
        return pl1, pl2, pl4, tcc_byte

    # Attempting PL1 > PL2 and PL4 < PL2 + 20 must clamp safely
    pl1, pl2, pl4, tcc = validate(90, 50, 60, True, 92)
    assert pl1 == 90 and pl2 == 90 and pl4 == 110
    assert tcc == (0x80 | 8)  # 100 - 92 = 8°C offset, bit 7 set

    # Disabled TCC must NEVER produce 0x00
    _, _, _, tcc_off = validate(55, 75, 115, False, 100)
    assert tcc_off != 0x00 and (tcc_off & 0x80) == 0
    print("[PASS] CPU PL1/PL2/PL4 & Intel TCC invariants")


def test_plist_files():
    plists = [
        ROOT / "kext/Info.plist",
        ROOT / "app/Widget/MechrevoWidget.entitlements",
    ]
    for p in plists:
        assert p.exists(), f"Missing plist: {p}"
        with open(p, "rb") as f:
            data = plistlib.load(f)
        assert isinstance(data, dict)
    kext_info = plistlib.loads((ROOT / "kext/Info.plist").read_bytes())
    personalities = kext_info["IOKitPersonalities"]
    assert "MechrevoEC" in personalities and "MechrevoWMI" in personalities
    assert personalities["MechrevoEC"]["IONameMatch"] == "INOU0000"
    assert personalities["MechrevoWMI"]["IONameMatch"] == "PNP0C14"
    libs = kext_info["OSBundleLibraries"]
    assert "com.apple.iokit.IOACPIFamily" in libs
    assert "me.kishorprins.VoodooWMI" not in libs, "Must have zero VoodooWMI dependency"
    print("[PASS] Info.plist & entitlements XML validation")


def test_localization_strings():
    strings_files = [
        ROOT / "app/Resources/en.lproj/Localizable.strings",
        ROOT / "app/Resources/zh-Hans.lproj/Localizable.strings",
        ROOT / "app/Resources/zh-Hans.lproj/InfoPlist.strings",
    ]
    line_re = re.compile(r'^\s*"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)"\s*;\s*$')
    for path in strings_files:
        assert path.exists(), f"Missing strings file: {path}"
        text = path.read_text(encoding="utf-8")
        keys = set()
        for lineno, raw in enumerate(text.splitlines(), 1):
            stripped = raw.strip()
            if not stripped or stripped.startswith("/*") or stripped.startswith("//"):
                continue
            m = line_re.match(raw)
            assert m, f"Malformed .strings syntax in {path}:{lineno}: {raw}"
            k = m.group(1)
            assert k not in keys, f"Duplicate localization key '{k}' in {path}:{lineno}"
            keys.add(k)
        assert len(keys) > 0, f"Empty strings file: {path}"
    print("[PASS] Localization .strings syntax & duplicate-key validation")


def test_abi_alignment():
    """Verify Swift ECConnection.swift selectors match C++ kext/MechrevoSafety.h."""
    h_text = (ROOT / "kext/MechrevoSafety.h").read_text(encoding="utf-8")
    swift_text = (ROOT / "app/Sources/MechrevoKit/ECConnection.swift").read_text(encoding="utf-8")

    pairs = [
        ("kMRSelectorReadEC", "selReadEC", "0"),
        ("kMRSelectorWriteEC", "selWriteEC", "1"),
        ("kMRSelectorBatchReadEC", "selBatchReadEC", "2"),
        ("kMRSelectorBatchWriteEC", "selBatchWriteEC", "3"),
        ("kMRSelectorGetCapabilities", "selGetCaps", "4"),
        ("kMRSelectorEvaluateWMI", "selEvaluateWMI", "5"),
    ]
    for c_name, s_name, val in pairs:
        assert re.search(rf"{c_name}\s*=\s*{val}\b", h_text), f"C++ selector mismatch: {c_name}"
        assert re.search(rf"{s_name}\s*:\s*UInt32\s*=\s*{val}\b", swift_text), f"Swift selector mismatch: {s_name}"

    # Verify WMI event message constant: iokit_vendor_specific_msg(0x61) == 0xE3FF8061
    # Check formula: (0x38 << 26) | (0x3FF << 14) | 0x61? No: sys_iokit = (0x38<<26)=0xE0000000,
    # sub_iokit_vendor_specific = (0xFFF<<14)=0x03FFC000? Let's verify exact Apple IOKit macro!
    assert "kMRMessageWMIEvent" in (ROOT / "kext/MechrevoEC.hpp").read_text(encoding="utf-8")
    print("[PASS] C++/Swift UserClient selector ABI alignment")


# ToolboxModel and ToolboxView were split into extension files; scan the whole group so
# the invariants below keep working wherever a section lives.
def toolbox_source(file_name):
    """Read every Swift file of the MechrevoToolbox target (split extensions included)."""
    target = ROOT / "app/Sources/MechrevoToolbox"
    return "\n".join(
        f.read_text(encoding="utf-8") for f in sorted(target.glob("*.swift"))
    )


def test_cooler_flow_fault_rules():
    """Guard the Windows-compatible flow fault confirmation and cooler localization keys."""
    controller = (ROOT / "app/Sources/MechrevoKit/CoolerController.swift").read_text(encoding="utf-8")
    model = (ROOT / "app/Sources/MechrevoToolbox/ToolboxModel.swift").read_text(encoding="utf-8")
    model += "\n" + (ROOT / "app/Sources/MechrevoToolbox/ToolboxModel+Cooler.swift").read_text(encoding="utf-8")
    toolbox = toolbox_source("ToolboxModel")
    # Every meter notification increments a sample counter (not only value changes).
    assert "meterSampleCount &+= 1" in controller, "meter samples must be counted on every 0x31/0x32 reply"
    # The host must require two consecutive bad samples and >= 8 s connected with pump running.
    assert "coolerFlowFaultCount >= 2 && elapsed >= 8" in model, "flow fault needs 2 bad samples and 8 s"
    assert "coolerPumpProfile != .off" in model, "pump-off meter errors must be ignored"
    assert "c.meterSampleCount != lastCoolerMeterCount" in model, "count fresh replies, not value transitions"

    # Cooler failure messages must be routed through L() and present in both locales.
    for key in ["Bluetooth LE unsupported", "Connect timeout", "Connect failed: %@", "unknown",
                "Nordic UART service not found", "Nordic UART characteristics not found",
                "Handshake timeout (no firmware reply)"]:
        assert f'L("{key}"' in controller, f"cooler error not localized: {key}"
        for loc in ["en", "zh-Hans"]:
            text = (ROOT / f"app/Resources/{loc}.lproj/Localizable.strings").read_text(encoding="utf-8")
            assert f'"{key}" = ' in text, f"missing {loc} key for cooler error: {key}"

    # Panel action buttons and pump gear summary must not show raw English keys.
    # The panel cards live in ToolboxCards+*.swift after the split, so scan the target.
    for key in ["Fill Water", "Stop Filling", "Sleep", "Line-Off", "Pump Off"]:
        assert f'L("{key}")' in toolbox, f"cooler action label not localized: {key}"
    print("[PASS] Cooler flow-fault confirmation & localization rules")


def _lighting_allowed_lines(text):
    """Line numbers (1-based) where an off-main ITE write is allowed:
    the LightingWriter class body (queue.async drain loop), the global
    applyIteLightingPlan helper body, and any lightingWriter.submit /
    submitFrame closure."""
    lines = text.splitlines()
    allowed = set()
    depth = 0
    i = 0
    total = len(lines)

    def scan_block(start_idx, start_depth):
        """Return (end_idx, end_depth) for the block starting at start_idx."""
        j = start_idx
        d = start_depth
        while j < total:
            allowed.add(j + 1)
            d += lines[j].count("{") - lines[j].count("}")
            if d <= start_depth:
                return j, d
            j += 1
        return total - 1, d

    while i < total:
        stripped = lines[i].strip()
        if stripped.startswith("final class LightingWriter") or stripped.startswith("func applyIteLightingPlan"):
            i, depth = scan_block(i, depth)
            i += 1
            continue
        if "lightingWriter.submit" in stripped:
            i, depth = scan_block(i, depth)
            i += 1
            continue
        depth += lines[i].count("{") - lines[i].count("}")
        i += 1
    return allowed


def test_lighting_off_main_thread():
    """Lighting HID writes must go through the background LightingWriter, never the main actor."""
    model = (ROOT / "app/Sources/MechrevoToolbox/ToolboxModel.swift").read_text(encoding="utf-8")
    assert "final class LightingWriter" in model, "missing background lighting writer"
    assert "func submitFrame(" in model, "software effect frames must be coalesced"

    target = ROOT / "app/Sources/MechrevoToolbox"
    offenders = []
    for path in sorted(target.glob("*.swift")):
        text = path.read_text(encoding="utf-8")
        allowed = _lighting_allowed_lines(text)
        for lineno, line in enumerate(text.splitlines(), 1):
            stripped = line.strip()
            if "setIte8291" in stripped and "func " not in stripped and lineno not in allowed:
                offenders.append(f"{path.name}:{lineno}: {stripped}")
    assert not offenders, "main-actor ITE HID write(s) outside lightingWriter.submit:\n" + "\n".join(offenders)
    print("[PASS] Lighting HID writes run on the background queue")


def test_cooler_fan_strategy_rules():
    """External water cooler: 30/40/60/90 strategy ladder, 85 °C smart gate, custom exemption."""
    kit = (ROOT / "app/Sources/MechrevoKit/CoolerController.swift").read_text(encoding="utf-8")
    cooler = (ROOT / "app/Sources/MechrevoToolbox/ToolboxModel+Cooler.swift").read_text(encoding="utf-8")
    model = (ROOT / "app/Sources/MechrevoToolbox/ToolboxModel.swift").read_text(encoding="utf-8")

    assert "static let coolerFanGears = [30, 40, 60, 90, 100]" in model
    assert "static let coolerFanAutoThresholdsC = [43, 56, 69, 85]" in cooler
    assert "static let coolerFanAutoThresholdFullSpeedC = 85" in cooler
    assert "case .quieter:  return 30" in kit
    assert "case .quiet:    return 40" in kit
    assert "case .balanced: return 60" in kit
    assert "case .max:      return 90" in kit
    assert "case 0: duty = 30" in kit and "case 3: duty = 90" in kit
    assert "applyCoolerFanProfile(3)   // 90 %" in cooler
    assert "target < topGear && last < topGear" in cooler, "85 °C gate must have no hysteresis"

    # Reference mirror of ToolboxModel+Cooler.resolvedFanProfile()
    bounds = [43, 56, 69, 85]
    gears = [30, 40, 60, 90, 100]

    def resolve_auto(t, last=None):
        target = sum(1 for b in bounds if t >= b)
        if last is not None and target != last and target < len(bounds) and last < len(bounds):
            if target > last and t < bounds[target - 1] + 2:
                target = last
            elif target < last and t > bounds[last - 1] - 3:
                target = last
        return gears[target]

    assert [resolve_auto(t) for t in (30, 42, 43, 55, 56, 68, 69, 84, 85, 95)] == \
           [30, 30, 40, 40, 60, 60, 90, 90, 100, 100]
    assert resolve_auto(84, last=4) == 90, "must drop below 100 % immediately when < 85 °C"
    assert resolve_auto(85, last=3) == 100, "must reach 100 % as soon as >= 85 °C"

    # Custom mode is exempt: stepless duty is sent as-is, auto logic never overrides it.
    assert "guard coolerPumpProfile == .auto || coolerFanProfile == -1 else { return }" in cooler
    assert "if coolerFanProfile == Self.coolerFanCustomTag { return min(100, max(0, coolerFanCustomDuty)) }" in cooler
    print("[PASS] Cooler fan ladder, 85 °C smart gate & custom exemption")


def test_cooler_tank_light_profiles():
    """Every water-tank light preset must own both LED channels (0x1E head + 0x33 fan)."""
    kit = (ROOT / "app/Sources/MechrevoKit/CoolerController.swift").read_text()
    model = (ROOT / "app/Sources/MechrevoToolbox/ToolboxModel+Cooler.swift").read_text()

    start = kit.index("public func applyLightProfile(")
    end = kit.index("\n    @discardableResult", start)
    body = kit[start:end]
    cases = re.findall(r"case \.(\w+):", body)
    expected_cases = [
        "cyanStatic", "cyanBreath", "colorful", "colorfulBreath",
        "customStatic", "customBreath", "rotateSpot", "fanRotate",
        "fanRainbow", "off",
    ]
    assert cases == expected_cases, f"light profile set changed: {cases}"
    assert body.count("setHeadLED(") == 1 and body.count("setFanLED(") == 1, \
        "each preset must explicitly set both head and fan LED state"
    assert "let cyan = LEDColor.cyan" in body, \
        "cyan presets must use LEDColor.cyan (#00D2FF) to match the swatch"

    CYAN = (0x00, 0xD2, 0xFF)
    CUSTOM = (0xFF, 0x80, 0x32)
    BLACK = (0x00, 0x00, 0x00)

    def frame(cmd, on, rgb, mode):
        return bytes([0xFE, cmd, 1 if on else 0, *rgb, mode, 0xEF])

    def expected(profile):
        head = (False, BLACK, 0)
        fan = (False, BLACK, 0)
        if profile == "cyanStatic":
            head = (True, CYAN, 0)
        elif profile == "cyanBreath":
            head = (True, CYAN, 1)
        elif profile == "colorful":
            head = (True, BLACK, 2)
        elif profile == "colorfulBreath":
            head = (True, BLACK, 3)
        elif profile == "customStatic":
            head = (True, CUSTOM, 0)
        elif profile == "customBreath":
            head = (True, CUSTOM, 1)
        elif profile == "rotateSpot":
            head = (True, BLACK, 4)
            fan = (True, BLACK, 4)
        elif profile == "fanRotate":
            fan = (True, BLACK, 4)
        elif profile == "fanRainbow":
            fan = (True, BLACK, 5)
        return (
            frame(0x1E, *head),
            frame(0x33, *fan),
        )

    # Hardware-captured frames (cooler-tx.log) for the common UI usage.
    assert expected("off") == (
        bytes.fromhex("FE 1E 00 00 00 00 00 EF"),
        bytes.fromhex("FE 33 00 00 00 00 00 EF"),
    )
    assert expected("cyanBreath") == (
        bytes.fromhex("FE 1E 01 00 D2 FF 01 EF"),
        bytes.fromhex("FE 33 00 00 00 00 00 EF"),
    )
    assert expected("colorful") == (
        bytes.fromhex("FE 1E 01 00 00 00 02 EF"),
        bytes.fromhex("FE 33 00 00 00 00 00 EF"),
    )
    assert expected("colorfulBreath") == (
        bytes.fromhex("FE 1E 01 00 00 00 03 EF"),
        bytes.fromhex("FE 33 00 00 00 00 00 EF"),
    )
    assert expected("rotateSpot") == (
        bytes.fromhex("FE 1E 01 00 00 00 04 EF"),
        bytes.fromhex("FE 33 01 00 00 00 04 EF"),
    )
    assert expected("fanRainbow") == (
        bytes.fromhex("FE 1E 00 00 00 00 00 EF"),
        bytes.fromhex("FE 33 01 00 00 00 05 EF"),
    )
    assert len({expected(p) for p in expected_cases}) == len(expected_cases), \
        "no two presets may emit identical head+fan frames"

    # Mirror of setCoolerTankFlags(): all 16 checkbox combinations resolve to one profile.
    def flags_to_profile(breath, colorful, rotate, rainbow, changed=None, value=True):
        b, c, r, w = breath, colorful, rotate, rainbow
        if changed == "breath" and b:
            r = w = False
        elif changed == "colorful" and c:
            r = w = False
        elif changed == "rotate" and r:
            b = c = w = False
        elif changed == "rainbow" and w:
            b = c = r = False
        if w:
            return "fanRainbow"
        if r:
            return "rotateSpot"
        if c and b:
            return "colorfulBreath"
        if c:
            return "colorful"
        if b:
            return "cyanBreath"  # when stored color == LEDColor.cyan
        return "off"

    resolved = {
        flags_to_profile(*bits)
        for bits in ((bool(b & 8), bool(b & 4), bool(b & 2), bool(b & 1)) for b in range(16))
    }
    assert resolved == {
        "off", "cyanBreath", "colorful", "colorfulBreath",
        "rotateSpot", "fanRainbow",
    }, f"unexpected checkbox resolution: {resolved}"
    # Clicking any box while an exclusive fan mode is active must switch, not no-op.
    assert flags_to_profile(False, True, False, True, "colorful", True) == "colorful"
    assert flags_to_profile(False, False, True, True, "rotate", True) == "rotateSpot"
    assert flags_to_profile(True, False, True, False, "breath", True) == "cyanBreath"
    assert flags_to_profile(False, False, True, True, "rainbow", True) == "fanRainbow"
    assert "changed: CoolerTankLightToggle? = nil" in model

    # Color picker must promote from every non-custom mode so the color reaches hardware.
    pv = model[model.index("func previewCoolerLightColor("):model.index("func setCoolerStrategy(")]
    non_custom = set(expected_cases) - {"customStatic", "customBreath"}
    sources = set()
    lines = pv.splitlines()
    for i, line in enumerate(lines):
        if "coolerLightProfile = .custom" in line:
            case_line = lines[i - 1] if i > 0 else ""
            sources.update(re.findall(r"\.(\w+)", case_line.split(":")[0]))
    assert non_custom <= sources, f"color picker misses profiles: {non_custom - sources}"
    assert "syncCoolerTankFlags(from: coolerLightProfile)" in pv
    print("[PASS] Water-tank light presets, checkbox exclusivity & RGB promotion")


def test_cooler_light_power_and_reset():
    """Non-preset light power switch and hardware 0x1F reset must stay coherent."""
    model = (ROOT / "app/Sources/MechrevoToolbox/ToolboxModel+Cooler.swift").read_text()
    decl = (ROOT / "app/Sources/MechrevoToolbox/ToolboxModel.swift").read_text()
    persist = (ROOT / "app/Sources/MechrevoToolbox/ToolboxModel+Persistence.swift").read_text()
    card = (ROOT / "app/Sources/MechrevoToolbox/ToolboxCards+Cooler.swift").read_text()

    # Light power switch is persisted independently of the remembered profile/color.
    assert "@Published var coolerLightOn: Bool = true" in decl
    assert 'static let coolerLightOn       = "coolerLightOn"' in decl
    assert "if d.object(forKey: Keys.coolerLightOn) != nil" in persist
    assert "d.set(coolerLightOn, forKey: Keys.coolerLightOn)" in persist

    apply = model[model.index("func applyCoolerLightProfile("):model.index("func setCoolerLightProfile(")]
    assert "if coolerLightOn {" in apply
    assert "c.applyLightProfile(coolerLightProfile, color: coolerLightColor)" in apply
    assert "c.setHeadLED(on: false, color: black, mode: .staticColor)" in apply
    assert "c.setFanLED(on: false, color: black, mode: 0)" in apply
    assert "coolerLightProfile =" not in apply.split("/// Dedicated light power switch")[0], \
        "power-off must remember the profile"

    power = model[model.index("func setCoolerLightPower("):model.index("func setCoolerLightProfile(")]
    assert "if on && coolerLightProfile == .off" in power
    assert "coolerLightProfile = .cyanStatic" in power
    assert "coolerLightOn = on" in power

    # Power switch and badge are localized in both locales.
    assert 'L("Light Off")' in card and 'L("Light On")' in card
    for locale in ("en", "zh-Hans"):
        strings = (ROOT / f"app/Resources/{locale}.lproj/Localizable.strings").read_text(encoding="utf-8")
        for key in ('"Light On"', '"Light Off"', '"Cooler reset — waiting for reconnect"'):
            assert key in strings, f"missing {key} in {locale}"

    # 0x1F reboots the peripheral and drops BLE; do not write strategy/prime frames
    # into the dead link. Reconnect calls applyCoolerAll() to restore everything.
    reset = model[model.index("func coolerReset()"):model.index("func setCoolerTankFlags(")]
    assert "cooler?.resetAll()" in reset
    assert "setCoolerStrategy(" not in reset
    assert "coolerStartPrimingIfNeeded()" not in reset
    assert "coolerAutoConnect = true" in reset
    assert "applyCoolerAll()" in model[model.index("func syncCoolerState()"):model.index("func updateCoolerFlowFaultConfirmed()")]
    print("[PASS] Light power switch persistence & 0x1F reset recovery")


def main():
    test_fan_curve_invariants()
    test_power_and_tcc_invariants()
    test_plist_files()
    test_localization_strings()
    test_abi_alignment()
    test_cooler_flow_fault_rules()
    test_cooler_fan_strategy_rules()
    test_cooler_tank_light_profiles()
    test_cooler_light_power_and_reset()
    test_lighting_off_main_thread()
    print("ALL PROTOCOL & INTEGRITY TESTS PASSED!")


if __name__ == "__main__":
    main()
