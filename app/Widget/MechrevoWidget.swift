import WidgetKit
import SwiftUI

/// Desktop & Notification Center widget for Mechrevo Toolbox (macOS 14+).
/// Built by `build.sh` with `swiftc` alongside `WidgetSnapshot.swift` into
/// `MechrevoToolbox.app/Contents/PlugIns/MechrevoWidget.appex`.
struct Entry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry {
        Entry(date: .now, snapshot: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        let snap = context.isPreview ? (WidgetSnapshot.read() ?? .sample) : WidgetSnapshot.read()
        completion(Entry(date: .now, snapshot: snap))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(
            entries: [Entry(date: .now, snapshot: WidgetSnapshot.read())],
            policy: .after(.now.addingTimeInterval(5 * 60))
        ))
    }
}

extension WidgetSnapshot {
    static var sample: WidgetSnapshot {
        var s = WidgetSnapshot()
        s.performanceMode = "balanced"
        s.fanMode = "curve"
        s.fanBoost = false
        s.chargeLimitPercent = 80
        s.cpuTempC = 54
        s.gpuTempC = 0
        s.cpuFanRPM = 2400
        s.gpuFanRPM = 2350
        s.cpuFanDutyPercent = 35
        return s
    }
}

// MARK: - Display Helpers

private func modeTitle(_ raw: String?) -> LocalizedStringKey {
    switch raw {
    case "office":   return "Office"
    case "balanced": return "Balanced"
    case "turbo":    return "Turbo"
    case "custom":   return "Custom"
    default:         return "Offline"
    }
}

private func modeSymbol(_ raw: String?) -> String {
    switch raw {
    case "office":   return "leaf.fill"
    case "balanced": return "gauge.with.dots.needle.50percent"
    case "turbo":    return "flame.fill"
    case "custom":   return "slider.horizontal.3"
    default:         return "laptopcomputer"
    }
}

private func modeColor(_ raw: String?) -> Color {
    switch raw {
    case "office":   return .green
    case "turbo":    return .orange
    case "custom":   return .purple
    default:         return .blue
    }
}

private func fanModeTitle(_ raw: String?) -> LocalizedStringKey {
    switch raw {
    case "boost":  return "Max Boost"
    case "manual": return "Manual"
    case "curve":  return "Curve"
    default:       return "Auto"
    }
}

// MARK: - Views

struct TempGauge: View {
    let temp: Int?
    var size: CGFloat

    static func color(_ t: Int) -> Color {
        t >= 85 ? .red : t >= 70 ? .orange : .green
    }

    var body: some View {
        let t = temp ?? 0
        let progress = min(max(Double(t - 30) / 70.0, 0), 1)
        ZStack {
            Circle()
                .trim(from: 0, to: 0.75)
                .stroke(.quaternary, style: StrokeStyle(lineWidth: size * 0.09, lineCap: .round))
                .rotationEffect(.degrees(135))
            Circle()
                .trim(from: 0, to: 0.75 * progress)
                .stroke(Self.color(t), style: StrokeStyle(lineWidth: size * 0.09, lineCap: .round))
                .rotationEffect(.degrees(135))
            VStack(spacing: 0) {
                Text(temp.map { "\($0)°" } ?? "—")
                    .font(.system(size: size * 0.30, weight: .semibold, design: .rounded))
                    .minimumScaleFactor(0.6)
                Text(verbatim: "CPU")
                    .font(.system(size: size * 0.12, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .widgetAccentable()
    }
}

struct WidgetRow: View {
    let symbol: String
    let title: LocalizedStringKey
    let value: Text
    var tint: Color = .secondary

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).foregroundStyle(tint).frame(width: 16)
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 4)
            value.fontWeight(.medium)
        }
        .font(.system(size: 12))
        .lineLimit(1)
    }
}

private func fansText(_ s: WidgetSnapshot) -> Text {
    let values = [s.cpuFanRPM, s.gpuFanRPM].compactMap { $0 }
    if values.isEmpty { return Text(verbatim: "—") }
    if values.allSatisfy({ $0 == 0 }) { return Text("FanOff") }
    return Text(verbatim: values.map { $0.formatted(.number.grouping(.automatic)) }.joined(separator: " · ") + " rpm")
}

private func gpuText(_ s: WidgetSnapshot) -> Text {
    if let g = s.gpuTempC, g > 0 { return Text(verbatim: "\(g)°C") }
    return Text("Idle / Off")
}

struct SmallWidgetView: View {
    let s: WidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: modeSymbol(s.performanceMode))
                    .foregroundStyle(modeColor(s.performanceMode))
                Text(modeTitle(s.performanceMode))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 2)
                if s.fanBoost == true {
                    Image(systemName: "wind").foregroundStyle(.red)
                }
            }
            .font(.caption.weight(.semibold))

            HStack {
                Spacer()
                TempGauge(temp: s.cpuTempC, size: 74)
                Spacer()
            }

            Spacer(minLength: 0)

            HStack(spacing: 4) {
                Image(systemName: "fan").foregroundStyle(.secondary)
                Text(verbatim: s.cpuFanRPM.map { $0 == 0 ? "0" : String(format: "%.1fk", Double($0) / 1000.0) } ?? "—")
                Spacer(minLength: 2)
                if let cap = s.chargeLimitPercent, cap < 100 {
                    Image(systemName: "battery.75percent").foregroundStyle(.green)
                    Text(verbatim: "\(cap)%")
                } else {
                    Text(fanModeTitle(s.fanMode)).foregroundStyle(.secondary)
                }
            }
            .font(.caption2.weight(.medium))
            .lineLimit(1)
        }
    }
}

struct MediumWidgetView: View {
    let s: WidgetSnapshot

    var body: some View {
        HStack(spacing: 16) {
            TempGauge(temp: s.cpuTempC, size: 100)
            VStack(alignment: .leading, spacing: 6) {
                Text("Mechrevo Toolbox")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                WidgetRow(
                    symbol: modeSymbol(s.performanceMode),
                    title: "Performance Mode",
                    value: Text(modeTitle(s.performanceMode)),
                    tint: modeColor(s.performanceMode)
                )
                WidgetRow(
                    symbol: s.fanBoost == true ? "wind" : "fan",
                    title: "Fans",
                    value: fansText(s),
                    tint: s.fanBoost == true ? .red : .teal
                )
                WidgetRow(
                    symbol: "slider.horizontal.3",
                    title: "Fan Control",
                    value: Text(fanModeTitle(s.fanMode)),
                    tint: .cyan
                )
                WidgetRow(
                    symbol: "cpu",
                    title: "GPU",
                    value: gpuText(s)
                )
                WidgetRow(
                    symbol: "battery.75percent",
                    title: "Charge Limit",
                    value: (s.chargeLimitPercent ?? 100) < 100
                        ? Text(verbatim: "\(s.chargeLimitPercent!)%")
                        : Text("Off"),
                    tint: (s.chargeLimitPercent ?? 100) < 100 ? .green : .secondary
                )
            }
        }
    }
}

struct WidgetEntryView: View {
    @Environment(\.widgetFamily) var family
    let entry: Entry

    var body: some View {
        Group {
            if let s = entry.snapshot {
                if family == .systemSmall {
                    SmallWidgetView(s: s)
                } else {
                    MediumWidgetView(s: s)
                }
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "laptopcomputer").font(.title2)
                    Text("Open Mechrevo Toolbox to start the widget.")
                        .font(.caption)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

@main
struct MechrevoWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MechrevoStatus", provider: Provider()) { entry in
            WidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Mechrevo Status")
        .description("Performance mode, CPU/GPU temperatures, dual fans, and charge limit at a glance.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
