import AppIntents
import Foundation

/// Siri / Shortcuts actions. They act on the live store through `MicStore.shared`.
struct StartRemoteMicIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Remote Mic"
    static let description = IntentDescription("Starts listening so your PC can connect to the phone's microphone.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        MicStore.shared?.start()
        return .result()
    }
}

struct StopRemoteMicIntent: AppIntent {
    static let title: LocalizedStringResource = "Stop Remote Mic"
    static let description = IntentDescription("Stops the microphone and disconnects the PC.")

    @MainActor
    func perform() async throws -> some IntentResult {
        MicStore.shared?.stop()
        return .result()
    }
}

struct ToggleMuteIntent: AppIntent {
    static let title: LocalizedStringResource = "Toggle Remote Mic Mute"
    static let description = IntentDescription("Mutes or unmutes the stream to your PC.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let store = MicStore.shared else { return .result(dialog: "Remote Mic is not running.") }
        store.isMuted.toggle()
        return .result(dialog: store.isMuted ? "Muted" : "Unmuted")
    }
}

struct RemoteMicShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartRemoteMicIntent(), phrases: ["Start \(.applicationName)", "Turn on \(.applicationName)"],
                    shortTitle: "Start", systemImageName: "mic.fill")
        AppShortcut(intent: StopRemoteMicIntent(), phrases: ["Stop \(.applicationName)", "Turn off \(.applicationName)"],
                    shortTitle: "Stop", systemImageName: "mic.slash.fill")
        AppShortcut(intent: ToggleMuteIntent(), phrases: ["Mute \(.applicationName)", "Unmute \(.applicationName)"],
                    shortTitle: "Mute", systemImageName: "speaker.slash.fill")
    }
}
