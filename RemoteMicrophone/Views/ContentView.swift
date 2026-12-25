import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: MicStore
    @State private var showSettings = LaunchOptions.showSettingsOnLaunch()

    var body: some View {
        NavigationStack {
            VStack(spacing: 28) {
                StatusHeader(phase: store.phase)
                AddressCard(address: store.localAddress, controlPort: store.settings.controlPort)
                LevelBar(report: store.meter, active: store.phase.isActive)
                InputLine(input: store.liveInput, visible: store.phase.isActive)
                StatsRow(stats: store.stats, frameMs: store.settings.frameMs, visible: store.phase.isStreaming)
                Spacer()
                controls
            }
            .padding()
            .navigationTitle("Remote Mic")
            .toolbar {
                Button { showSettings = true } label: { Image(systemName: "gearshape") }
                    .accessibilityLabel("Settings")
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
                store.refreshAddress()
            }
        }
    }

    private var controls: some View {
        VStack(spacing: 16) {
            Toggle(isOn: $store.isMuted) { Label("Mute", systemImage: store.isMuted ? "mic.slash.fill" : "mic.fill") }
                .toggleStyle(.button)
                .disabled(!store.phase.isActive)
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
