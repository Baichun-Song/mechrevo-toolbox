// MechrevoEC.hpp — macOS IOKit kernel extension bridging Mechrevo / Tongfang (Uniwill)
// ACPI EC (INOU0000) and WMI (PNP0C14 / AMW0) to user space with a strict kernel whitelist.
#pragma once

#include <IOKit/IOService.h>
#include <IOKit/IOUserClient.h>
#include <IOKit/IOLib.h>
#include <IOKit/IOLocks.h>
#include <IOKit/acpi/IOACPIPlatformDevice.h>
#include <IOKit/acpi/IOACPITypes.h>
#include <sys/kauth.h>

#include "MechrevoSafety.h"

// Vendor-specific IOKit interest notification sent to user-space clients of
// local_mechrevo_WMI whenever a physical hotkey / EC WMI event arrives.
// Must match app/Sources/MechrevoKit/ECConnection.swift (0xE3FF8061).
#define kMRMessageWMIEvent iokit_vendor_specific_msg(0x61)

// Inter-call pacing (ms) after INOU.ECRR/ECRW to match OEM UWACPIDriver / Linux uniwill-laptop.
#define kMRINOUPacingMs 6

// Forward declarations
class local_mechrevo_WMI;

// ===========================================================================
// local_mechrevo_EC — Attaches to \_SB.INOU (_HID INOU0000)
// ===========================================================================
class local_mechrevo_EC : public IOService {
    OSDeclareDefaultStructors(local_mechrevo_EC)

public:
    IOService *probe(IOService *provider, SInt32 *score) override;
    bool start(IOService *provider) override;
    void stop(IOService *provider) override;

    IOReturn readEC(uint16_t addr, uint8_t *value);
    IOReturn writeEC(uint16_t addr, uint8_t value);
    IOReturn batchReadEC(const uint16_t *addrs, uint32_t count, uint8_t *outVals);
    IOReturn batchWriteEC(const MRECWriteEntry *entries, uint32_t count);
    IOReturn evaluateWMI(uint8_t func, uint32_t arg, uint32_t *outDword);
    uint64_t capabilities();

    void restoreBatteryGateIfPinned();

private:
    IOACPIPlatformDevice *inou = nullptr;
    IOLock *lock = nullptr;

    // Auto-heal tracker for temporary 0x07C3 battery gate pulse
    bool    gatePinned = false;
    uint8_t gateOriginal = 0x07;

    IOReturn readECLocked(uint16_t addr, uint8_t *value);
    IOReturn writeECLocked(uint16_t addr, uint8_t value);
    IOReturn readINOU(uint16_t addr, uint8_t *value);
    IOReturn writeINOU(uint16_t addr, uint8_t value);
    void publishDiagnostics();
};

// ===========================================================================
// local_mechrevo_WMI — Attaches to Uniwill WMI (\_SB.AMW0, _HID PNP0C14)
// ===========================================================================
class local_mechrevo_WMI : public IOService {
    OSDeclareDefaultStructors(local_mechrevo_WMI)

public:
    IOService *probe(IOService *provider, SInt32 *score) override;
    bool start(IOService *provider) override;
    void stop(IOService *provider) override;
    IOReturn message(UInt32 type, IOService *provider, void *argument) override;

    IOReturn readEC(uint16_t addr, uint8_t *value);
    IOReturn writeEC(uint16_t addr, uint8_t value);
    IOReturn batchReadEC(const uint16_t *addrs, uint32_t count, uint8_t *outVals);
    IOReturn batchWriteEC(const MRECWriteEntry *entries, uint32_t count);
    IOReturn evaluateWMI(uint8_t func, uint32_t arg, uint32_t *outDword);
    uint64_t capabilities();

    bool hasMgmt() const { return desc.hasMgmt; }
    bool hasEvent() const { return desc.hasEvent; }

    void restoreBatteryGateIfPinned();

    // Retained singleton access for local_mechrevo_EC cross-transport delegation
    static local_mechrevo_WMI *retainShared();

private:
    IOACPIPlatformDevice *wmi = nullptr;
    IOLock *lock = nullptr;
    MRUniwillWMIDesc desc = {};
    uint32_t eventCount = 0;

    bool    gatePinned = false;
    uint8_t gateOriginal = 0x07;

    IOReturn evaluateRawLocked(uint8_t func, uint32_t arg, uint32_t *outDword);
    IOReturn readWMILocked(uint16_t addr, uint8_t *value);
    IOReturn writeWMILocked(uint16_t addr, uint8_t value);
    void setEventEnabled(bool enabled);
};

// ===========================================================================
// local_mechrevo_ECUserClient — Shared admin-gated IOUserClient for EC or WMI
// ===========================================================================
class local_mechrevo_ECUserClient : public IOUserClient {
    OSDeclareDefaultStructors(local_mechrevo_ECUserClient)

public:
    bool initWithTask(task_t owningTask, void *securityID, UInt32 type) override;
    bool start(IOService *provider) override;
    IOReturn clientClose() override;
    IOReturn externalMethod(uint32_t selector, IOExternalMethodArguments *args,
                            IOExternalMethodDispatch *dispatch, OSObject *target,
                            void *reference) override;

private:
    local_mechrevo_EC  *ecOwner  = nullptr;
    local_mechrevo_WMI *wmiOwner = nullptr;
    task_t task = nullptr;
};
