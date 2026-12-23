import Foundation
import IOKit

/// Driver capabilities returned by MechrevoEC.kext selector 4.
public struct DriverCapabilities: OptionSet, Sendable {
    public let rawValue: UInt64
    public init(rawValue: UInt64) { self.rawValue = rawValue }

    public static let inou      = DriverCapabilities(rawValue: 1 << 0)
    public static let wmiMgmt   = DriverCapabilities(rawValue: 1 << 1)
    public static let wmiEvent  = DriverCapabilities(rawValue: 1 << 2)

    public var summary: String {
        var parts: [String] = []
        if contains(.inou)     { parts.append("INOU0000") }
        if contains(.wmiMgmt)  { parts.append("WMI-EC") }
        if contains(.wmiEvent) { parts.append("WMI-Events") }
        return parts.isEmpty ? L("None") : parts.joined(separator: " + ")
    }
}

public enum ECError: Error, CustomStringConvertible {
    case driverNotLoaded
    case openFailed(kern_return_t)
    case readFailed(UInt16, kern_return_t)
    case writeFailed(UInt16, UInt8, kern_return_t)
    case batchFailed(String, kern_return_t)
    case unsupported(String)

    public var description: String {
        switch self {
        case .driverNotLoaded:
            return L("MechrevoEC.kext is not loaded (or no INOU0000 / Uniwill WMI ACPI device was found).")
        case .openFailed(let kr):
            return L("Could not open MechrevoEC driver (%@). Your macOS account must be an administrator.", hex32(kr))
        case .readFailed(let addr, let kr):
            if kr == IOErr.badArgument { return L("EC read 0x%@ was refused by the kernel Blast Shield.", hex16(addr)) }
            if kr == IOErr.unsupported { return L("EC read 0x%@ is not supported on this transport.", hex16(addr)) }
            return L("EC read 0x%@ failed (%@).", hex16(addr), hex32(kr))
        case .writeFailed(let addr, let val, let kr):
            if kr == IOErr.badArgument { return L("EC write 0x%@=0x%@ was refused by the kernel Blast Shield.", hex16(addr), hex8(val)) }
            if kr == IOErr.unsupported { return L("EC write 0x%@ is not supported on this transport.", hex16(addr)) }
            return L("EC write 0x%@=0x%@ failed (%@).", hex16(addr), hex8(val), hex32(kr))
        case .batchFailed(let op, let kr):
            return L("EC batch %@ failed (%@).", op, hex32(kr))
        case .unsupported(let what):
            return L("%@ is not supported on this machine.", what)
        }
    }
}

enum IOErr {
    static let badArgument = kern_return_t(bitPattern: 0xE000_02C2)
    static let unsupported = kern_return_t(bitPattern: 0xE000_02C7)
}

func hex8(_ v: UInt8) -> String { String(format: "%02X", v) }
func hex16(_ v: UInt16) -> String { String(format: "%04X", v) }
func hex32<T: BinaryInteger>(_ v: T) -> String { "0x" + String(UInt32(truncatingIfNeeded: v), radix: 16, uppercase: true) }

/// Packed write entry matching `struct MRECWriteEntry` in kext/MechrevoSafety.h.
public struct ECWriteEntry: Sendable {
    public var addr: UInt16
    public var value: UInt8
    public var reserved: UInt8 = 0

    public init(_ addr: UInt16, _ value: UInt8) {
        self.addr = addr
        self.value = value
    }
}

/// Thread-safe IOKit UserClient connection to MechrevoEC.kext.
/// Prefers `local_mechrevo_EC` (INOU0000) and transparently falls back to `local_mechrevo_WMI` (PNP0C14).
public final class ECConnection: @unchecked Sendable {
    private var connect: io_connect_t = 0
    private let lock = NSLock()
    public let serviceClass: String

    // Selectors (must match kext/MechrevoSafety.h)
    private static let selReadEC: UInt32          = 0
    private static let selWriteEC: UInt32         = 1
    private static let selBatchReadEC: UInt32     = 2
    private static let selBatchWriteEC: UInt32    = 3
    private static let selGetCaps: UInt32         = 4
    private static let selEvaluateWMI: UInt32     = 5

    public init() throws {
        var matchedClass = "local_mechrevo_EC"
        var service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("local_mechrevo_EC"))
        if service == 0 {
            matchedClass = "local_mechrevo_WMI"
            service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("local_mechrevo_WMI"))
        }
        guard service != 0 else { throw ECError.driverNotLoaded }
        defer { IOObjectRelease(service) }

        let kr = IOServiceOpen(service, mach_task_self_, 0, &connect)
        guard kr == KERN_SUCCESS else { throw ECError.openFailed(kr) }
        self.serviceClass = matchedClass
    }

    deinit {
        if connect != 0 { IOServiceClose(connect) }
    }

    public func readCapabilities() -> (caps: DriverCapabilities, versionString: String) {
        lock.lock(); defer { lock.unlock() }
        var out: [UInt64] = [0, 0]
        var count: UInt32 = 2
        let kr = IOConnectCallScalarMethod(connect, Self.selGetCaps, nil, 0, &out, &count)
        guard kr == KERN_SUCCESS else { return ([], "unknown") }
        let caps = DriverCapabilities(rawValue: out[0])
        let v = out[1]
        let major = (v >> 16) & 0xFF
        let minor = (v >> 8) & 0xFF
        let patch = v & 0xFF
        return (caps, "\(major).\(minor).\(patch)")
    }

    public func readEC(_ addr: UInt16) throws -> UInt8 {
        lock.lock(); defer { lock.unlock() }
        var input: [UInt64] = [UInt64(addr)]
        var output: UInt64 = 0
        var count: UInt32 = 1
        let kr = IOConnectCallScalarMethod(connect, Self.selReadEC, &input, 1, &output, &count)
        guard kr == KERN_SUCCESS else { throw ECError.readFailed(addr, kr) }
        return UInt8(truncatingIfNeeded: output)
    }

    public func writeEC(_ addr: UInt16, _ value: UInt8) throws {
        lock.lock(); defer { lock.unlock() }
        var input: [UInt64] = [UInt64(addr), UInt64(value)]
        let kr = IOConnectCallScalarMethod(connect, Self.selWriteEC, &input, 2, nil, nil)
        guard kr == KERN_SUCCESS else { throw ECError.writeFailed(addr, value, kr) }
    }

    @discardableResult
    public func modifyEC(_ addr: UInt16, transform: (UInt8) -> UInt8) throws -> UInt8 {
        lock.lock(); defer { lock.unlock() }
        var rIn: [UInt64] = [UInt64(addr)]
        var rOut: UInt64 = 0
        var rCnt: UInt32 = 1
        let rKr = IOConnectCallScalarMethod(connect, Self.selReadEC, &rIn, 1, &rOut, &rCnt)
        guard rKr == KERN_SUCCESS else { throw ECError.readFailed(addr, rKr) }

        let oldVal = UInt8(truncatingIfNeeded: rOut)
        let newVal = transform(oldVal)
        if newVal != oldVal {
            var wIn: [UInt64] = [UInt64(addr), UInt64(newVal)]
            let wKr = IOConnectCallScalarMethod(connect, Self.selWriteEC, &wIn, 2, nil, nil)
            guard wKr == KERN_SUCCESS else { throw ECError.writeFailed(addr, newVal, wKr) }
        }
        return newVal
    }

    public func batchReadEC(_ addrs: [UInt16]) throws -> [UInt8] {
        guard !addrs.isEmpty else { return [] }
        lock.lock(); defer { lock.unlock() }
        var results: [UInt8] = []
        results.reserveCapacity(addrs.count)

        let chunkSize = 64
        for start in stride(from: 0, to: addrs.count, by: chunkSize) {
            let slice = Array(addrs[start..<min(start + chunkSize, addrs.count)])
            var outBuf = [UInt8](repeating: 0, count: slice.count)
            var outSize = outBuf.count
            let kr = slice.withUnsafeBytes { inPtr in
                outBuf.withUnsafeMutableBytes { outPtr in
                    IOConnectCallStructMethod(
                        connect, Self.selBatchReadEC,
                        inPtr.baseAddress, inPtr.count,
                        outPtr.baseAddress, &outSize
                    )
                }
            }
            guard kr == KERN_SUCCESS else { throw ECError.batchFailed("read", kr) }
            results.append(contentsOf: outBuf.prefix(outSize))
        }
        return results
    }

    public func batchWriteEC(_ entries: [ECWriteEntry]) throws {
        guard !entries.isEmpty else { return }
        lock.lock(); defer { lock.unlock() }

        let chunkSize = 128
        for start in stride(from: 0, to: entries.count, by: chunkSize) {
            let slice = Array(entries[start..<min(start + chunkSize, entries.count)])
            let kr = slice.withUnsafeBytes { inPtr in
                IOConnectCallStructMethod(
                    connect, Self.selBatchWriteEC,
                    inPtr.baseAddress, inPtr.count,
                    nil, nil
                )
            }
            guard kr == KERN_SUCCESS else { throw ECError.batchFailed("write", kr) }
        }
    }

    public func evaluateWMI(func fn: UInt8, arg: UInt32) throws -> UInt32 {
        lock.lock(); defer { lock.unlock() }
        var input: [UInt64] = [UInt64(fn), UInt64(arg)]
        var output: UInt64 = 0
        var count: UInt32 = 1
        let kr = IOConnectCallScalarMethod(connect, Self.selEvaluateWMI, &input, 2, &output, &count)
        guard kr == KERN_SUCCESS else { throw ECError.batchFailed("wmi", kr) }
        return UInt32(truncatingIfNeeded: output)
    }
}

/// Subscribes to hardware WMI hotkey notifications forwarded by local_mechrevo_WMI.
public final class WMIEventListener {
    private static let messageType: UInt32 = 0xE3FF_8061 // iokit_vendor_specific_msg(0x61)

    private var port: IONotificationPortRef?
    private var notification: io_object_t = 0
    private let handler: (UInt32) -> Void

    public init?(handler: @escaping (UInt32) -> Void) {
        self.handler = handler
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("local_mechrevo_WMI"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }

        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return nil }
        self.port = port
        IONotificationPortSetDispatchQueue(port, .main)

        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let kr = IOServiceAddInterestNotification(port, service, kIOGeneralInterest, { refcon, _, type, arg in
            guard let refcon, type == WMIEventListener.messageType else { return }
            let me = Unmanaged<WMIEventListener>.fromOpaque(refcon).takeUnretainedValue()
            me.handler(UInt32(truncatingIfNeeded: Int(bitPattern: arg)))
        }, refcon, &notification)

        guard kr == KERN_SUCCESS else {
            IONotificationPortDestroy(port)
            self.port = nil
            return nil
        }
    }

    deinit {
        if notification != 0 { IOObjectRelease(notification) }
        if let port { IONotificationPortDestroy(port) }
    }
}
