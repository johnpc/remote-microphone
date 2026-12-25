import AppIntents

/// Lock-screen / Dynamic Island mute button. Runs in the app process; the
/// widget extension only needs the type to render the button.
struct MuteLiveActivityIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Toggle Mute"
    static let description = IntentDescription("Mutes or unmutes Remote Mic.")

    @MainActor
    func perform() async throws -> some IntentResult {
        #if APP_TARGET
        MicStore.shared?.isMuted.toggle()
        #endif
        return .result()
    }
}

/// Control Center button (iOS 18): opens the app and starts listening.
struct StartRemoteMicIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Remote Mic"
    static let description = IntentDescription("Starts listening so your PC can connect to the phone's microphone.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        #if APP_TARGET
        MicStore.shared?.start()
        #endif
        return .result()
    }
}
