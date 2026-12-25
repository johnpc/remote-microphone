import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: MicStore
    @State private var showSettings = LaunchOptions.showSettingsOnLaunch()
    @State private var showPairing = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 28) {
                StatusHeader(phase: store.phase)
                AddressCard(address: store.localAddress, controlPort: store.settings.controlPort)
                    .onTapGesture { if store.localAddress != nil { showPairing = true } }
                SessionLine(session: store.session)
                LevelBar(report: store.meter, active: store.phase.isActive)
                InputLine(input: store.liveInput, visible: store.phase.isActive)
                StatsRow(stats: store.stats, frameMs: store.settings.frameMs, visible: store.phase.isStreaming,
                         receiver: store.receiverStats, encrypted: store.isEncrypted)
                Spacer()
                ControlsView()
            }
            .padding()
            .navigationTitle("Remote Mic")
            .toolbar {
                Button { showSettings = true } label: { Image(systemName: "gearshape") }
                    .accessibilityLabel("Settings")
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $showPairing) {
                PairingSheet(address: store.localAddress ?? "", controlPort: store.settings.controlPort, mediaPort: store.settings.mediaPort)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
                store.refreshAddress()
            }
        }
    }
}
