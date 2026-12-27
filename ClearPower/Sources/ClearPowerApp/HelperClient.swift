// Local charge-control adapter. The privileged XPC helper was retired when power
// analytics and charge control moved into MechrevoToolbox; ClearPower now talks to
// MechrevoEC.kext directly (same registers as the toolbox) and keeps this interface
// so the original popover / Sankey UI works unchanged.
import Foundation
import ClearPowerCore
import MacBackend

final class HelperClient {
    private let ec = MechrevoEC.shared
    private(set) var state: [String: Any] = [:]
    var onChange: (() -> Void)?

    var online: Bool { ec != nil }
    var mode: String { state.s("charge_mode", "limit") }
    var limit: Int { state.i("charge_limit", 100) }
    var target: Int { 0 }
    var controlSupported: Bool { ec != nil }
    var dischargeSupported: Bool { false }
    var nativeLimits: Bool { false }
    var supportedLimits: [Int] { Array(40...100) }
    var controlError: String { state.s("control_error") }
    var helperVersion: String { "local-ec" }
    var needsUpdate: Bool { false }

    var snapshotOverlay: [String: Any] {
        var o: [String: Any] = [:]
        for k in ["charge_mode", "charge_limit", "charge_behaviour", "charging_inhibited"] {
            if let v = state[k] { o[k] = v }
        }
        return o
    }

    private func publish() {
        guard let ec = ec else {
            state = ["control_method": "none", "control_supported": false, "charge_limit": 100]
            onChange?()
            return
        }
        let lim = ec.currentLimit() ?? 100
        state = [
            "control_method": "mechrevo",
            "control_supported": true,
            "charge_mode": "limit",
            "charge_limit": lim,
            "charge_behaviour": "auto",
            "charging_inhibited": ec.gateActive,
            "version": "local-ec"
        ]
        onChange?()
    }

    /// Refresh local EC cap; called every engine tick.
    func refresh() {
        let ec = self.ec
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let lim = ec?.currentLimit()
            let gate = ec?.gateActive ?? false
            DispatchQueue.main.async {
                guard let self else { return }
                if self.ec != nil {
                    self.state = [
                        "control_method": "mechrevo",
                        "control_supported": true,
                        "charge_mode": "limit",
                        "charge_limit": lim ?? 100,
                        "charge_behaviour": "auto",
                        "charging_inhibited": gate,
                        "version": "local-ec"
                    ]
                } else {
                    self.state = ["control_method": "none", "control_supported": false, "charge_limit": 100]
                }
                self.onChange?()
            }
        }
    }

    func setChargeLimit(_ pct: Int, completion: @escaping (String?) -> Void) {
        guard let ec = ec else { completion("MechrevoEC not available"); return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                try ec.setChargeLimit(pct, persistWithPulse: true)
                DispatchQueue.main.async {
                    self?.publish()
                    completion(nil)
                }
            } catch {
                DispatchQueue.main.async { completion(String(describing: error)) }
            }
        }
    }

    func startTopUp(completion: @escaping (String?) -> Void) {
        guard let ec = ec else { completion("MechrevoEC not available"); return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                try ec.setChargeLimit(100, persistWithPulse: true)
                DispatchQueue.main.async {
                    self?.publish()
                    completion(nil)
                }
            } catch {
                DispatchQueue.main.async { completion(String(describing: error)) }
            }
        }
    }

    func startDischarge(_ target: Int, completion: @escaping (String?) -> Void) {
        completion("force-discharge is not supported on this EC")
    }

    func cancelSpecial(completion: @escaping (String?) -> Void) { completion(nil) }
    func setPowerMode(_ mode: Int, completion: @escaping (String?) -> Void) {
        completion("power mode is available in MechrevoToolbox")
    }

    func version(completion: @escaping (String?) -> Void) { completion("local-ec") }
}
