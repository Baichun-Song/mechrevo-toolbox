// MechrevoEC.cpp — Dual-transport Uniwill/Tongfang EC & WMI kernel driver for macOS.
#include "MechrevoEC.hpp"

#define LOG(fmt, ...) IOLog("MechrevoEC: " fmt "\n", ##__VA_ARGS__)

// Shared static pointer so local_mechrevo_EC can delegate 0x18xx / fallback calls to WMI.
static IOLock *gSharedWMILock = nullptr;
static local_mechrevo_WMI *gSharedWMI = nullptr;

static void ensureSharedLock() {
    if (__atomic_load_n(&gSharedWMILock, __ATOMIC_ACQUIRE)) return;
    IOLock *candidate = IOLockAlloc();
    if (!candidate) return;
    IOLock *expected = nullptr;
    if (!__atomic_compare_exchange_n(&gSharedWMILock, &expected, candidate, false,
                                     __ATOMIC_ACQ_REL, __ATOMIC_RELAXED)) {
        IOLockFree(candidate);
    }
}

static bool extractUInt32(OSObject *obj, uint32_t *out) {
    if (!obj || !out) return false;
    if (OSNumber *num = OSDynamicCast(OSNumber, obj)) {
        *out = num->unsigned32BitValue();
        return true;
    }
    if (OSData *data = OSDynamicCast(OSData, obj)) {
        if (data->getLength() >= 4) {
            const uint8_t *b = (const uint8_t *)data->getBytesNoCopy();
            *out = (uint32_t)b[0] | ((uint32_t)b[1] << 8) |
                   ((uint32_t)b[2] << 16) | ((uint32_t)b[3] << 24);
            return true;
        }
    }
    return false;
}

// ===========================================================================
// local_mechrevo_WMI — Uniwill PNP0C14 (\_SB.AMW0)
// ===========================================================================
OSDefineMetaClassAndStructors(local_mechrevo_WMI, IOService)

local_mechrevo_WMI *local_mechrevo_WMI::retainShared() {
    if (!gSharedWMILock) return nullptr;
    IOLockLock(gSharedWMILock);
    local_mechrevo_WMI *inst = gSharedWMI;
    if (inst) inst->retain();
    IOLockUnlock(gSharedWMILock);
    return inst;
}

IOService *local_mechrevo_WMI::probe(IOService *provider, SInt32 *score) {
    IOACPIPlatformDevice *dev = OSDynamicCast(IOACPIPlatformDevice, provider);
    if (!dev) return nullptr;
    if (dev->validateObject("_WDG") != kIOReturnSuccess) return nullptr;

    OSObject *wdgObj = nullptr;
    if (dev->evaluateObject("_WDG", &wdgObj) != kIOReturnSuccess || !wdgObj) {
        return nullptr;
    }

    bool matched = false;
    if (OSData *wdgData = OSDynamicCast(OSData, wdgObj)) {
        MRUniwillWMIDesc parsed = {};
        if (mrParseUniwillWDG((const uint8_t *)wdgData->getBytesNoCopy(), wdgData->getLength(), &parsed)) {
            // Confirm that the discovered ACPI methods actually exist on this device
            if (parsed.hasMgmt && dev->validateObject(parsed.mgmtMethod) != kIOReturnSuccess) {
                parsed.hasMgmt = false;
            }
            if (parsed.hasEvent && dev->validateObject("_WED") != kIOReturnSuccess) {
                parsed.hasEvent = false;
            }
            if (parsed.hasMgmt || parsed.hasEvent) {
                desc = parsed;
                matched = true;
            }
        }
    }
    wdgObj->release();

    if (!matched) return nullptr;
    return IOService::probe(provider, score);
}

bool local_mechrevo_WMI::start(IOService *provider) {
    if (!IOService::start(provider)) return false;

    wmi = OSDynamicCast(IOACPIPlatformDevice, provider);
    if (!wmi) return false;
    wmi->retain();

    lock = IOLockAlloc();
    if (!lock) {
        OSSafeReleaseNULL(wmi);
        return false;
    }

    ensureSharedLock();
    if (gSharedWMILock) {
        IOLockLock(gSharedWMILock);
        if (!gSharedWMI) gSharedWMI = this;
        IOLockUnlock(gSharedWMILock);
    }

    setProperty("KextVersion", kMRECKextVersionCode, 32);
    setProperty("HasWMIMgmt", desc.hasMgmt);
    setProperty("HasWMIEvent", desc.hasEvent);
    if (desc.hasMgmt) setProperty("MgmtMethod", desc.mgmtMethod);
    if (desc.hasEvent) {
        setProperty("EventNotifyID", desc.eventNotifyId, 32);
        setProperty("WMIEventCount", 0ULL, 32);
        setEventEnabled(true);
    }

    // Allow user space to connect directly when INOU0000 is absent (legacy Tongfang models)
    setProperty("IOUserClientClass", "local_mechrevo_ECUserClient");
    registerService();
    LOG("WMI started on %s (mgmt=%s, event=0x%02X)",
        provider->getName(), desc.hasMgmt ? desc.mgmtMethod : "none",
        desc.hasEvent ? desc.eventNotifyId : 0);
    return true;
}

void local_mechrevo_WMI::stop(IOService *provider) {
    restoreBatteryGateIfPinned();

    if (desc.hasEvent) {
        setEventEnabled(false);
    }

    if (gSharedWMILock) {
        IOLockLock(gSharedWMILock);
        if (gSharedWMI == this) gSharedWMI = nullptr;
        IOLockUnlock(gSharedWMILock);
    }

    if (lock) {
        IOLockFree(lock);
        lock = nullptr;
    }
    OSSafeReleaseNULL(wmi);
    IOService::stop(provider);
}

void local_mechrevo_WMI::setEventEnabled(bool enabled) {
    if (!wmi || !desc.hasEvent) return;
    if (wmi->validateObject(desc.eventEnable) != kIOReturnSuccess) return;
    OSNumber *arg = OSNumber::withNumber(enabled ? 1ULL : 0ULL, 32);
    if (!arg) return;
    OSObject *params[1] = { arg };
    IOReturn r = wmi->evaluateObject(desc.eventEnable, nullptr, params, 1);
    arg->release();
    LOG("%s(%u) -> 0x%x", desc.eventEnable, enabled ? 1 : 0, r);
}

IOReturn local_mechrevo_WMI::message(UInt32 type, IOService *provider, void *argument) {
    if (type != kIOACPIMessageDeviceNotification || !argument || !wmi || !desc.hasEvent) {
        return IOService::message(type, provider, argument);
    }
    UInt32 notify = *(UInt32 *)argument;
    if ((notify & 0xFF) != desc.eventNotifyId) {
        return kIOReturnSuccess;
    }

    OSNumber *arg = OSNumber::withNumber((uint64_t)(notify & 0xFF), 32);
    if (!arg) return kIOReturnNoMemory;
    OSObject *params[1] = { arg };
    OSObject *resObj = nullptr;
    IOReturn r = wmi->evaluateObject("_WED", &resObj, params, 1);
    arg->release();

    if (r != kIOReturnSuccess || !resObj) {
        OSSafeReleaseNULL(resObj);
        LOG("WMI _WED(0x%02X) failed 0x%x", notify & 0xFF, r);
        return kIOReturnSuccess;
    }

    uint32_t code = 0;
    bool ok = extractUInt32(resObj, &code);
    resObj->release();
    if (!ok) return kIOReturnSuccess;

    eventCount++;
    setProperty("WMIEventCount", eventCount, 32);
    setProperty("LastWMIEvent", code, 32);
    LOG("WMI event 0x%X (%u)", code, code);
    messageClients(kMRMessageWMIEvent, (void *)(uintptr_t)code);
    return kIOReturnSuccess;
}

IOReturn local_mechrevo_WMI::evaluateRawLocked(uint8_t func, uint32_t arg, uint32_t *outDword) {
    if (!wmi || !desc.hasMgmt || !outDword) return kIOReturnUnsupported;

    uint8_t buf[8] = { 0 };
    buf[0] = (uint8_t)(arg & 0xFF);
    buf[1] = (uint8_t)((arg >> 8) & 0xFF);
    buf[2] = (uint8_t)((arg >> 16) & 0xFF);
    buf[3] = (uint8_t)((arg >> 24) & 0xFF);
    buf[4] = 0;
    buf[5] = func;
    buf[6] = 0;
    buf[7] = 0;

    OSNumber *a0 = OSNumber::withNumber(0ULL, 32); // instance 0
    OSNumber *a1 = OSNumber::withNumber(4ULL, 32); // method id 4 = GetSetULong
    OSData   *a2 = OSData::withBytes(buf, sizeof(buf));
    if (!a0 || !a1 || !a2) {
        OSSafeReleaseNULL(a0);
        OSSafeReleaseNULL(a1);
        OSSafeReleaseNULL(a2);
        return kIOReturnNoMemory;
    }

    OSObject *params[3] = { a0, a1, a2 };
    OSObject *resObj = nullptr;
    IOReturn r = wmi->evaluateObject(desc.mgmtMethod, &resObj, params, 3);
    a0->release();
    a1->release();
    a2->release();

    // Fallback: some older BIOS DSDTs declare WMBC Arg2 as Integer instead of Buffer
    if (r != kIOReturnSuccess) {
        OSSafeReleaseNULL(resObj);
        uint64_t qword = ((uint64_t)func << 40) | (uint64_t)arg;
        OSNumber *b0 = OSNumber::withNumber(0ULL, 32);
        OSNumber *b1 = OSNumber::withNumber(4ULL, 32);
        OSNumber *b2 = OSNumber::withNumber(qword, 64);
        if (!b0 || !b1 || !b2) {
            OSSafeReleaseNULL(b0);
            OSSafeReleaseNULL(b1);
            OSSafeReleaseNULL(b2);
            return kIOReturnNoMemory;
        }
        OSObject *paramsInt[3] = { b0, b1, b2 };
        r = wmi->evaluateObject(desc.mgmtMethod, &resObj, paramsInt, 3);
        b0->release();
        b1->release();
        b2->release();
    }

    if (r != kIOReturnSuccess) {
        OSSafeReleaseNULL(resObj);
        return r;
    }

    uint32_t dword = 0;
    bool parsed = extractUInt32(resObj, &dword);
    OSSafeReleaseNULL(resObj);
    if (!parsed) return kIOReturnIOError;
    if (dword == 0xFEFEFEFEU) return kIOReturnIOError;

    *outDword = dword;
    return kIOReturnSuccess;
}

IOReturn local_mechrevo_WMI::readWMILocked(uint16_t addr, uint8_t *value) {
    uint32_t dword = 0;
    IOReturn r = evaluateRawLocked(1 /* READ */, (uint32_t)addr, &dword);
    if (r == kIOReturnSuccess) {
        *value = (uint8_t)(dword & 0xFF);
    }
    return r;
}

IOReturn local_mechrevo_WMI::writeWMILocked(uint16_t addr, uint8_t value) {
    uint32_t arg = ((uint32_t)value << 16) | (uint32_t)addr;
    uint32_t dword = 0;
    return evaluateRawLocked(0 /* WRITE */, arg, &dword);
}

IOReturn local_mechrevo_WMI::readEC(uint16_t addr, uint8_t *value) {
    if (!value || !mrReadAllowed(addr)) return kIOReturnBadArgument;
    if (!desc.hasMgmt) return kIOReturnUnsupported;
    IOLockLock(lock);
    IOReturn r = readWMILocked(addr, value);
    IOLockUnlock(lock);
    return r;
}

IOReturn local_mechrevo_WMI::writeEC(uint16_t addr, uint8_t value) {
    if (!mrWriteAllowed(addr, value)) {
        LOG("Blast Shield refused WMI write 0x%04X <- 0x%02X", addr, value);
        return kIOReturnBadArgument;
    }
    if (!desc.hasMgmt) return kIOReturnUnsupported;
    IOLockLock(lock);
    if (addr == 0x07C3) {
        if (value == 0x04 && !gatePinned) {
            uint8_t cur = 0x07;
            if (readWMILocked(0x07C3, &cur) == kIOReturnSuccess && cur != 0x04) {
                gateOriginal = cur;
                gatePinned = true;
            }
        } else if (value != 0x04) {
            gatePinned = false;
        }
    }
    IOReturn r = writeWMILocked(addr, value);
    IOLockUnlock(lock);
    return r;
}

IOReturn local_mechrevo_WMI::batchReadEC(const uint16_t *addrs, uint32_t count, uint8_t *outVals) {
    if (!addrs || !outVals || count == 0 || count > kMRMaxBatchRead) return kIOReturnBadArgument;
    for (uint32_t i = 0; i < count; i++) {
        if (!mrReadAllowed(addrs[i])) return kIOReturnBadArgument;
    }
    if (!desc.hasMgmt) return kIOReturnUnsupported;
    IOLockLock(lock);
    IOReturn r = kIOReturnSuccess;
    for (uint32_t i = 0; i < count; i++) {
        r = readWMILocked(addrs[i], &outVals[i]);
        if (r != kIOReturnSuccess) break;
    }
    IOLockUnlock(lock);
    return r;
}

IOReturn local_mechrevo_WMI::batchWriteEC(const MRECWriteEntry *entries, uint32_t count) {
    if (!entries || count == 0 || count > kMRMaxBatchWrite) return kIOReturnBadArgument;
    for (uint32_t i = 0; i < count; i++) {
        if (!mrWriteAllowed(entries[i].addr, entries[i].value)) {
            LOG("Blast Shield refused WMI batch write 0x%04X <- 0x%02X", entries[i].addr, entries[i].value);
            return kIOReturnBadArgument;
        }
    }
    if (!desc.hasMgmt) return kIOReturnUnsupported;
    IOLockLock(lock);
    IOReturn r = kIOReturnSuccess;
    for (uint32_t i = 0; i < count; i++) {
        r = writeWMILocked(entries[i].addr, entries[i].value);
        if (r != kIOReturnSuccess) break;
    }
    IOLockUnlock(lock);
    return r;
}

IOReturn local_mechrevo_WMI::evaluateWMI(uint8_t func, uint32_t arg, uint32_t *outDword) {
    if (!outDword || !mrWMICallAllowed(func, arg)) return kIOReturnBadArgument;
    if (!desc.hasMgmt) return kIOReturnUnsupported;
    IOLockLock(lock);
    IOReturn r = evaluateRawLocked(func, arg, outDword);
    IOLockUnlock(lock);
    return r;
}

uint64_t local_mechrevo_WMI::capabilities() {
    uint64_t caps = 0;
    if (desc.hasMgmt)  caps |= kMRCapWMIMgmt;
    if (desc.hasEvent) caps |= kMRCapWMIEvent;
    return caps;
}

void local_mechrevo_WMI::restoreBatteryGateIfPinned() {
    if (!lock) return;
    IOLockLock(lock);
    if (gatePinned && desc.hasMgmt) {
        LOG("auto-restoring 0x07C3 battery gate to 0x%02X", gateOriginal);
        writeWMILocked(0x07C3, gateOriginal);
        gatePinned = false;
    }
    IOLockUnlock(lock);
}

// ===========================================================================
// local_mechrevo_EC — Uniwill INOU0000 (\_SB.INOU)
// ===========================================================================
OSDefineMetaClassAndStructors(local_mechrevo_EC, IOService)

IOService *local_mechrevo_EC::probe(IOService *provider, SInt32 *score) {
    IOACPIPlatformDevice *dev = OSDynamicCast(IOACPIPlatformDevice, provider);
    if (!dev) return nullptr;
    if (dev->validateObject("ECRR") != kIOReturnSuccess ||
        dev->validateObject("ECRW") != kIOReturnSuccess) {
        return nullptr;
    }
    return IOService::probe(provider, score);
}

bool local_mechrevo_EC::start(IOService *provider) {
    if (!IOService::start(provider)) return false;

    inou = OSDynamicCast(IOACPIPlatformDevice, provider);
    if (!inou) return false;
    inou->retain();

    lock = IOLockAlloc();
    if (!lock) {
        OSSafeReleaseNULL(inou);
        return false;
    }

    ensureSharedLock();
    publishDiagnostics();
    setProperty("KextVersion", kMRECKextVersionCode, 32);
    setProperty("Transport", "INOU0000");
    setProperty("IOUserClientClass", "local_mechrevo_ECUserClient");
    registerService();
    LOG("EC driver started on %s (INOU0000 ECRR/ECRW)", provider->getName());
    return true;
}

void local_mechrevo_EC::stop(IOService *provider) {
    restoreBatteryGateIfPinned();
    if (lock) {
        IOLockFree(lock);
        lock = nullptr;
    }
    OSSafeReleaseNULL(inou);
    IOService::stop(provider);
}

IOReturn local_mechrevo_EC::readINOU(uint16_t addr, uint8_t *value) {
    if (!inou || addr > 0x0FFF) return kIOReturnBadArgument;
    OSNumber *a0 = OSNumber::withNumber((uint64_t)addr, 32);
    if (!a0) return kIOReturnNoMemory;
    OSObject *params[1] = { a0 };
    UInt32 raw = 0;
    IOReturn r = inou->evaluateInteger("ECRR", &raw, params, 1);
    a0->release();
    IOSleep(kMRINOUPacingMs);
    if (r != kIOReturnSuccess) return r;
    if (raw > 0xFF) return kIOReturnIOError;
    *value = (uint8_t)(raw & 0xFF);
    return kIOReturnSuccess;
}

IOReturn local_mechrevo_EC::writeINOU(uint16_t addr, uint8_t value) {
    if (!inou || addr > 0x0FFF) return kIOReturnBadArgument;
    OSNumber *a0 = OSNumber::withNumber((uint64_t)addr, 32);
    OSNumber *a1 = OSNumber::withNumber((uint64_t)value, 32);
    if (!a0 || !a1) {
        OSSafeReleaseNULL(a0);
        OSSafeReleaseNULL(a1);
        return kIOReturnNoMemory;
    }
    OSObject *params[2] = { a0, a1 };
    // ECRW returns nothing in ACPI DSDT; evaluateObject(nullptr) avoids type-mismatch failure.
    IOReturn r = inou->evaluateObject("ECRW", nullptr, params, 2);
    a0->release();
    a1->release();
    IOSleep(kMRINOUPacingMs);
    return r;
}

IOReturn local_mechrevo_EC::readECLocked(uint16_t addr, uint8_t *value) {
    if (mrNeedsWMITransport(addr)) {
        local_mechrevo_WMI *w = local_mechrevo_WMI::retainShared();
        if (!w) return kIOReturnUnsupported;
        IOReturn r = w->readEC(addr, value);
        w->release();
        return r;
    }
    IOReturn r = readINOU(addr, value);
    if (r != kIOReturnSuccess) {
        if (local_mechrevo_WMI *w = local_mechrevo_WMI::retainShared()) {
            r = w->readEC(addr, value);
            w->release();
        }
    }
    return r;
}

IOReturn local_mechrevo_EC::writeECLocked(uint16_t addr, uint8_t value) {
    if (addr == 0x07C3) {
        if (value == 0x04 && !gatePinned) {
            uint8_t cur = 0x07;
            if (readECLocked(0x07C3, &cur) == kIOReturnSuccess && cur != 0x04) {
                gateOriginal = cur;
                gatePinned = true;
            }
        } else if (value != 0x04) {
            gatePinned = false;
        }
    }

    if (mrNeedsWMITransport(addr)) {
        local_mechrevo_WMI *w = local_mechrevo_WMI::retainShared();
        if (!w) return kIOReturnUnsupported;
        IOReturn r = w->writeEC(addr, value);
        w->release();
        return r;
    }
    IOReturn r = writeINOU(addr, value);
    if (r != kIOReturnSuccess) {
        if (local_mechrevo_WMI *w = local_mechrevo_WMI::retainShared()) {
            r = w->writeEC(addr, value);
            w->release();
        }
    }
    return r;
}

IOReturn local_mechrevo_EC::readEC(uint16_t addr, uint8_t *value) {
    if (!value || !mrReadAllowed(addr)) return kIOReturnBadArgument;
    IOLockLock(lock);
    IOReturn r = readECLocked(addr, value);
    IOLockUnlock(lock);
    return r;
}

IOReturn local_mechrevo_EC::writeEC(uint16_t addr, uint8_t value) {
    if (!mrWriteAllowed(addr, value)) {
        LOG("Blast Shield refused write 0x%04X <- 0x%02X", addr, value);
        return kIOReturnBadArgument;
    }
    IOLockLock(lock);
    IOReturn r = writeECLocked(addr, value);
    IOLockUnlock(lock);
    return r;
}

IOReturn local_mechrevo_EC::batchReadEC(const uint16_t *addrs, uint32_t count, uint8_t *outVals) {
    if (!addrs || !outVals || count == 0 || count > kMRMaxBatchRead) return kIOReturnBadArgument;
    for (uint32_t i = 0; i < count; i++) {
        if (!mrReadAllowed(addrs[i])) return kIOReturnBadArgument;
    }
    IOLockLock(lock);
    IOReturn r = kIOReturnSuccess;
    for (uint32_t i = 0; i < count; i++) {
        r = readECLocked(addrs[i], &outVals[i]);
        if (r != kIOReturnSuccess) break;
    }
    IOLockUnlock(lock);
    return r;
}

IOReturn local_mechrevo_EC::batchWriteEC(const MRECWriteEntry *entries, uint32_t count) {
    if (!entries || count == 0 || count > kMRMaxBatchWrite) return kIOReturnBadArgument;
    for (uint32_t i = 0; i < count; i++) {
        if (!mrWriteAllowed(entries[i].addr, entries[i].value)) {
            LOG("Blast Shield refused batch write 0x%04X <- 0x%02X", entries[i].addr, entries[i].value);
            return kIOReturnBadArgument;
        }
    }
    IOLockLock(lock);
    IOReturn r = kIOReturnSuccess;
    for (uint32_t i = 0; i < count; i++) {
        r = writeECLocked(entries[i].addr, entries[i].value);
        if (r != kIOReturnSuccess) break;
    }
    IOLockUnlock(lock);
    return r;
}

IOReturn local_mechrevo_EC::evaluateWMI(uint8_t func, uint32_t arg, uint32_t *outDword) {
    local_mechrevo_WMI *w = local_mechrevo_WMI::retainShared();
    if (!w) return kIOReturnUnsupported;
    IOReturn r = w->evaluateWMI(func, arg, outDword);
    w->release();
    return r;
}

uint64_t local_mechrevo_EC::capabilities() {
    uint64_t caps = kMRCapINOU;
    if (local_mechrevo_WMI *w = local_mechrevo_WMI::retainShared()) {
        caps |= w->capabilities();
        w->release();
    }
    return caps;
}

void local_mechrevo_EC::restoreBatteryGateIfPinned() {
    if (!lock) return;
    IOLockLock(lock);
    if (gatePinned) {
        LOG("auto-restoring 0x07C3 battery gate to 0x%02X", gateOriginal);
        writeECLocked(0x07C3, gateOriginal);
        gatePinned = false;
    }
    IOLockUnlock(lock);
}

void local_mechrevo_EC::publishDiagnostics() {
    uint8_t v = 0;
    IOLockLock(lock);
    if (readINOU(0x0740, &v) == kIOReturnSuccess) setProperty("ProjectID", v, 32);
    if (readINOU(0x0765, &v) == kIOReturnSuccess) setProperty("SupportByte1", v, 32);
    if (readINOU(0x0766, &v) == kIOReturnSuccess) setProperty("SupportByte2", v, 32);
    if (readINOU(0x078E, &v) == kIOReturnSuccess) setProperty("FanCtrlCap", v, 32);
    IOLockUnlock(lock);
}

// ===========================================================================
// local_mechrevo_ECUserClient — Admin-gated UserClient for EC or WMI
// ===========================================================================
OSDefineMetaClassAndStructors(local_mechrevo_ECUserClient, IOUserClient)

// Allow root or any member of macOS "admin" group (gid 80), matching ThinkBookVPC.
static bool callerIsAdmin(task_t owningTask) {
    if (IOUserClient::clientHasPrivilege(owningTask, kIOClientPrivilegeAdministrator) == kIOReturnSuccess)
        return true;
    kauth_cred_t cred = kauth_cred_get();
    if (!cred) return false;
    int member = 0;
    return kauth_cred_ismember_gid(cred, 80 /* admin */, &member) == 0 && member;
}

bool local_mechrevo_ECUserClient::initWithTask(task_t owningTask, void *securityID, UInt32 type) {
    if (!IOUserClient::initWithTask(owningTask, securityID, type)) return false;
    if (!callerIsAdmin(owningTask)) {
        LOG("refused non-admin client");
        return false;
    }
    task = owningTask;
    return true;
}

bool local_mechrevo_ECUserClient::start(IOService *provider) {
    ecOwner  = OSDynamicCast(local_mechrevo_EC, provider);
    wmiOwner = OSDynamicCast(local_mechrevo_WMI, provider);
    if (!ecOwner && !wmiOwner) return false;
    return IOUserClient::start(provider);
}

IOReturn local_mechrevo_ECUserClient::clientClose() {
    // Safety net: if client crashed during temporary 0x07C3 battery gate pulse, restore immediately.
    if (ecOwner)  ecOwner->restoreBatteryGateIfPinned();
    if (wmiOwner) wmiOwner->restoreBatteryGateIfPinned();
    if (!isInactive()) terminate();
    return kIOReturnSuccess;
}

IOReturn local_mechrevo_ECUserClient::externalMethod(uint32_t selector, IOExternalMethodArguments *args,
                                                     IOExternalMethodDispatch *, OSObject *, void *) {
    if ((!ecOwner && !wmiOwner) || !args) return kIOReturnNotAttached;

    switch (selector) {
    case kMRSelectorReadEC: {
        if (args->scalarInputCount != 1 || args->scalarOutputCount != 1) return kIOReturnBadArgument;
        if (args->scalarInput[0] > 0xFFFF) return kIOReturnBadArgument;
        uint8_t val = 0;
        IOReturn r = ecOwner
            ? ecOwner->readEC((uint16_t)args->scalarInput[0], &val)
            : wmiOwner->readEC((uint16_t)args->scalarInput[0], &val);
        if (r == kIOReturnSuccess) args->scalarOutput[0] = val;
        return r;
    }
    case kMRSelectorWriteEC: {
        if (args->scalarInputCount != 2) return kIOReturnBadArgument;
        if (args->scalarInput[0] > 0xFFFF || args->scalarInput[1] > 0xFF) return kIOReturnBadArgument;
        return ecOwner
            ? ecOwner->writeEC((uint16_t)args->scalarInput[0], (uint8_t)args->scalarInput[1])
            : wmiOwner->writeEC((uint16_t)args->scalarInput[0], (uint8_t)args->scalarInput[1]);
    }
    case kMRSelectorBatchReadEC: {
        if (!args->structureInput || !args->structureOutput) return kIOReturnBadArgument;
        if ((args->structureInputSize % sizeof(uint16_t)) != 0) return kIOReturnBadArgument;
        uint32_t count = (uint32_t)(args->structureInputSize / sizeof(uint16_t));
        if (count == 0 || count > kMRMaxBatchRead || args->structureOutputSize < count)
            return kIOReturnBadArgument;
        IOReturn r = ecOwner
            ? ecOwner->batchReadEC((const uint16_t *)args->structureInput, count, (uint8_t *)args->structureOutput)
            : wmiOwner->batchReadEC((const uint16_t *)args->structureInput, count, (uint8_t *)args->structureOutput);
        if (r == kIOReturnSuccess) args->structureOutputSize = count;
        return r;
    }
    case kMRSelectorBatchWriteEC: {
        if (!args->structureInput) return kIOReturnBadArgument;
        if ((args->structureInputSize % sizeof(MRECWriteEntry)) != 0) return kIOReturnBadArgument;
        uint32_t count = (uint32_t)(args->structureInputSize / sizeof(MRECWriteEntry));
        if (count == 0 || count > kMRMaxBatchWrite) return kIOReturnBadArgument;
        return ecOwner
            ? ecOwner->batchWriteEC((const MRECWriteEntry *)args->structureInput, count)
            : wmiOwner->batchWriteEC((const MRECWriteEntry *)args->structureInput, count);
    }
    case kMRSelectorGetCapabilities: {
        if (args->scalarOutputCount < 2) return kIOReturnBadArgument;
        args->scalarOutput[0] = ecOwner ? ecOwner->capabilities() : wmiOwner->capabilities();
        args->scalarOutput[1] = kMRECKextVersionCode;
        return kIOReturnSuccess;
    }
    case kMRSelectorEvaluateWMI: {
        if (args->scalarInputCount != 2 || args->scalarOutputCount != 1) return kIOReturnBadArgument;
        if (args->scalarInput[0] > 0xFF || args->scalarInput[1] > 0xFFFFFFFFULL) return kIOReturnBadArgument;
        uint32_t out = 0;
        IOReturn r = ecOwner
            ? ecOwner->evaluateWMI((uint8_t)args->scalarInput[0], (uint32_t)args->scalarInput[1], &out)
            : wmiOwner->evaluateWMI((uint8_t)args->scalarInput[0], (uint32_t)args->scalarInput[1], &out);
        if (r == kIOReturnSuccess) args->scalarOutput[0] = out;
        return r;
    }
    }
    return kIOReturnUnsupported;
}
