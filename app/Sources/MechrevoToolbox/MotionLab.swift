import SwiftUI
import AppKit

/// Manual animation test bench: control frame pacing, clock speed, and effect layers
/// to measure where visual stutter comes from on high-refresh displays.
final class MotionLab: ObservableObject {
    static let shared = MotionLab()

    @Published var capHz: Double {
        didSet { UserDefaults.standard.set(capHz, forKey: "motionLabCapHz") }
    }
    @Published var speed: Double = 1
    @Published var paused = false
    @Published var particlesEnabled = true
    @Published var pointerEnabled = true
    @Published var transitionsEnabled = true

    private var virtualTime: Double = Date().timeIntervalSinceReferenceDate
    private var lastReal = CFAbsoluteTimeGetCurrent()
    private var sampleStart = CFAbsoluteTimeGetCurrent()
    private var sampleCount = 0

    // Shared pointer state stays outside SwiftUI @Published: high-rate mouse
    // events only update plain properties, and Canvas layers sample them per frame.
    private(set) var pointer: CGPoint = .zero
    private(set) var pointerAt: Date = .distantPast
    private(set) var ripples: [HarmonyRipple] = []
    private var pointerMonitor: Any?
    private var lastPointerEmit: Double = 0

    init() {
        let saved = UserDefaults.standard.double(forKey: "motionLabCapHz")
        capHz = [30, 60, 120, 240].contains(saved) ? saved : 60
    }

    var displayHz: Double { Double(NSScreen.main?.maximumFramesPerSecond ?? 60) }
    var renderHz: Double { min(capHz, displayHz) }
    var interval: Double { 1.0 / renderHz }

    /// Single shared virtual clock. Pausing freezes all Canvas layers in sync;
    /// speed scales time without broadcasting a per-frame SwiftUI update.
    func time() -> Double {
        let real = CFAbsoluteTimeGetCurrent()
        let dt = min(0.05, max(0, real - lastReal))
        lastReal = real
        if !paused { virtualTime += dt * speed }
        return virtualTime
    }

    func date() -> Date { Date(timeIntervalSinceReferenceDate: time()) }
    func step() { virtualTime += interval }

    /// One local monitor for all windows replaces one monitor + three @State
    /// bundles per glass background, eliminating redundant SwiftUI invalidations.
    func installPointerMonitor() {
        guard pointerMonitor == nil else { return }
        pointerMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDown]
        ) { [weak self] event in
            guard let self, self.pointerEnabled, let win = event.window else { return event }
            if event.type == .mouseMoved {
                let now = CFAbsoluteTimeGetCurrent()
                guard now - self.lastPointerEmit >= max(self.interval, 1.0 / 60.0) else { return event }
                self.lastPointerEmit = now
            }
            let loc = event.locationInWindow
            let h = win.contentView?.bounds.height ?? win.frame.height
            let p = CGPoint(x: loc.x, y: max(0, h - loc.y))
            let now = self.date()
            self.pointer = p
            if event.type == .mouseMoved {
                self.pointerAt = now
            } else {
                self.ripples.append(HarmonyRipple(origin: p, time: now))
                let t = now.timeIntervalSinceReferenceDate
                self.ripples.removeAll { t - $0.time.timeIntervalSinceReferenceDate > 0.85 }
            }
            return event
        }
    }

    /// Called from the lab's probe Canvas; reports observed pacing once per second.
    func sampleFrame(onPublish: @escaping (Double, Double) -> Void) {
        sampleCount += 1
        let now = CFAbsoluteTimeGetCurrent()
        let elapsed = now - sampleStart
        if elapsed >= 1.0 {
            let fps = Double(sampleCount) / elapsed
            DispatchQueue.main.async { onPublish(fps, 1000.0 / fps) }
            sampleCount = 0
            sampleStart = now
        }
    }
}

struct MotionLabView: View {
    @ObservedObject private var lab = MotionLab.shared
    @Environment(\.colorScheme) private var scheme
    @State private var fps: Double = 0
    @State private var frameMs: Double = 0
    @State private var demoPulse = 0
    @State private var demoPulseTime: Date = .distantPast
    @AppStorage(PanelBackdropStyle.key) private var backdropRaw = PanelBackdropStyle.liquid.rawValue

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Animation Lab")
                .font(.headline)
            Text("Manual frame pacing and clock control for visual stutter testing.")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                stat("Observed", value: String(format: "%.0f fps", fps))
                stat("Frame", value: String(format: "%.1f ms", frameMs))
                stat("Panel", value: String(format: "%.0f Hz", lab.displayHz))
                stat("Target", value: String(format: "%.0f Hz", lab.renderHz))
            }

            GroupBox("Frame Rate Cap") {
                Picker("Cap", selection: $lab.capHz) {
                    Text("30 Hz").tag(30.0)
                    Text("60 Hz").tag(60.0)
                    Text("120 Hz").tag(120.0)
                    Text("240 Hz").tag(240.0)
                }
                .pickerStyle(.segmented)
            }
            GroupBox("Clock Speed") {
                Picker("Speed", selection: $lab.speed) {
                    Text("0.25×").tag(0.25)
                    Text("0.5×").tag(0.5)
                    Text("1×").tag(1.0)
                    Text("2×").tag(2.0)
                }
                .pickerStyle(.segmented)
            }
            HStack(spacing: 8) {
                Button(lab.paused ? "Resume" : "Pause") { lab.paused.toggle() }
                    .glassButtonStyle(prominent: lab.paused)
                Button("Step +1 Frame") { lab.paused = true; lab.step() }
                    .glassButtonStyle()
                Button("Trigger Transition") {
                    demoPulse += 1
                    demoPulseTime = MotionLab.shared.date()
                }
                .glassButtonStyle()
            }

            GroupBox("Effect Layers") {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Particle light", isOn: $lab.particlesEnabled)
                    Toggle("Pointer light & ripples", isOn: $lab.pointerEnabled)
                    Toggle("Glass transition burst", isOn: $lab.transitionsEnabled)
                }
            }

            PanelGlassBackground(
                cornerRadius: 14,
                appearance: .auto,
                style: PanelBackdropStyle(rawValue: backdropRaw) ?? .liquid,
                pulse: demoPulse,
                pulseTime: demoPulseTime
            )
                .frame(height: 96)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay {
                    VStack(spacing: 6) {
                        Text("Move the pointer here, click, or press buttons")
                            .font(.caption)
                            .foregroundStyle(PanelInk(scheme: scheme)(0.9))
                        HStack(spacing: 8) {
                            Button("Sample A") { demoPulse += 1; demoPulseTime = MotionLab.shared.date() }
                                .glassButtonStyle()
                            Button("Sample B") { demoPulse += 1; demoPulseTime = MotionLab.shared.date() }
                                .glassButtonStyle()
                        }
                    }
                }

            Text("Default cap is 60 Hz to keep 240 Hz panels smooth. Raise to 240 Hz to stress-test Canvas redraw cost.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(width: 430)
        .background {
            TimelineView(.animation(minimumInterval: lab.interval)) { _ in
                Canvas { _, _ in
                    lab.sampleFrame { f, ms in
                        fps = f
                        frameMs = ms
                    }
                }
            }
            .frame(width: 1, height: 1)
        }
    }

    private func stat(_ title: LocalizedStringKey, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.system(.caption, design: .rounded).weight(.semibold)).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
