import SwiftUI

/// Mute / push-to-talk and the Start/Stop button.
struct ControlsView: View {
    @EnvironmentObject private var store: MicStore

    var body: some View {
        VStack(spacing: 16) {
            if store.settings.pushToTalk {
                TalkButton(holding: $store.isHolding, enabled: store.phase.isActive)
            } else {
                Toggle(isOn: $store.isMuted) { Label("Mute", systemImage: store.isMuted ? "mic.slash.fill" : "mic.fill") }
                    .toggleStyle(.button)
                    .disabled(!store.phase.isActive)
            }
            Button(action: store.toggle) {
                Text(store.phase.isActive ? "Stop" : "Start")
                    .font(.title2.bold())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
            .tint(store.phase.isActive ? .red : .accentColor)
            .accessibilityIdentifier("startStopButton")
        }
    }
}

/// Hold to speak. Releasing mutes again.
struct TalkButton: View {
    @Binding var holding: Bool
    let enabled: Bool

    var body: some View {
        Text(holding ? "Talking" : "Hold to talk")
            .font(.title3.bold())
            .frame(maxWidth: .infinity)
            .padding(.vertical, 28)
            .background(holding ? Color.green : Color.secondary.opacity(0.25), in: RoundedRectangle(cornerRadius: 20))
            .foregroundStyle(holding ? .white : .primary)
            .opacity(enabled ? 1 : 0.4)
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in if enabled, !holding { holding = true } }
                .onEnded { _ in holding = false })
            .accessibilityLabel("Hold to talk")
            .accessibilityIdentifier("talkButton")
    }
}

/// Address card tap → QR code for pairing a receiver by camera.
struct PairingSheet: View {
    let address: String
    let controlPort: UInt16
    let mediaPort: UInt16
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let payload = PairingCode.payload(address: address, controlPort: controlPort, mediaPort: mediaPort)
        NavigationStack {
            VStack(spacing: 20) {
                if let image = PairingCode.image(for: payload) {
                    Image(uiImage: image).interpolation(.none).resizable().scaledToFit().frame(maxWidth: 280)
                }
                Text(payload).font(.footnote.monospaced()).textSelection(.enabled)
                Text("Scan with a Remote Mic receiver, or type the address into the WO Mic client.")
                    .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding()
            .navigationTitle("Pair")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
