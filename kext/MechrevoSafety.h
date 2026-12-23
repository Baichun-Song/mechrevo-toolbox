// MechrevoSafety.h — Pure C/C++ shared ABI, Hardware Blast Shield, register whitelist,
// and ACPI WMI _WDG parser. Zero macOS kernel headers so it compiles identically inside
// MechrevoEC.kext and in standalone host unit tests.
#pragma once

#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>
#include <string.h>

// ---------------------------------------------------------------------------
// Shared UserClient ABI (must match app/Sources/MechrevoKit/ECConnection.swift)
// ---------------------------------------------------------------------------

#define kMRECKextVersionMajor 1
#define kMRECKextVersionMinor 0
#define kMRECKextVersionPatch 0
#define kMRECKextVersionCode  ((kMRECKextVersionMajor << 16) | (kMRECKextVersionMinor << 8) | kMRECKextVersionPatch)

#define kMRMaxBatchRead   64
#define kMRMaxBatchWrite  128

enum MRECSelector : uint32_t {
    kMRSelectorReadEC          = 0, // in: [addr]           out: [byte]
    kMRSelectorWriteEC         = 1, // in: [addr, value]    out: none
    kMRSelectorBatchReadEC     = 2, // in: uint16_t[N]      out: uint8_t[N]
    kMRSelectorBatchWriteEC    = 3, // in: MRECWriteEntry[N] out: none
    kMRSelectorGetCapabilities = 4, // in: none             out: [caps, version]
    kMRSelectorEvaluateWMI     = 5, // in: [func, arg]      out: [dword]
    kMRSelectorCount
};

enum MRECCapabilityBits : uint64_t {
    kMRCapINOU      = (1ULL << 0), // \_SB.INOU (INOU0000) ECRR/ECRW active
    kMRCapWMIMgmt   = (1ULL << 1), // \_SB.AMW0 (PNP0C14) ABBC0F6F WMBC active
    kMRCapWMIEvent  = (1ULL << 2), // \_SB.AMW0 (PNP0C14) ABBC0F72 _WED active
};

struct MRECWriteEntry {
    uint16_t addr;
    uint8_t  value;
    uint8_t  reserved;
};

// Uniwill / Tongfang WMI GUIDs (little-endian mixed-endian binary representation in _WDG)
// ABBC0F6F-8EA1-11D1-00A0-C90629100000 — AcpiTest_MULong (GetSetULong, method id 4)
static const uint8_t kUniwillMgmtGuidBC[16] = {
    0x6F, 0x0F, 0xBC, 0xAB, 0xA1, 0x8E, 0xD1, 0x11,
    0x00, 0xA0, 0xC9, 0x06, 0x29, 0x10, 0x00, 0x00
};

// ABBC0F72-8EA1-11D1-00A0-C90629100000 — AcpiTest_EventULong (hardware hotkey events)
static const uint8_t kUniwillEventGuid2[16] = {
    0x72, 0x0F, 0xBC, 0xAB, 0xA1, 0x8E, 0xD1, 0x11,
    0x00, 0xA0, 0xC9, 0x06, 0x29, 0x10, 0x00, 0x00
};

// _WDG flags (ACPI-WMI spec)
#define kMRWMIFlagExpensive 0x01
#define kMRWMIFlagMethod    0x02
#define kMRWMIFlagString    0x04
#define kMRWMIFlagEvent     0x08

struct MRWDGBlock {
    uint8_t guid[16];
    union {
        char objectId[2];
        struct {
            uint8_t notifyId;
            uint8_t reserved;
        } event;
    } id;
    uint8_t instanceCount;
    uint8_t flags;
} __attribute__((packed));

struct MRUniwillWMIDesc {
    bool    hasMgmt;
    char    mgmtMethod[5];   // e.g. "WMBC"
    bool    hasEvent;
    uint8_t eventNotifyId;   // e.g. 0xD2
    char    eventEnable[5];  // e.g. "WED2"
};

static inline char mrHexDigit(uint8_t nibble) {
    return (char)(nibble < 10 ? ('0' + nibble) : ('A' + (nibble - 10)));
}

// Parse an ACPI _WDG buffer looking for Uniwill management & event blocks.
static inline bool mrParseUniwillWDG(const uint8_t *buf, size_t len, struct MRUniwillWMIDesc *out) {
    if (!buf || !out) return false;
    memset(out, 0, sizeof(*out));
    if (len < sizeof(struct MRWDGBlock) || (len % sizeof(struct MRWDGBlock)) != 0)
        return false;

    size_t count = len / sizeof(struct MRWDGBlock);
    for (size_t i = 0; i < count; i++) {
        struct MRWDGBlock blk;
        memcpy(&blk, buf + i * sizeof(struct MRWDGBlock), sizeof(blk));

        if (!out->hasMgmt && (blk.flags & kMRWMIFlagMethod) &&
            memcmp(blk.guid, kUniwillMgmtGuidBC, 16) == 0) {
            out->hasMgmt = true;
            out->mgmtMethod[0] = 'W';
            out->mgmtMethod[1] = 'M';
            out->mgmtMethod[2] = blk.id.objectId[0];
            out->mgmtMethod[3] = blk.id.objectId[1];
            out->mgmtMethod[4] = '\0';
        }

        if (!out->hasEvent && (blk.flags & kMRWMIFlagEvent) &&
            memcmp(blk.guid, kUniwillEventGuid2, 16) == 0) {
            out->hasEvent = true;
            out->eventNotifyId = blk.id.event.notifyId;
            out->eventEnable[0] = 'W';
            out->eventEnable[1] = 'E';
            out->eventEnable[2] = mrHexDigit((blk.id.event.notifyId >> 4) & 0x0F);
            out->eventEnable[3] = mrHexDigit(blk.id.event.notifyId & 0x0F);
            out->eventEnable[4] = '\0';
        }
    }
    return out->hasMgmt || out->hasEvent;
}

// ---------------------------------------------------------------------------
// Hardware Blast Shield & Strict Register Whitelist
// ---------------------------------------------------------------------------
// Every EC read and write from user space passes through these validators in
// ring 0. Unlisted addresses and dangerous register values are rejected with
// kIOReturnBadArgument before any ACPI method is evaluated.

static inline bool mrReadAllowed(uint16_t addr) {
    // Sensors, tachometers, silent flag, battery telemetry
    if (addr >= 0x0400 && addr <= 0x04FF) return true;
    // OEM control, modes, power limits, battery limit, switches, EC lighting
    if (addr >= 0x0700 && addr <= 0x07FF) return true;
    // Persistent battery limit storage (read-only via WMI if exposed)
    if (addr == 0x087F) return true;
    // MiniLED local dimming capability
    if (addr == 0x0D4F) return true;
    // RamFan1p5 custom fan table (UpT/DownT/Duty for CPU & GPU)
    if (addr >= 0x0F00 && addr <= 0x0F5F) return true;
    // Immediate fan duty & keyboard backlight PWM registers (WMI path)
    if (addr >= 0x1801 && addr <= 0x1809) return true;
    return false;
}

static inline bool mrWriteAllowed(uint16_t addr, uint8_t val) {
    // 1. RamFan1p5 16-point custom fan curve area (0x0F00..0x0F5F)
    if (addr >= 0x0F00 && addr <= 0x0F5F) {
        // Temperature thresholds: CPU UpT (0x0F00..0x0F0F), CPU DownT (0x0F10..0x0F1F),
        // GPU UpT (0x0F30..0x0F3F), GPU DownT (0x0F40..0x0F4F)
        if ((addr >= 0x0F00 && addr <= 0x0F1F) || (addr >= 0x0F30 && addr <= 0x0F4F)) {
            return true;
        }
        // CPU Fan Duty (0x0F20..0x0F2F): 0..200 (0x00..0xC8)
        if (addr >= 0x0F20 && addr <= 0x0F2F) {
            return val <= 0xC8;
        }
        // GPU Fan Duty (0x0F50..0x0F5E): 0..200 (0x00..0xC8)
        if (addr >= 0x0F50 && addr <= 0x0F5E) {
            return val <= 0xC8;
        }
        // 0x0F5F (ADDR_RAMFAN_TABLE_CTRL): NEVER allow 0x00!
        // Writing 0x00 trips EC fail-safe watchdog -> permanent 5000+ RPM fan lockup.
        // Both OpenRevo (0xA0..0xC8) and tuxedo-drivers (0xC8) stay within [0xA0, 0xC8].
        if (addr == 0x0F5F) {
            return val >= 0xA0 && val <= 0xC8;
        }
        return false;
    }

    // 2. Explicit whitelist of verified Tongfang / Uniwill control registers
    switch (addr) {
    case 0x045B: // ADDR_TURBO_TRIGGER (Silent mode status flag: 0 or 1)
        return val == 0 || val == 1;

    case 0x0706: // ADDR_CUSTOM_MODE (64 = off, 65 = custom mode enabled)
        return val == 64 || val == 65;

    case 0x0726: // ADDR_AC_RECOVERY (bit 3) + Q-Key custom LED (bit 7)
    case 0x0727: // ADDR_CAMERA_CUTOFF (bit 3) + Q-Key custom LED (bit 6)
    case 0x0741: // ADDR_AP_OEM_BYTE (bit 0 APExist, bit 7 APActive)
    case 0x074E: // ADDR_FN_LOCK (bit 4)
    case 0x0751: // ADDR_FAN_BOOST_CLAMP (mode base 0xA0/0x00/0x10 + bit 4 SuperPerf + bit 6 FanBoost)
    case 0x0767: // ADDR_TRIGGER_BYTE (WinLock/FanBoost/Silent/USB/RGB latch/Logo/Rainbow)
    case 0x0768: // ADDR_STATUS_BYTE / ADDR_RGB_CONTROL (breathing color bits [2:0])
    case 0x078C: // ADDR_BACKLIGHT_WHITE (EC backlight power rail + brightness nibble)
    case 0x07A6: // ADDR_BATTERY_PROTECTION_MODE (battery preset + touchpad bit 3)
    case 0x07AB: // ADDR_MODE_INDEX (mode bits [4:1] + logo brightness [7:5] + support bit 0)
    case 0x07C5: // ADDR_FAN_ISOLATED (bit 7 independent CPU/GPU fan table)
    case 0x07C6: // ADDR_FAN_TABLE_LATCH (bit 2 enable/commit RamFan1p5 table)
        return true;

    case 0x0787: // ADDR_FAN_RAMP_RATE — NEVER allow 0x00 (stalls EC ramp transition timer)
        return val != 0x00;

    case 0x0769: // ADDR_RGB_RED   (0..50)
    case 0x076A: // ADDR_RGB_GREEN (0..50)
    case 0x076B: // ADDR_RGB_BLUE  (0..50)
        return val <= 50;

    case 0x0770: // ADDR_BATTERY_PLATFORM_OVERRIDE — only allow safe reset (0xFF)
        return val == 0xFF;

    case 0x0783: // ADDR_CUSTOM_PL1 (0 = factory default, or 15..240 W)
        return val == 0 || (val >= 15 && val <= 240);

    case 0x0784: // ADDR_CUSTOM_PL2 (0 = factory default, or 15..250 W)
    case 0x0785: // ADDR_CUSTOM_PL4 (0 = factory default, or 35..250 W)
        return val == 0 || (val >= 15 && val <= 250);

    case 0x0786: // ADDR_CUSTOM_TCC — NEVER allow 0x00 (triggers 0°C BD PROCHOT 0.8GHz freeze!)
        return val != 0x00;

    case 0x07B9: // ADDR_BATTERY_LIMIT_UP (0 = unlimited/100%, or 40..100%)
        return val == 0 || (val >= 40 && val <= 100);

    case 0x07D0: // ADDR_BATTERY_LIMIT_DOWN (0 = unlimited, or 35..95%)
        return val == 0 || (val >= 35 && val <= 95);

    case 0x07C3: // ADDR_PLATFORM_REAL_ID (temporary pulse gate 0x04 or restore original 0x00..0x0F)
        return val <= 0x0F;

    case 0x1804: // Immediate CPU fan duty via WMI (0..200)
    case 0x1809: // Immediate GPU fan duty via WMI (0..200)
        return val <= 0xC8;

    case 0x1802: // Immediate white keyboard backlight PWM via WMI
    case 0x1803: // Immediate RGB Red PWM via WMI
    case 0x1805: // Immediate RGB Green PWM via WMI
    case 0x1808: // Immediate RGB Blue PWM via WMI
        return true;

    default:
        return false;
    }
}

static inline bool mrWMICallAllowed(uint8_t func, uint32_t arg) {
    // Allow Uniwill WMI feature toggle (func 5) for known safe codes (e.g. MiniLED local dimming 0x0D/0x0E).
    if (func == 5) {
        return arg == 0x0D || arg == 0x0E;
    }
    return false;
}

static inline bool mrNeedsWMITransport(uint16_t addr) {
    return addr >= 0x1000 || addr == 0x087F;
}
