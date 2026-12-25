import AVFoundation

/// Configures the shared audio session for background microphone capture.
enum AudioSessionConfig {
    /// Voice processing (echo cancellation + noise suppression) is the
    /// `.voiceChat` mode, which iOS only accepts with `.playAndRecord`; the raw
    /// path is `.record` + `.measurement`. Either keeps the mic alive in the
    /// background together with the `audio` background mode.
    static func activate(voiceProcessing: Bool, playback: Bool = false) throws {
        let session = AVAudioSession.sharedInstance()
        var (category, mode) = categoryAndMode(voiceProcessing: voiceProcessing)
        if playback { category = .playAndRecord }
        try session.setCategory(category, mode: mode, options: [.allowBluetoothHFP])
        try session.setPreferredSampleRate(OpusFormat.sampleRate)
        try session.setPreferredIOBufferDuration(0.02)
        try session.setActive(true)
    }

    static func categoryAndMode(voiceProcessing: Bool) -> (AVAudioSession.Category, AVAudioSession.Mode) {
        voiceProcessing ? (.playAndRecord, .voiceChat) : (.record, .measurement)
    }

    static func deactivate() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    static func requestPermission() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }
}
