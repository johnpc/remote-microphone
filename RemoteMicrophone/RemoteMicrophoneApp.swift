import SwiftUI

@main
struct RemoteMicrophoneApp: App {
    @StateObject private var settingsStore: SettingsStore
    @StateObject private var micStore: MicStore

    init() {
        let settings = SettingsStore()
        _settingsStore = StateObject(wrappedValue: settings)
        _micStore = StateObject(wrappedValue: MicStore(settingsStore: settings, makeSource: LaunchOptions.sampleSourceFactory()))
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

    /// `--synthetic-audio` swaps the microphone for a generated tone (simulators
    /// without an input device, store screenshots).
    static func useSyntheticAudio(arguments: [String] = CommandLine.arguments) -> Bool {
        arguments.contains("--synthetic-audio")
    }

    /// `--show-settings` opens the Settings sheet at launch (store screenshots).
    static func showSettingsOnLaunch(arguments: [String] = CommandLine.arguments) -> Bool {
        arguments.contains("--show-settings")
    }

    static func sampleSourceFactory(arguments: [String] = CommandLine.arguments) -> SampleSourceFactory {
        useSyntheticAudio(arguments: arguments)
            ? { SyntheticToneSource(handler: $0) }
            : { MicrophoneCapture(handler: $0) }
    }
}
