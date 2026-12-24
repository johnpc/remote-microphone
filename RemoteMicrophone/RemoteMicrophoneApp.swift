import SwiftUI

@main
struct RemoteMicrophoneApp: App {
    @StateObject private var settingsStore: SettingsStore
    @StateObject private var micStore: MicStore

    init() {
        let settings = SettingsStore()
        _settingsStore = StateObject(wrappedValue: settings)
        _micStore = StateObject(wrappedValue: MicStore(settingsStore: settings))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(settingsStore)
                .environmentObject(micStore)
                .task { if LaunchOptions.shouldAutostart(settings: settingsStore.settings) { micStore.start() } }
        }
    }
}

/// Pure decision: start listening immediately? Set by the user, or by the
/// `--autostart` launch argument used by the device/simulator smoke scripts.
enum LaunchOptions {
    static func shouldAutostart(settings: MicSettings, arguments: [String] = CommandLine.arguments) -> Bool {
        settings.startOnLaunch || arguments.contains("--autostart")
    }
}
