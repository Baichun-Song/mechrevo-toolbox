// AlDente-style popover: pill row (limit / discharge / top-up / detail toggle), big green
// charge bar with draggable limit knob, "What's going on?" note, power-flow bars and the
// battery info card. The original Sankey diagram + live readings live behind the grid button.
import SwiftUI
import ClearPowerCore

struct PopoverView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.openWindow) private var openWindow
    @ViewState private var display = WindowDisplayMetrics()
    @ViewState private var contentHeight: CGFloat = 440
    @ViewState private var showDetail = true

    private let popWidth: CGFloat = 360

    var body: some View {
        let snap = state.snapshot
        let size = display.size(width: popWidth, height: contentHeight)
        ScrollView(.vertical) {
        VStack(alignment: .leading, spacing: 8) {
            pillRow
            if !state.helper.controlSupported {
                Text(I18n.t("chargeUnsupported")).font(.caption).foregroundColor(.secondary)
            }
            if !state.helper.controlError.isEmpty {
                Text(state.helper.controlError).font(.caption).foregroundColor(.red)
            }
            if let e = state.lastError {
                Text(e).font(.caption).foregroundColor(Color(red: 0.88, green: 0.48, blue: 0.37))
            }
            ChargeBarView(pct: snap.i("bat_pct", 0), limit: state.limit, status: snap.s("bat_status"),
                          onAc: snap.b("on_ac"), enabled: state.helperCanControl) { v in
                if v != state.limit { state.setLimit(v) }
            }
            StatusNoteCard(s: snap, limit: state.limit, mode: state.mode, runtime: state.runtimeText())
            FlowBarsCard(s: snap)
            BatteryInfoCard(s: snap, limit: state.limit)
            if snap.b("on_ac") && snap.b("adapter_input_disabled") {
                Text(I18n.t("adapterDisabledNote", ["w": fmtW(snap.d("dc_in_w_raw") >= 0 ?
                    snap.d("dc_in_w_raw") : snap.d("telemetry_dc_in_w"))]))
                    .font(.caption).foregroundColor(.secondary)
                    .help(I18n.t("tipAdapterDisabled"))
            }
            if showDetail {
                SankeyView(model: state.sankey).id("\(display.screenID)-\(display.scale)-\(display.visibleFrame)")
                appsBox
            }
            footerRow
        }
        .padding(EdgeInsets(top: 10, leading: 12, bottom: 12, trailing: 12))
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: size.width)
        .background(HeightReporter { h in
            if h > 1 && abs(contentHeight - h) > 0.5 { contentHeight = h }
        })
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: size.width)
        .frame(height: display.fittedHeight(contentHeight))
        .background(WindowDisplayObserver { display = $0 })
        .environment(\.displayScale, display.scale)
        .onAppear { state.setPopoverOpen(true) }
        .onDisappear { state.setPopoverOpen(false) }
        .id(state.prefs.langVersion)
    }

    // MARK: - pill row

    private var pillRow: some View {
        HStack(spacing: 6) {
            Button { state.cycleLimit() } label: {
                Text(I18n.t("aldLimitPill", ["n": state.limit]))
                    .font(.system(size: 12, weight: .semibold))
                    .padding(EdgeInsets(top: 5, leading: 11, bottom: 5, trailing: 11))
                    .background(Capsule().fill(Color(white: 0.5, opacity: 0.16)))
            }
            .buttonStyle(.plain)
            .disabled(!(state.mode == "limit" && state.helperCanControl))
            .opacity(state.mode == "limit" && state.helperCanControl ? 1 : 0.55)
            .help(I18n.t("aldLimitPillTip"))
            Spacer(minLength: 4)
            pill(I18n.t("chargeDischarge"), "minus.circle", active: state.mode == "discharge") { state.toggleDischarge() }
            pill(I18n.t("chargeTopUp"), "plus.circle", active: state.mode == "topup") { state.toggleTopUp() }
            Button { showDetail.toggle() } label: {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 26, height: 26)
                    .background(RoundedRectangle(cornerRadius: 8).fill(showDetail ? Color(white: 0.5, opacity: 0.30)
                                                                               : Color(white: 0.5, opacity: 0.14)))
            }
            .buttonStyle(.plain)
            .help(I18n.t("aldDetailTip"))
        }
    }

    private func pill(_ title: String, _ icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title).font(.system(size: 12, weight: .semibold))
                Image(systemName: icon).font(.system(size: 13, weight: .semibold))
            }
            .padding(EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 6))
            .background(Capsule().fill(active ? Color(red: 0.26, green: 0.70, blue: 0.42, opacity: 0.35)
                                              : Color(white: 0.5, opacity: 0.16)))
        }
        .buttonStyle(.plain)
        .disabled(!state.helperOnline)
        .opacity(state.helperOnline ? 1 : 0.5)
    }

    // MARK: - footer

    private var footerRow: some View {
        HStack(spacing: 6) {
            Button { openToolboxPower() } label: {
                Label("Toolbox", systemImage: "arrow.up.forward.app")
            }
            .buttonStyle(MiniButtonStyle())
            .help("Open MechrevoToolbox · Battery & Power")
            Spacer()
            Text(state.tempsText()).font(.caption).foregroundColor(.secondary).lineLimit(1)
            Button(I18n.t("quit")) { NSApp.terminate(nil) }
                .buttonStyle(.plain).font(.caption).foregroundColor(.secondary)
        }
    }

    private var appsBox: some View {
        let sig = state.topApps.filter { $0.w >= AppState.appMinW }
        return VStack(alignment: .leading, spacing: 4) {
            if state.snapshot.d("cpu_w") < 0 {
                Text(I18n.t("appPowerUnavailable")).font(.callout).foregroundColor(.secondary)
            } else if sig.isEmpty {
                HStack { Spacer(); Text(I18n.t("noApps")).font(.callout).foregroundColor(.secondary); Spacer() }
            } else {
                ForEach(Array(sig.enumerated()), id: \.offset) { _, app in
                    HStack {
                        Text(app.name).lineLimit(1)
                        Spacer()
                        Text(fmtW(app.w)).foregroundColor(.secondary)
                    }
                }
            }
        }
        .padding(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(white: 0.5, opacity: 0.12)))
    }

    private func openToolboxPower() {
        let url = URL(fileURLWithPath: "/Applications/MechrevoToolbox.app")
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.arguments = ["--open-power"]
        NSWorkspace.shared.openApplication(at: url, configuration: cfg) { _, err in
            if let err { NSLog("ClearPower: toolbox launch failed: %@", err.localizedDescription) }
        }
    }
}

struct PillButtonStyle: ButtonStyle {
    var checked: Bool
    var iconOnly = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .padding(EdgeInsets(top: 4, leading: iconOnly ? 8 : 12, bottom: 4, trailing: iconOnly ? 8 : 12))
            .background(RoundedRectangle(cornerRadius: 14).fill(checked ? Color(red: 0.36, green: 0.60, blue: 0.92, opacity: 0.40)
                                                                    : Color(white: 0.5, opacity: configuration.isPressed ? 0.28 : 0.16)))
            .contentShape(RoundedRectangle(cornerRadius: 14))
    }
}

struct MiniButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11))
            .padding(EdgeInsets(top: 1, leading: 10, bottom: 1, trailing: 10))
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(white: 0.5, opacity: configuration.isPressed ? 0.28 : 0.16)))
    }
}

/// Reports the laid-out height of the popover content (SwiftUI's GeometryReader
/// inside a ScrollView reports the clipped viewport, not the content height).
private struct HeightReporter: NSViewRepresentable {
    var onChange: (CGFloat) -> Void
    func makeNSView(context: Context) -> ReporterView { let v = ReporterView(); v.onChange = onChange; return v }
    func updateNSView(_ v: ReporterView, context: Context) { v.onChange = onChange }
    final class ReporterView: NSView {
        var onChange: ((CGFloat) -> Void)?
        private var last: CGFloat = 0
        override func setFrameSize(_ newSize: NSSize) {
            super.setFrameSize(newSize)
            report()
        }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); report() }
        private func report() {
            let h = bounds.height
            guard h > 1, abs(h - last) > 0.5 else { return }
            last = h
            DispatchQueue.main.async { [weak self] in self?.onChange?(h) }
        }
    }
}
