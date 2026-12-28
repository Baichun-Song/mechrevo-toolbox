// Measured-data strip and estimate-basis strip shown around the power-flow diagram.
// Everything here reads the snapshot as-is: no new arithmetic except unit formatting.
import SwiftUI
import ClearPowerCore

/// One compact readout: tiny caption above a value, with a status dot.
struct MeterTile: View {
    let title: String
    let value: String
    let tint: Color
    var sub: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Circle().fill(tint).frame(width: 5, height: 5)
                Text(title).font(.system(size: 8.5)).foregroundColor(.secondary).lineLimit(1)
            }
            Text(value).font(.system(size: 11, weight: .semibold).monospacedDigit()).lineLimit(1)
                .minimumScaleFactor(0.8)
            if let s = sub {
                Text(s).font(.system(size: 8)).foregroundColor(.secondary).lineLimit(1)
            }
        }
        .padding(.horizontal, 7).padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 7).fill(tint.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(tint.opacity(0.30), lineWidth: 0.8))
    }
}

/// Small capsule used for the estimate-basis chips.
struct BasisChip: View {
    let text: String
    let tint: Color
    var body: some View {
        Text(text)
            .font(.system(size: 9, weight: .medium).monospacedDigit())
            .foregroundColor(.primary.opacity(0.82))
            .lineLimit(1)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(Capsule().fill(tint.opacity(0.11)))
            .overlay(Capsule().stroke(tint.opacity(0.24), lineWidth: 0.7))
    }
}

/// Snapshot helpers shared by the two strips.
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
    static func displayDigits(_ w: Double) -> Int { w >= 100 ? 0 : 1 }
}

/// Live battery / adapter readings, placed right under the flow diagram.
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
                Text(I18n.t("liveReadings")).font(.system(size: 9, weight: .semibold)).foregroundColor(.secondary)
                Text("· " + I18n.t(s.b("on_ac") ? "liveOnAc" : "liveOnBattery"))
                    .font(.system(size: 9)).foregroundColor(s.b("on_ac") ? SankeyPalette.adapter.color() : SankeyPalette.battery.color())
                Spacer(minLength: 0)
                if s.b("on_ac"), rated > 0 {
                    Text(I18n.t("liveRated", ["w": fmtW(rated)])).font(.system(size: 8.5)).foregroundColor(.secondary)
                }
            }
            HStack(spacing: 4) {
                MeterTile(title: I18n.t("liveCharge"),
                          value: "\(s.i("bat_pct", 0))% · \(I18n.t(LiveMeter.statusKey(status)))",
                          tint: stColor)
                if v > 0 {
                    MeterTile(title: I18n.t("liveBatV"), value: String(format: "%.3f V", v), tint: SankeyPalette.battery.color())
                }
                if a > -100 {
                    MeterTile(title: I18n.t("liveBatA"), value: abs(a) < 0.005 ? "0.00 A" : String(format: "%+.2f A", a), tint: SankeyPalette.battery.color(),
                              sub: abs(a) > 0.0005 ? I18n.t(a < 0 ? "stDischarging" : "stCharging") : nil)
                }
                MeterTile(title: I18n.t("liveBatW"),
                          value: abs(batW) < 0.005 ? "0.0 W" : LiveMeter.signed(batW),
                          tint: batW > 0.005 ? Color(red: 0.22, green: 0.66, blue: 0.42) : (batW < -0.005 ? Color(red: 0.88, green: 0.52, blue: 0.20) : SankeyPalette.battery.color()))
            }
        }
    }
}

/// What each derived number is based on: RAPL, calibration table, platform baseline, PD balance.
struct EstimateBasisStrip: View {
    let s: [String: Any]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: "info.circle")
                    .font(.system(size: 8.5, weight: .medium))
                    .foregroundColor(SankeyPalette.adapter.color().opacity(0.85))
                Text(I18n.t("estHow"))
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(.secondary)
            }
            FlowChips(chips: chips(), tint: SankeyPalette.adapter.color())
        }
        .padding(EdgeInsets(top: 7, leading: 9, bottom: 7, trailing: 9))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(white: 0.5, opacity: 0.08)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(white: 0.5, opacity: 0.07), lineWidth: 0.5))
    }

    private func chips() -> [String] {
        var out: [String] = []
        let cpuW = s.d("cpu_w", -1), dispW = s.d("display_w", -1), base = s.d("platform_w", -1)
        if cpuW >= 0 {
            out.append(I18n.t(s.s("cpu_source") == "rapl" ? "estCpuRapl" : "estCpuEst",
                              ["w": fmtW(cpuW)]))
        }
        if dispW >= 0 {
            let src = s.s("display_source")
            let key = src == "calibration" ? "estDispCal" : (src == "smc" ? "estDispSmc" : "estDispEst")
            out.append(I18n.t(key, ["w": fmtW(dispW)]))
        }
        if s.b("on_ac") {
            if base >= 0 { out.append(I18n.t("estBase", ["w": fmtW(base)])) }
        } else if s.s("sys_source") == "battery" {
            out.append(I18n.t("estSysBat", ["w": fmtW(max(s.d("sys_w", 0), 0))]))
        }
        if s.b("on_ac"), s.s("adapter_input_source") == "balance-estimate", s.d("adapter_w", 0) > 0 {
            let rated = s.d("adapter_max_w", 0)
            if rated > 0 { out.append(I18n.t("estBal", ["w": fmtW(rated)])) }
        }
        return out
    }
}

/// Minimal wrapping stack for chips (no Layout dependency, works on macOS 13+).
struct FlowChips: View {
    let chips: [String]
    let tint: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Pair chips two per row; long labels stay legible and nothing ellipsizes.
            let rows = stride(from: 0, to: chips.count, by: 2).map { Array(chips[$0..<min($0 + 2, chips.count)]) }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 4) {
                    ForEach(Array(row.enumerated()), id: \.offset) { _, c in BasisChip(text: c, tint: tint) }
                    Spacer(minLength: 0)
                }
            }
        }
    }
}
