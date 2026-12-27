import SwiftUI
import AppKit
import MechrevoKit

// MARK: - "About This Mac" styled panel (reads the real local machine specs).

struct AboutMacInfo {
    let modelName: String
    let cpu: String
    let gpu: String
    let memory: String
    let bootDisk: String
    let serial: String
    let os: String

    static let shared = AboutMacInfo.load()

    static func load() -> AboutMacInfo {
        let hw = run("/usr/sbin/system_profiler", ["SPHardwareDataType"])
        let disp = run("/usr/sbin/system_profiler", ["SPDisplaysDataType"])
        let version = run("/usr/bin/sw_vers", ["-productVersion"])
        let model = match(hw, #"Model Name:\s*(.+)"#) ?? "Mac"
        let cpuName = match(hw, #"Processor Name:\s*(.+)"#) ?? run("/usr/bin/sysctl", ["-n", "machdep.cpu.brand_string"])
        let cpuSpeed = match(hw, #"Processor Speed:\s*(.+)"#) ?? ""
        let ram = match(hw, #"Memory:\s*(.+)"#) ?? "32 GB"
        let serial = match(hw, #"Serial Number \(system\):\s*(.+)"#) ?? "—"
        let gpuName = match(disp, #"Chipset Model:\s*(.+)"#) ?? "—"
        let vram = match(disp, #"VRAM \(Total\):\s*(.+)"#) ?? ""
        let gpu = [gpuName, vram].filter { !$0.isEmpty }.joined(separator: " ")
        let codename = version.hasPrefix("26") ? "Tahoe" : (version.hasPrefix("15") ? "Sequoia" : "")
        let os = ["macOS", codename, version].filter { !$0.isEmpty }.joined(separator: " ")
        return AboutMacInfo(
            modelName: model,
            cpu: [cpuSpeed, cpuName].filter { !$0.isEmpty }.joined(separator: " "),
            gpu: gpu,
            memory: ram,
            bootDisk: "macOS",
            serial: serial,
            os: os
        )
    }

    private static func run(_ tool: String, _ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        do { try p.run() } catch { return "" }
        p.waitUntilExit()
        return String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    }

    private static func match(_ text: String, _ pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let m = regex.firstMatch(in: text, range: range),
              let r = Range(m.range(at: 1), in: text) else { return nil }
        return String(text[r]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension ToolboxView {
    var aboutMacCard: some View {
        let info = AboutMacInfo.shared
        return PanelCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    ForEach([Color.red, Color.yellow, Color.gray], id: \.self) { c in
                        Circle().fill(c.opacity(0.85)).frame(width: 9, height: 9)
                    }
                    Spacer(minLength: 0)
                }

                VStack(alignment: .center, spacing: 10) {
                    AboutMacLaptopIcon()
                    Text(info.modelName)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.primary)

                    VStack(alignment: .trailing, spacing: 4) {
                        aboutMacRow(L("Processor"), info.cpu)
                        aboutMacRow(L("Graphics Card"), info.gpu)
                        aboutMacRow(L("Memory"), info.memory)
                        aboutMacRow(L("Startup Disk"), info.bootDisk)
                        aboutMacRow(L("Serial Number"), info.serial)
                        aboutMacRow("macOS", info.os)
                    }
                    .frame(maxWidth: .infinity, alignment: .center)

                    Button(showCoolerControls ? L("Hide Cooler Controls") : L("More Info…")) {
                        withAnimation(.easeInOut(duration: 0.18)) { showCoolerControls.toggle() }
                    }
                    .buttonStyle(PanelPillButtonStyle())

                    Text("™ 和 © 1983–2026 Apple Inc. 保留一切权利。")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 2)
            }
        }
    }

    private func aboutMacRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
                .frame(width: 68, alignment: .trailing)
            Text(value)
                .font(.caption2)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 282, alignment: .leading)
    }
}

private struct AboutMacLaptopIcon: View {
    var body: some View {
        VStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 2)
                .fill(Color(red: 0.22, green: 0.58, blue: 0.92))
                .frame(width: 56, height: 36)
                .overlay(
                    RoundedRectangle(cornerRadius: 2)
                        .strokeBorder(Color.white.opacity(0.28), lineWidth: 1)
                )
            Path { p in
                p.move(to: CGPoint(x: 0, y: 0))
                p.addLine(to: CGPoint(x: 70, y: 0))
                p.addLine(to: CGPoint(x: 64, y: 5))
                p.addLine(to: CGPoint(x: 6, y: 5))
                p.closeSubpath()
            }
            .fill(Color(white: 0.72))
            .frame(width: 70, height: 5)
        }
    }
}
