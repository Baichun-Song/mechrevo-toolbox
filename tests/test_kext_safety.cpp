// Standalone C++17 unit tests for MechrevoEC.kext ring-0 Hardware Blast Shield
// and ACPI WMI _WDG parser (runs natively on Linux & macOS).
#include <cassert>
#include <cstdio>
#include <cstring>
#include "MechrevoSafety.h"

static void testWDGParser() {
    // Construct a realistic Tongfang/Uniwill _WDG table containing:
    //  1) An unrelated dummy GUID block
    //  2) Uniwill Management GUID ABBC0F6F-8EA1-11D1-00A0-C90629100000 (objectId "BC", method flag)
    //  3) Uniwill Event GUID      ABBC0F72-8EA1-11D1-00A0-C90629100000 (notifyId 0xD2, event flag)
    MRWDGBlock blocks[3];
    memset(blocks, 0, sizeof(blocks));

    // Dummy block
    blocks[0].guid[0] = 0xDE;
    blocks[0].id.objectId[0] = 'X';
    blocks[0].id.objectId[1] = 'X';
    blocks[0].flags = kMRWMIFlagMethod;

    // Uniwill Management block -> WMBC
    memcpy(blocks[1].guid, kUniwillMgmtGuidBC, 16);
    blocks[1].id.objectId[0] = 'B';
    blocks[1].id.objectId[1] = 'C';
    blocks[1].instanceCount = 1;
    blocks[1].flags = kMRWMIFlagMethod;

    // Uniwill Event block -> WED2 (notify 0xD2)
    memcpy(blocks[2].guid, kUniwillEventGuid2, 16);
    blocks[2].id.event.notifyId = 0xD2;
    blocks[2].instanceCount = 1;
    blocks[2].flags = kMRWMIFlagEvent;

    MRUniwillWMIDesc desc;
    assert(mrParseUniwillWDG(reinterpret_cast<const uint8_t *>(blocks), sizeof(blocks), &desc));
    assert(desc.hasMgmt);
    assert(strcmp(desc.mgmtMethod, "WMBC") == 0);
    assert(desc.hasEvent);
    assert(desc.eventNotifyId == 0xD2);
    assert(strcmp(desc.eventEnable, "WED2") == 0);

    // Reject truncated / misaligned _WDG buffers
    assert(!mrParseUniwillWDG(reinterpret_cast<const uint8_t *>(blocks), 19, &desc));
    assert(!mrParseUniwillWDG(nullptr, sizeof(blocks), &desc));

    // Reject unrelated-only table
    assert(!mrParseUniwillWDG(reinterpret_cast<const uint8_t *>(&blocks[0]), sizeof(MRWDGBlock), &desc));
    printf("[PASS] WDG parser tests\n");
}

static void testReadWhitelist() {
    // Allowed sensor, OEM, RamFan1p5, and WMI immediate ranges
    assert(mrReadAllowed(0x043E)); // CPU temp
    assert(mrReadAllowed(0x044F)); // GPU temp
    assert(mrReadAllowed(0x0464)); // CPU fan RPM hi
    assert(mrReadAllowed(0x046B)); // GPU fan RPM lo A
    assert(mrReadAllowed(0x046D)); // GPU fan RPM lo B
    assert(mrReadAllowed(0x0740)); // ProjectID
    assert(mrReadAllowed(0x078E)); // Universal fan ctrl
    assert(mrReadAllowed(0x087F)); // Persistent battery limit
    assert(mrReadAllowed(0x0F00)); // RamFan start
    assert(mrReadAllowed(0x0F5F)); // RamFan ctrl
    assert(mrReadAllowed(0x1804)); // Immediate fan 0
    assert(mrReadAllowed(0x1809)); // Immediate fan 1

    // Disallowed arbitrary memory/EC regions
    assert(!mrReadAllowed(0x0000));
    assert(!mrReadAllowed(0x03FF));
    assert(!mrReadAllowed(0x0500));
    assert(!mrReadAllowed(0x0900));
    assert(!mrReadAllowed(0x0F60));
    assert(!mrReadAllowed(0x1800));
    assert(!mrReadAllowed(0x180A));
    assert(!mrReadAllowed(0xFFFF));
    printf("[PASS] EC read whitelist tests\n");
}

static void testWriteBlastShield() {
    // 0x0F5F watchdog panic guard: NEVER 0x00, must be [0xA0..0xC8]
    assert(!mrWriteAllowed(0x0F5F, 0x00));
    assert(!mrWriteAllowed(0x0F5F, 0x9F));
    assert( mrWriteAllowed(0x0F5F, 0xA0));
    assert( mrWriteAllowed(0x0F5F, 0xC8));
    assert(!mrWriteAllowed(0x0F5F, 0xC9));

    // Fan duty bounds: 0..200 (0x00..0xC8)
    assert( mrWriteAllowed(0x0F20, 0x00)); // Curve step 0 standby
    assert( mrWriteAllowed(0x0F20, 0x01)); // Manual 0% anti-spinup
    assert( mrWriteAllowed(0x0F2F, 0xC8)); // 100%
    assert(!mrWriteAllowed(0x0F2F, 0xC9));
    assert( mrWriteAllowed(0x0F50, 0x00));
    assert( mrWriteAllowed(0x0F5E, 0xC8));
    assert(!mrWriteAllowed(0x0F5E, 0xFF));
    assert( mrWriteAllowed(0x1804, 0xC8));
    assert(!mrWriteAllowed(0x1804, 0xC9));
    assert( mrWriteAllowed(0x1809, 0x01));
    assert(!mrWriteAllowed(0x1809, 0xFF));

    // CustomMode 0x0706: strictly 64 or 65
    assert( mrWriteAllowed(0x0706, 64));
    assert( mrWriteAllowed(0x0706, 65));
    assert(!mrWriteAllowed(0x0706, 0));
    assert(!mrWriteAllowed(0x0706, 66));

    // Intel TCC 0x0786: NEVER 0x00
    assert(!mrWriteAllowed(0x0786, 0x00));
    assert( mrWriteAllowed(0x0786, 0x05));
    assert( mrWriteAllowed(0x0786, 0x88));

    // Fan ramp rate 0x0787: NEVER 0x00
    assert(!mrWriteAllowed(0x0787, 0x00));
    assert( mrWriteAllowed(0x0787, 0x81));
    assert( mrWriteAllowed(0x0787, 0x83));

    // ROMID override 0x0770: ONLY 0xFF
    assert( mrWriteAllowed(0x0770, 0xFF));
    assert(!mrWriteAllowed(0x0770, 0x00));
    assert(!mrWriteAllowed(0x0770, 0x01));

    // Power limits
    assert( mrWriteAllowed(0x0783, 0));
    assert(!mrWriteAllowed(0x0783, 14));
    assert( mrWriteAllowed(0x0783, 55));
    assert(!mrWriteAllowed(0x0783, 241));
    assert( mrWriteAllowed(0x0784, 75));
    assert( mrWriteAllowed(0x0785, 115));

    // Battery limits & 0x07C3 gate
    assert( mrWriteAllowed(0x07B9, 0));
    assert(!mrWriteAllowed(0x07B9, 39));
    assert( mrWriteAllowed(0x07B9, 80));
    assert( mrWriteAllowed(0x07B9, 100));
    assert(!mrWriteAllowed(0x07B9, 101));
    assert( mrWriteAllowed(0x07D0, 75));
    assert(!mrWriteAllowed(0x07D0, 34));
    assert( mrWriteAllowed(0x07C3, 0x04));
    assert(!mrWriteAllowed(0x07C3, 0x10));

    // RGB 0..50
    assert( mrWriteAllowed(0x0769, 50));
    assert(!mrWriteAllowed(0x0769, 51));

    // Unlisted / dangerous registers MUST be denied
    assert(!mrWriteAllowed(0x043E, 50)); // Read-only CPU temp
    assert(!mrWriteAllowed(0x0740, 10)); // Read-only ProjectID
    assert(!mrWriteAllowed(0x0765, 0xFF));
    assert(!mrWriteAllowed(0x0766, 0xFF));
    assert(!mrWriteAllowed(0x078E, 0xFF));
    assert(!mrWriteAllowed(0x087F, 80));
    assert(!mrWriteAllowed(0x0001, 0x00));
    printf("[PASS] Hardware Blast Shield write whitelist tests\n");
}

static void testTransportRoutingAndWMI() {
    assert(!mrNeedsWMITransport(0x043E));
    assert(!mrNeedsWMITransport(0x0751));
    assert(!mrNeedsWMITransport(0x0F5F));
    assert( mrNeedsWMITransport(0x087F));
    assert( mrNeedsWMITransport(0x1804));
    assert( mrNeedsWMITransport(0x1809));

    assert( mrWMICallAllowed(5, 0x0D));
    assert( mrWMICallAllowed(5, 0x0E));
    assert(!mrWMICallAllowed(5, 0x01));
    assert(!mrWMICallAllowed(0, 0x0D));
    printf("[PASS] Transport routing & WMI call filter tests\n");
}

int main() {
    static_assert(sizeof(MRWDGBlock) == 20, "ACPI _WDG block must be exactly 20 bytes");
    static_assert(sizeof(MRECWriteEntry) == 4, "MRECWriteEntry ABI must be exactly 4 bytes");
    testWDGParser();
    testReadWhitelist();
    testWriteBlastShield();
    testTransportRoutingAndWMI();
    printf("ALL KEXT SAFETY TESTS PASSED!\n");
    return 0;
}
