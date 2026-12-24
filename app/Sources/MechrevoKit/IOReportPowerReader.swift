import Foundation

/// Instantaneous CPU power derived from Intel RAPL energy counters exposed by
/// IOReport (`pmtelemetry_cpu` / `msr`). Works without root privileges on
/// Intel / Core Ultra Hackintoshes; no kext or helper tool required.
public struct LivePower: Equatable, Sendable {
    /// Whole-package (PKG) power in watts.
    public var packageWatts: Double?
    /// IA cores (PP0) power in watts.
    public var coreWatts: Double?

    public init(packageWatts: Double? = nil, coreWatts: Double? = nil) {
        self.packageWatts = packageWatts
        self.coreWatts = coreWatts
    }
}

/// Stateful IOReport subscription: energy is a monotonic counter, so power is
/// computed as `(energy_now - energy_prev) / elapsed / energy_unit`.
/// Call from a single serial background queue (e.g. `SystemTelemetryReader`).
public final class IOReportPowerReader: @unchecked Sendable {
    private typealias CopyInGroupFn = @convention(c)
        (CFString?, CFString?, UInt64, UInt64, UInt64) -> CFDictionary?
    private typealias CreateSubFn = @convention(c)
        (CFDictionary?, CFDictionary?,
         UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>?, UInt64, CFTypeRef?) -> CFTypeRef?
    private typealias CreateSamplesFn = @convention(c)
        (CFTypeRef?, CFDictionary?, CFTypeRef?) -> CFDictionary?
    private typealias CreateDeltaFn = @convention(c)
        (CFDictionary?, CFDictionary?, CFTypeRef?) -> CFDictionary?
    private typealias SimpleIntFn = @convention(c) (CFDictionary?, Int32) -> Int64

    private var copyInGroup: CopyInGroupFn?
    private var createSubscription: CreateSubFn?
    private var createSamples: CreateSamplesFn?
    private var createDelta: CreateDeltaFn?
    private var simpleInt: SimpleIntFn?
    private var subscription: CFTypeRef?
    private var subscribedChannels: CFDictionary?
    private var previousSample: CFDictionary?
    private var previousTime: TimeInterval = 0

    public init() {
        guard let handle = dlopen("/usr/lib/libIOReport.dylib", RTLD_NOW) else { return }
        guard let pCopy = dlsym(handle, "IOReportCopyChannelsInGroup"),
              let pSub = dlsym(handle, "IOReportCreateSubscription"),
              let pSamples = dlsym(handle, "IOReportCreateSamples"),
              let pDelta = dlsym(handle, "IOReportCreateSamplesDelta"),
              let pSimple = dlsym(handle, "IOReportSimpleGetIntegerValue") else { return }
        copyInGroup = unsafeBitCast(pCopy, to: CopyInGroupFn.self)
        createSubscription = unsafeBitCast(pSub, to: CreateSubFn.self)
        createSamples = unsafeBitCast(pSamples, to: CreateSamplesFn.self)
        createDelta = unsafeBitCast(pDelta, to: CreateDeltaFn.self)
        simpleInt = unsafeBitCast(pSimple, to: SimpleIntFn.self)

        guard let channels = copyInGroup?("pmtelemetry_cpu" as CFString,
                                          "msr" as CFString, 0, 0, 0) else { return }
        var subbed: Unmanaged<CFMutableDictionary>?
        guard let sub = createSubscription?(nil, channels, &subbed, 0, nil),
              let subscribed = subbed?.takeRetainedValue() else { return }
        subscription = sub
        subscribedChannels = subscribed
        previousSample = createSamples?(sub, subscribed, nil)
        previousTime = ProcessInfo.processInfo.systemUptime
    }

    public func sample() -> LivePower {
        guard let sub = subscription,
              let channels = subscribedChannels,
              let createSamples,
              let createDelta,
              let simpleInt else { return LivePower() }
        guard let current = createSamples(sub, channels, nil) else { return LivePower() }
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = now - previousTime
        defer {
            previousSample = current
            previousTime = now
        }
        guard let previous = previousSample,
              elapsed >= 0.15, elapsed <= 30,
              let delta = createDelta(previous, current, nil) else { return LivePower() }

        let items = (delta as? [String: Any])?["IOReportChannels"] as? [[String: Any]] ?? []
        var pkgEnergy: Int64 = 0
        var coreEnergy: Int64 = 0
        for item in items {
            guard let name = (item["LegendChannel"] as? [Any])?.last as? String else { continue }
            switch name {
            case "MSR_IA32_PKG_ENERGY_STATUS":  pkgEnergy = simpleInt(item as CFDictionary, 0)
            case "MSR_IA32_PP0_ENERGY_STATUS":  coreEnergy = simpleInt(item as CFDictionary, 0)
            default: break
            }
        }
        // Intel RAPL default energy unit: 1 / 2^16 J per counter LSB.
        let scale = 1.0 / (65536.0 * elapsed)
        return LivePower(
            packageWatts: pkgEnergy > 0 ? Double(pkgEnergy) * scale : nil,
            coreWatts: coreEnergy > 0 ? Double(coreEnergy) * scale : nil
        )
    }
}
