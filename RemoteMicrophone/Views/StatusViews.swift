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
        case .error: return "exclamationmark.triangle"
        }
    }

    private var color: Color {
        switch phase {
        case .idle: return .secondary
        case .listening, .clientConnected: return .blue
        case .streaming: return .green
        case .blocked: return .orange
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

struct LevelBar: View {
    let level: Float
    let active: Bool

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule()
                    .fill(active ? Color.green : Color.secondary)
                    .frame(width: geometry.size.width * CGFloat(active ? level : 0))
                    .animation(.linear(duration: 0.08), value: level)
            }
        }
        .frame(height: 14)
        .accessibilityLabel("Input level")
    }
}

struct StatsRow: View {
    let stats: StreamStats
    let visible: Bool

    var body: some View {
        HStack {
            Text(Self.duration(stats.seconds))
            Spacer()
            Text("\(stats.packetsSent) packets")
            Spacer()
            Text(Self.kilobytes(stats.bytesSent))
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
