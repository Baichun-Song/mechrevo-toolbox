// Measured battery/adapter readouts and estimate-basis chips shown beside the
// power-flow diagram. Port of ClearPower's SankeyMeters.swift (same wording, L() keys).
import SwiftUI
import MechrevoKit

/// One compact readout: tiny caption above a value, with a status dot.
struct FlowMeterTile: View {
    let title: String
    let value: String
    let tint: Color
    var sub: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Circle().fill(tint).frame(width: 5, height: 5)
                Text(title).font(.system(size: 8.5)).foregroundStyle(.secondary).lineLimit(1)
            }
            Text(value).font(.system(size: 11, weight: .semibold).monospacedDigit()).lineLimit(1)
                .minimumScaleFactor(0.8)
            if let s = sub {
                Text(s).font(.system(size: 8)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.horizontal, 7).padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 7).fill(tint.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(tint.opacity(0.30), lineWidth: 0.8))
    }
}

struct FlowBasisChip: View {
    let text: String
    let tint: Color
    var body: some View {
        Text(text)
            .font(.system(size: 9).monospacedDigit())
            .foregroundStyle(.primary.opacity(0.85))
            .lineLimit(1)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill(tint.opacity(0.14)))
            .overlay(Capsule().stroke(tint.opacity(0.32), lineWidth: 0.8))
    }
}

enum LiveMeter {
    static func signed(_ w: Double, digits: Int = 2) -> String {
        if !w.isFinite { return "–" }
        if abs(w) < 0.005 { return "0.00 W" }
        return String(format: "%+.\(digits)f W", w)
    }
    static func statusKey(_ st: String) -> String {
        switch st {
        case "Full": return "stFull"
        case "Charging": return "stCharging"
        case "Discharging": return "stDischarging"
        default: return "stIdle"
        }
    }
    static func statusColor(_ st: String) -> Color {
        switch st {
        case "Charging": return Color(red: 0.22, green: 0.66, blue: 0.42)
        case "Discharging": return Color(red: 0.88, green: 0.52, blue: 0.20)
        default: return Color(red: 0.42, green: 0.62, blue: 0.90)
        }
    }
}

struct LiveReadingsStrip: View {
    let s: [String: Any]

    var body: some View {
        let batW = s.d("bat_w", 0)
        let status = s.s("bat_status", "")
        let v = s.d("bat_v", -1000)
        let a = s.d("bat_a", -1000)
        let rated = s.d("adapter_max_w", 0)
        let stColor = LiveMeter.statusColor(status)
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(L("liveReadings")).font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
                Text("· " + L(s.b("on_ac") ? "liveOnAc" : "liveOnBattery"))
                    .font(.system(size: 9))
                    .foregroundStyle((s.b("on_ac") ? SankeyPalette.adapter : SankeyPalette.battery).color())
                Spacer(minLength: 0)
                if s.b("on_ac"), rated > 0 {
                    Text(L("liveRated", fmtW(rated))).font(.system(size: 8.5)).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 4) {
                FlowMeterTile(title: L("liveCharge"),
                              value: "\(s.d("bat_pct", -1) >= 0 ? Int(s.d("bat_pct", 0).rounded()) : 0)% · \(L(LiveMeter.statusKey(status)))",
                              tint: stColor)
                if v > 0 {
                    FlowMeterTile(title: L("liveBatV"), value: String(format: "%.3f V", v), tint: SankeyPalette.battery.color())
                }
                if a > -100 {
                    FlowMeterTile(title: L("liveBatA"), value: abs(a) < 0.005 ? "0.00 A" : String(format: "%+.2f A", a), tint: SankeyPalette.battery.color(),
                                  sub: abs(a) > 0.0005 ? L(a < 0 ? "stDischarging" : "stCharging") : nil)
                }
                FlowMeterTile(title: L("liveBatW"),
                              value: abs(batW) < 0.005 ? "0.0 W" : LiveMeter.signed(batW),
                              tint: batW > 0.005 ? Color(red: 0.22, green: 0.66, blue: 0.42)
                                   : (batW < -0.005 ? Color(red: 0.88, green: 0.52, blue: 0.20) : SankeyPalette.battery.color()))
            }
        }
    }
}

struct EstimateBasisStrip: View {
    let s: [String: Any]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L("estHow")).font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
            let chips = basisChips()
            VStack(alignment: .leading, spacing: 3) {
                let rows = stride(from: 0, to: chips.count, by: 2).map { Array(chips[$0..<min($0 + 2, chips.count)]) }
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 3) {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, c in FlowBasisChip(text: c, tint: SankeyPalette.adapter.color()) }
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }

    private func basisChips() -> [String] {
        var out: [String] = []
        let cpuW = s.d("cpu_w", -1), dispW = s.d("display_w", -1), base = s.d("platform_w", -1)
        if cpuW >= 0 {
            out.append(L(s.s("cpu_source") == "rapl" ? "estCpuRapl" : "estCpuEst", fmtW(cpuW)))
        }
        if dispW >= 0 {
            let src = s.s("display_source")
            let key = src == "calibration" ? "estDispCal" : (src == "smc" ? "estDispSmc" : "estDispEst")
            out.append(L(key, fmtW(dispW)))
        }
        if s.b("on_ac") {
            if base >= 0 { out.append(L("estBase", fmtW(base))) }
        } else if s.s("sys_source") == "battery" {
            out.append(L("estSysBat", fmtW(max(s.d("sys_w", 0), 0))))
        }
        if s.b("on_ac"), s.s("adapter_input_source") == "balance-estimate", s.d("adapter_w", 0) > 0 {
            let rated = s.d("adapter_max_w", 0)
            if rated > 0 { out.append(L("estBal", fmtW(rated))) }
        }
        return out
    }
}
