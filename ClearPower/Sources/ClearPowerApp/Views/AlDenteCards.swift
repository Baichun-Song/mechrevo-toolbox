// AlDente-style popover pieces: big green charge bar with a draggable limit knob,
// "What's going on?" note, horizontal power-flow bars, and a battery info card.
import SwiftUI
import ClearPowerCore

// MARK: - Charge bar

struct ChargeBarView: View {
    let pct: Int
    let limit: Int
    let status: String
    let onAc: Bool
    let enabled: Bool
    var onCommit: (Int) -> Void
    @ViewState private var dragLimit: Int? = nil
    @ViewState private var pending: DispatchWorkItem? = nil

    private let knobW: CGFloat = 6
    private let knobH: CGFloat = 24
    private let lo = 40.0, hi = 100.0

    var body: some View {
        let shown = dragLimit ?? limit
        GeometryReader { geo in
            let w = geo.size.width
            let h: CGFloat = 30
            let fillW = max(h, w * CGFloat(min(max(pct, 0), 100)) / 100)
            let frac = CGFloat((Double(shown) - lo) / (hi - lo))
            let knobX = min(w - knobW, max(0, w * frac - knobW / 2))
            ZStack(alignment: .leading) {
                Capsule().fill(Color(white: 0.5, opacity: 0.22))
                Capsule()
                    .fill(LinearGradient(colors: [Color(red: 0.30, green: 0.84, blue: 0.44), Color(red: 0.15, green: 0.66, blue: 0.31)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: fillW, height: h)
                Text("\(pct)%")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                    .shadow(color: .black.opacity(0.25), radius: 1, x: 0, y: 0.5)
                    .padding(.leading, 14)
                HStack(spacing: 5) {
                    if onAc {
                        Image(systemName: "powerplug.fill")
                        Image(systemName: status == "Charging" ? "bolt.fill" : "bolt.slash.fill")
                    } else {
                        Image(systemName: status == "Discharging" ? "minus" : "battery.50")
                    }
                }
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(.white.opacity(0.92))
                .frame(maxWidth: .infinity)
                // Limit marker: dashed line and white knob.
                Rectangle()
                    .fill(Color.white.opacity(0.85))
                    .frame(width: 1.2, height: h - 10)
                    .overlay(Rectangle().stroke(Color.white.opacity(0.85), style: StrokeStyle(lineWidth: 1.2, dash: [2, 2])).frame(width: 1, height: h - 10))
                    .offset(x: knobX + knobW / 2 - 0.5)
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.white)
                    .frame(width: knobW, height: knobH)
                    .shadow(color: .black.opacity(0.25), radius: 1.5, x: 0, y: 1)
                    .offset(x: knobX)
            }
            .frame(height: h)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        guard enabled else { return }
                        let v = Int((lo + Double(min(1, max(0, g.location.x / w))) * (hi - lo)).rounded())
                        let clamped = min(100, max(40, v))
                        if clamped != shown { dragLimit = clamped; schedule(clamped) }
                    }
                    .onEnded { _ in
                        guard enabled else { return }
                        if let v = dragLimit { commit(v) }
                    }
            )
        }
        .frame(height: 30)
        .opacity(enabled ? 1 : 0.55)
    }

    private func schedule(_ v: Int) {
        pending?.cancel()
        let t = DispatchWorkItem { onCommit(v) }
        pending = t
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: t)
    }

    private func commit(_ v: Int) {
        pending?.cancel(); pending = nil
        dragLimit = nil
        onCommit(v)
    }
}

// MARK: - "What's going on?" note

struct StatusNoteCard: View {
    let s: [String: Any]
    let limit: Int
    let mode: String
    let runtime: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(I18n.t("aldWhat")).font(.system(size: 13, weight: .bold))
                Spacer()
                HStack(spacing: 8) {
                    Image(systemName: s.b("on_ac") ? "powerplug.fill" : "battery.75percent")
                        .foregroundColor(s.b("on_ac") ? Color(red: 0.85, green: 0.72, blue: 0.35) : .secondary)
                    Image(systemName: s.i("bat_pct", 0) >= limit && limit < 100 ? "bolt.slash.fill" : (s.s("bat_status") == "Charging" ? "bolt.fill" : "bolt.badge.checkmark"))
                        .foregroundColor(s.s("bat_status") == "Charging" ? Color(red: 0.30, green: 0.80, blue: 0.45) : .secondary)
                    Image(systemName: "battery.75percent").foregroundColor(.secondary)
                }
                .font(.system(size: 12))
            }
            Text(message)
                .font(.system(size: 12))
                .foregroundColor(.primary.opacity(0.88))
                .fixedSize(horizontal: false, vertical: true)
                .lineSpacing(2)
        }
        .padding(EdgeInsets(top: 11, leading: 14, bottom: 11, trailing: 14))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(white: 0.5, opacity: 0.12)))
    }

    private var message: String {
        let pct = s.i("bat_pct", 0)
        let st = s.s("bat_status")
        if s.s("calib_state") == "running" { return I18n.t("calibrating", ["p": Int((s.d("calib_progress", 0) * 100).rounded())]) }
        if mode == "discharge" { return I18n.t("aldNoteDischarge") }
        if st == "Discharging" || !s.b("on_ac") {
            return I18n.t("aldNoteOnBattery", ["t": runtime])
        }
        if st == "Charging" {
            return I18n.t("aldNoteCharging", ["n": limit])
        }
        if limit < 100 && pct >= limit - 1 {
            return I18n.t("aldNoteAtLimit", ["r": max(40, limit - 5)])
        }
        if pct >= 100 || st == "Full" {
            return I18n.t("aldNoteFull")
        }
        return I18n.t("aldNoteIdle")
    }
}

// MARK: - Power-flow bars

struct FlowBarsCard: View {
    let s: [String: Any]

    var body: some View {
        let onAc = s.b("on_ac")
        let adapterW = max(s.d("adapter_w", 0), 0)
        let rated = s.d("adapter_max_w", 0)
        let batW = s.d("bat_w", 0)
        let sysW = max(s.d("sys_w", 0), 0)
        HStack(spacing: 6) {
            // Source tile: adapter rating when plugged in, battery otherwise.
            VStack(spacing: 4) {
                Image(systemName: onAc ? "powerplug.fill" : "battery.75percent")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(onAc ? Color(red: 0.90, green: 0.74, blue: 0.30) : Color(red: 0.30, green: 0.80, blue: 0.45))
                Text(onAc ? fmtW(rated, digits: 0) : "\(s.i("bat_pct", 0))%")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
            }
            .frame(width: 54, height: 78)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.5, opacity: 0.12)))

            VStack(spacing: 8) {
                flowRow(value: onAc ? fmtW(adapterW) : fmtW(sysW),
                        approx: onAc && s.s("adapter_input_source") == "balance-estimate",
                        frac: onAc ? frac(adapterW, rated > 0 ? rated : max(adapterW, sysW)) : 1,
                        tint: onAc ? Color(red: 0.95, green: 0.78, blue: 0.28) : Color(red: 0.30, green: 0.80, blue: 0.45),
                        icon: "laptopcomputer")
                flowRow(value: abs(batW) < 0.05 ? "0.0 W" : String(format: "%+.2f W", batW),
                        approx: false,
                        frac: frac(abs(batW), max(adapterW, sysW, abs(batW))),
                        tint: batW > 0.05 ? Color(red: 0.30, green: 0.80, blue: 0.45)
                            : (batW < -0.05 ? Color(red: 0.92, green: 0.58, blue: 0.22) : Color(white: 0.55)),
                        icon: "battery.75percent")
            }
        }
    }

    private func frac(_ w: Double, _ hi: Double) -> Double {
        guard hi > 0.1 else { return 0 }
        return min(1, max(0.03, w / hi))
    }

    private func flowRow(value: String, approx: Bool, frac: Double, tint: Color, icon: String) -> some View {
        HStack(spacing: 6) {
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.5, opacity: 0.14))
                    RoundedRectangle(cornerRadius: 12)
                        .fill(LinearGradient(colors: [tint.opacity(0.85), tint.opacity(0.35), tint.opacity(0.12)],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(24, w * CGFloat(frac)))
                    Text((approx ? "≈ " : "") + value)
                        .font(.system(size: 13, weight: .bold).monospacedDigit())
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 34)
            RoundedRectangle(cornerRadius: 10).fill(Color(white: 0.5, opacity: 0.12))
                .frame(width: 40, height: 34)
                .overlay(Image(systemName: icon).font(.system(size: 12, weight: .medium)).foregroundColor(.secondary))
        }
    }
}

// MARK: - Battery info card

struct BatteryInfoCard: View {
    let s: [String: Any]
    let limit: Int

    var body: some View {
        VStack(spacing: 0) {
            row(icon: "battery.100percent", title: I18n.t("aldCapacity"),
                value: capacityText, trailing: "\(s.i("bat_pct", 0)) %")
            row(icon: "arrow.triangle.2.circlepath", title: I18n.t("aldCycles"),
                value: "\(s.i("cycle_count", 0))", trailing: nil)
            Divider().padding(.vertical, 3).opacity(0.5)
            row(icon: "thermometer.medium", title: I18n.t("aldBatTemp"),
                value: s.d("temp_bat") >= 0 ? String(format: "%.1f°C", s.d("temp_bat")) : "—", trailing: nil)
            row(icon: "clock", title: I18n.t("aldFullTime"),
                value: timeToFull, trailing: nil)
            row(icon: "bolt.fill", title: I18n.t("aldPower"),
                value: fmtW(s.d("sys_w", 0)), trailing: nil)
        }
        .padding(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(white: 0.5, opacity: 0.12)))
    }

    private var capacityText: String {
        let mah = s.d("bat_full_mah", -1)
        if mah > 0 { return "\(Int(mah.rounded())) mAh" }
        let full = s.d("bat_full_wh", -1)
        return full > 0 ? String(format: "%.1f Wh", full) : "—"
    }

    private var timeToFull: String {
        let st = s.s("bat_status")
        if st == "Charging" {
            let m = s.d("eta_min_30", -1)
            if m > 0 { return I18n.fmtDuration(minutes: m) }
            let m2 = s.d("eta_min_10", -1)
            if m2 > 0 { return I18n.fmtDuration(minutes: m2) }
            return I18n.t("estimating")
        }
        if s.b("on_ac") && limit < 100 && s.i("bat_pct", 0) >= limit - 1 { return I18n.t("aldAtLimit") }
        if st == "Full" || s.i("bat_pct", 0) >= 100 { return I18n.t("aldFull") }
        return "—"
    }

    private func row(icon: String, title: String, value: String, trailing: String?) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 11)).foregroundColor(.secondary).frame(width: 16)
            Text(title).font(.system(size: 12)).foregroundColor(.primary.opacity(0.88))
            Spacer(minLength: 8)
            Text(value).font(.system(size: 13, weight: .semibold).monospacedDigit())
            if let t = trailing {
                Text(t).font(.system(size: 13, weight: .semibold).monospacedDigit()).frame(width: 44, alignment: .trailing)
            }
        }
        .padding(.vertical, 5)
    }
}
