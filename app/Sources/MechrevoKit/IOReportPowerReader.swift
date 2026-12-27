import Foundation

/// Instantaneous power derived from Intel RAPL energy counters exposed by
/// IOReport (`pmtelemetry_cpu` / `msr`). Works without root privileges on
/// Intel / Core Ultra Hackintoshes; no kext or helper tool required.
public struct LivePower: Equatable, Sendable {
    /// Where `wholeWatts` comes from.
    public enum Source: String, Equatable, Sendable {
        /// No reading yet.
        case unavailable
        /// Battery discharge power (`Voltage × −Amperage`): measured whole-machine DC draw.
        case battery
        /// RAPL `PKG` + platform baseline — this platform exposes no PSYS channel.
        case estimated
    }

    /// Whole-machine power in watts.
    public var wholeWatts: Double?
    /// RAPL `PKG` (CPU package: cores + uncore + iGPU) in watts.
    public var packageWatts: Double?
    /// RAPL `PP0` (IA cores only) in watts.
    public var coreWatts: Double?
    /// Provenance of `wholeWatts`.
    public var source: Source

    public init(wholeWatts: Double? = nil, packageWatts: Double? = nil,
                coreWatts: Double? = nil, source: Source = .unavailable) {
        self.wholeWatts = wholeWatts
        self.packageWatts = packageWatts
        self.coreWatts = coreWatts
        self.source = source
    }

    /// Non-CPU, non-panel platform load not covered by RAPL (RAM, SSD, fans,
    /// VRM losses, wireless) in watts. The panel is estimated separately from
    /// brightness so it is not counted twice or omitted at high brightness.
    public static var platformBaselineWatts: Double { PlatformBaseline.read() ?? 3.0 }

    /// Combines a RAPL sample with battery telemetry into whole-machine power.
    /// - On battery (discharging): `Voltage × |Amperage|` is the measured
    ///   whole-machine DC draw, used as-is.
    /// - Otherwise (AC / charging / full): IOReport on this platform only
    ///   exposes PKG / PP0 / PP1 / DDR (no PSYS), so whole = RAPL PKG +
    ///   panel estimate + `platformBaselineWatts`, flagged `.estimated`.
    public static func compose(packageWatts: Double?, coreWatts: Double?,
                               battery: BatteryInfo?,
                               displayWatts: Double = 0) -> LivePower {
        var result = LivePower(packageWatts: packageWatts, coreWatts: coreWatts)
        if let b = battery, let v = b.voltageMV, let a = b.amperageMA, v > 0, a < -50 {
            let batteryWatts = Double(v) * Double(-a) / 1_000_000.0
            // Ignore a discharge reading below the CPU package alone (stale/zeroed gauge).
            if batteryWatts >= 1.0, batteryWatts >= (packageWatts ?? 0) {
                result.wholeWatts = batteryWatts
                result.source = .battery
                return result
            }
        }
        if let pkg = packageWatts {
            let floorW = pkg + displayWatts
            var total = floorW + platformBaselineWatts
            // Physical bound: adapter input cannot exceed its negotiated PD cap,
            // and part of that cap goes into charging the battery.
            if let b = battery, let cap = b.adapterWatts, cap > 0, let chargeW = b.watts, chargeW > 0 {
                total = min(total, max(floorW, Double(cap) - chargeW))
            }
            result.wholeWatts = total
            result.source = .estimated
        }
        return result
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

    /// Raw RAPL sample: `packageWatts` (PKG) and `coreWatts` (PP0) only;
    /// `wholeWatts` is filled in by `LivePower.compose(...)`.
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
