import SwiftUI

struct StatusHeader: View {
    let phase: MicPhase

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 56))
                .foregroundStyle(color)
                .symbolEffect(.pulse, isActive: phase.isStreaming)
            Text(phase.title)
                .font(.headline)
                .multilineTextAlignment(.center)
                .foregroundStyle(isError ? .red : .primary)
                .accessibilityIdentifier("statusTitle")
        }
        .padding(.top)
    }

    private var isError: Bool { if case .error = phase { return true } else { return false } }

    private var symbol: String {
        switch phase {
        case .idle: return "mic.slash"
        case .listening: return "wifi"
        case .clientConnected: return "desktopcomputer"
        case .streaming: return "waveform"
        case .blocked: return "lock.shield"
        case .paused: return "pause.circle"
        case .error: return "exclamationmark.triangle"
        }
    }

    private var color: Color {
        switch phase {
        case .idle: return .secondary
        case .listening, .clientConnected: return .blue
        case .streaming: return .green
        case .blocked, .paused: return .orange
        case .error: return .red
        }
    }
}

struct AddressCard: View {
    let address: String?
    let controlPort: UInt16

    var body: some View {
        VStack(spacing: 4) {
            Text("Enter this address in the WO Mic client on your PC")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(address ?? "Not on Wi-Fi")
                .font(.system(.title, design: .monospaced).bold())
                .textSelection(.enabled)
                .accessibilityIdentifier("addressLabel")
            Text("Control port \(String(controlPort))")
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}

/// "Last PC 10.0.0.5 · 12:04" / live "10.0.0.5 · 00:42" while connected.
struct SessionLine: View {
    let session: SessionLog

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Text(session.summary(now: context.date) ?? " ")
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("sessionLine")
        }
    }
}

struct LevelBar: View {
    let report: FrameReport
    let active: Bool
    @State private var clipHold = false

    var body: some View {
        HStack(spacing: 10) {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary)
                    Capsule()
                        .fill(barColor)
                        .frame(width: geometry.size.width * CGFloat(active ? report.level : 0))
                        .animation(.linear(duration: 0.08), value: report.level)
                }
            }
            .frame(height: 14)
            Circle()
                .fill(clipHold ? Color.red : Color.secondary.opacity(0.25))
                .frame(width: 12, height: 12)
                .accessibilityLabel(clipHold ? "Clipping" : "No clipping")
        }
        .accessibilityLabel("Input level")
        .onChange(of: report.clipped) { _, clipped in
            guard clipped else { return }
            clipHold = true
            Task { try? await Task.sleep(for: .seconds(1.2)); clipHold = false }
        }
    }

    private var barColor: Color {
        guard active else { return .secondary }
        return report.gateOpen ? .green : .green.opacity(0.35)
    }
}

struct InputLine: View {
    let input: AudioInput?
    let visible: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "mic")
            Text(input.map { "\($0.name) · \($0.kindLabel)" } ?? "No microphone")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .opacity(visible ? 1 : 0)
        .accessibilityIdentifier("inputLine")
    }
}

struct StatsRow: View {
    let stats: StreamStats
    let frameMs: Int
    let visible: Bool
    var receiver: ReceiverStats?
    var encrypted = false

    var body: some View {
        HStack {
            if encrypted { Image(systemName: "lock.fill").accessibilityLabel("Encrypted") }
            Text(Self.duration(stats.seconds(frameMs: frameMs)))
            Spacer()
            Text(String(format: "%.0f kbps", stats.kilobitsPerSecond(frameMs: frameMs)))
            Spacer()
            Text(receiver.map { "\($0.lost) lost" } ?? "\(stats.packetsSent) pkts")
            Spacer()
            Text("\(stats.clips) clips")
        }
        .font(.caption.monospaced())
        .foregroundStyle(.secondary)
        .opacity(visible ? 1 : 0)
    }

    static func duration(_ seconds: Double) -> String {
        let total = Int(seconds)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    static func kilobytes(_ bytes: Int) -> String {
        String(format: "%.0f KB", Double(bytes) / 1024)
    }
}
