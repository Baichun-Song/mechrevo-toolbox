import SwiftUI
import AppKit
import MechrevoKit

extension View {
    /// Uses macOS 26 `.glass` / `.glassProminent` when compiled with Xcode 26 SDK and running on
    /// macOS 26+, falling back cleanly to `.bordered` / `.borderedProminent` on Xcode 16 or macOS 13–15.
    @ViewBuilder
    func glassButtonStyle(prominent: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            if prominent { buttonStyle(.glassProminent) } else { buttonStyle(.glass) }
        } else {
            if prominent { buttonStyle(.borderedProminent) } else { buttonStyle(.bordered) }
        }
        #else
        if prominent { buttonStyle(.borderedProminent) } else { buttonStyle(.bordered) }
        #endif
    }

    func modeButtonStyle(selected: Bool, accentColor: Color? = nil) -> some View {
        buttonStyle(OptionButtonStyle(selected: selected, accentColor: accentColor))
    }
}

/// Mutually exclusive tile row (e.g., Performance Modes, Fan Modes) with subtle macOS 14+ symbol bounce.
struct ModeButtonRow<Item: Identifiable & Hashable>: View {
    let items: [Item]
    let selected: Item?
    let symbol: (Item) -> String
    let title: (Item) -> String
    var accent: ((Item) -> Color)? = nil
    var minHeight: CGFloat = 42
    let action: (Item) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bounces: [Item: Int] = [:]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(items) { item in
                Button { action(item) } label: {
                    VStack(spacing: 4) {
                        ModeIcon(name: symbol(item), trigger: bounces[item] ?? 0, animate: !reduceMotion)
                        Text(title(item))
                            .font(.caption2.weight(.medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, minHeight: minHeight)
                }
                .modeButtonStyle(selected: item == selected, accentColor: accent?(item))
                .accessibilityAddTraits(item == selected ? .isSelected : [])
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.72), value: selected)
        .onChange(of: selected) { newVal in
            if let newVal { bounces[newVal, default: 0] += 1 }
        }
    }
}

private struct ModeIcon: View {
    let name: String
    let trigger: Int
    let animate: Bool

    var body: some View {
        if #available(macOS 14.0, *), animate {
            Image(systemName: name)
                .font(.system(size: 15))
                .symbolEffect(.bounce.up.byLayer, options: .nonRepeating, value: trigger)
        } else {
            Image(systemName: name)
        }
    }
}

/// Rounded-square SF Symbol badge matching macOS System Settings.
struct IconBadge: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 22
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 5 / 22, style: .continuous)
        Image(systemName: symbol)
            .font(.system(size: size * 0.55, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(shape.fill(color.gradient))
            .overlay(shape.strokeBorder(.white.opacity(contrast == .increased ? 0.6 : 0.18), lineWidth: 0.5))
            .accessibilityHidden(true)
    }
}

/// Opens the Settings scene reliably from a `MenuBarExtra(.window)` on macOS 13 through 26.
struct OpenSettingsButton: View {
    var body: some View {
        if #available(macOS 14.0, *) {
            SettingsLink {
                Image(systemName: "gearshape")
            }
            .simultaneousGesture(TapGesture().onEnded {
                NSApp.windows.first { $0.className.contains("MenuBarExtra") }?.close()
                NSApp.activate(ignoringOtherApps: true)
            })
            .help(L("Settings"))
            .accessibilityLabel(Text("Settings"))
        } else {
            Button {
                NSApp.windows.first { $0.className.contains("MenuBarExtra") }?.close()
                NSApp.activate(ignoringOtherApps: true)
                NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
            } label: {
                Image(systemName: "gearshape")
            }
            .help(L("Settings"))
            .accessibilityLabel(Text("Settings"))
        }
    }
}
