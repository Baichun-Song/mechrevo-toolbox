// Real Intel RAPL package energy on Core Ultra / Arrow Lake Hackintoshes, read
// from IOReport's `pmtelemetry_cpu/msr` group (no root or helper required).
// Used ahead of the load/PL1 estimate whenever the MSR energy counter is live.
import Foundation

public final class IntelRaplSource {
    private typealias CopyInGroupFn = @convention(c)
        (CFString?, CFString?, UInt64, UInt64, UInt64) -> CFDictionary?
    private typealias CreateSubFn = @convention(c)
        (CFDictionary?, CFDictionary?,
         UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>?, UInt64, CFTypeRef?) -> CFTypeRef?
    private typealias CreateSamplesFn = @convention(c) (CFTypeRef?, CFDictionary?, CFTypeRef?) -> CFDictionary?
    private typealias CreateDeltaFn = @convention(c) (CFDictionary?, CFDictionary?, CFTypeRef?) -> CFDictionary?
    private typealias SimpleIntFn = @convention(c) (CFDictionary?, Int32) -> Int64

    private var subscription: CFTypeRef?
    private var subscribedChannels: CFDictionary?
    private var previousSample: CFDictionary?
    private var previousTime: TimeInterval = 0
    public private(set) var available = false

    public init() {
        guard let h = dlopen("/usr/lib/libIOReport.dylib", RTLD_NOW),
              let pCopy = dlsym(h, "IOReportCopyChannelsInGroup"),
              let pSub = dlsym(h, "IOReportCreateSubscription"),
              let pSamples = dlsym(h, "IOReportCreateSamples"),
              let pDelta = dlsym(h, "IOReportCreateSamplesDelta"),
              let pSimple = dlsym(h, "IOReportSimpleGetIntegerValue") else { return }
        let copy = unsafeBitCast(pCopy, to: CopyInGroupFn.self)
        let createSub = unsafeBitCast(pSub, to: CreateSubFn.self)
        let createSamples = unsafeBitCast(pSamples, to: CreateSamplesFn.self)
        self.createSamples = createSamples
        self.createDelta = unsafeBitCast(pDelta, to: CreateDeltaFn.self)
        self.simpleInt = unsafeBitCast(pSimple, to: SimpleIntFn.self)

        guard let channels = copy("pmtelemetry_cpu" as CFString, "msr" as CFString, 0, 0, 0) else { return }
        var subbed: Unmanaged<CFMutableDictionary>?
        guard let sub = createSub(nil, channels, &subbed, 0, nil),
              let subscribed = subbed?.takeRetainedValue() else { return }
        subscription = sub
        subscribedChannels = subscribed
        previousSample = createSamples(sub, subscribed, nil)
        previousTime = ProcessInfo.processInfo.systemUptime
        available = true
    }

    private var createSamples: CreateSamplesFn? = nil
    private var createDelta: CreateDeltaFn? = nil
    private var simpleInt: SimpleIntFn? = nil

    /// Returns (packageW, coreW) from the RAPL energy counters, or nil until a valid delta.
    public func sample() -> (package: Double, core: Double)? {
        guard available, let sub = subscription, let channels = subscribedChannels,
              let createSamples, let createDelta, let simpleInt else { return nil }
        guard let current = createSamples(sub, channels, nil) else { return nil }
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = now - previousTime
        defer { previousSample = current; previousTime = now }
        guard let previous = previousSample, elapsed >= 0.15, elapsed <= 30,
              let delta = createDelta(previous, current, nil) else { return nil }
        let items = (delta as? [String: Any])?["IOReportChannels"] as? [[String: Any]] ?? []
        var pkgCounter: Int64 = 0
        var coreCounter: Int64 = 0
        for item in items {
            guard let name = (item["LegendChannel"] as? [Any])?.last as? String else { continue }
            switch name {
            case "MSR_IA32_PKG_ENERGY_STATUS": pkgCounter = simpleInt(item as CFDictionary, 0)
            case "MSR_IA32_PP0_ENERGY_STATUS": coreCounter = simpleInt(item as CFDictionary, 0)
            default: break
            }
        }
        guard pkgCounter > 0 else { return nil }
        // Intel RAPL energy unit: 1 / 2^16 J per counter LSB.
        let scale = 1.0 / (65536.0 * elapsed)
        let pkg = Double(pkgCounter) * scale
        let core = Double(coreCounter) * scale
        guard pkg.isFinite, pkg >= 0, pkg <= 400 else { return nil }
        return (pkg, core >= 0 && core <= pkg * 1.05 ? core : pkg)
    }
}
