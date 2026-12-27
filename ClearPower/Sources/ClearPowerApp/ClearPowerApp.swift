import SwiftUI
import AppKit
import ClearPowerCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)  // menu bar only, also when run outside a bundle
    }
}

struct ClearPowerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var state = AppState()

    var body: some Scene {
        MenuBarExtra {
            PopoverView().environmentObject(state)
        } label: {
            MenuBarLabel().environmentObject(state)
        }
        .menuBarExtraStyle(.window)

        Window("ClearPower", id: "settings") {
            SettingsView(prefs: state.prefs).environmentObject(state)
        }
        .windowResizability(.contentSize)
        .defaultPosition(.center)
    }
}

/// AlDente-style menu bar item: a battery glyph that tracks the charge level (with a bolt
/// while charging) followed by the configured text — percentage by default.
struct MenuBarLabel: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        let text = state.panelText()
        HStack(spacing: 3) {
            Image(systemName: Self.symbol(snapshot: state.snapshot))
                .opacity(state.helperOnline ? 1 : 0.5)
            if !text.isEmpty { Text(text).monospacedDigit() }
        }
    }

    static func symbol(snapshot snap: [String: Any]) -> String {
        let pct = snap.i("bat_pct", 0)
        let charging = snap.s("bat_status") == "Charging"
        let level: String
        switch pct {
        case 88...: level = "100"
        case 63..<88: level = "75"
        case 38..<63: level = "50"
        case 13..<38: level = "25"
        default: level = "0"
        }
        if charging && level != "0" { return "battery.\(level).bolt" }
        return "battery.\(level)"
    }
}
