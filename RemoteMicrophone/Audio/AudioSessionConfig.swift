import AVFoundation

/// Configures the shared audio session for background microphone capture.
enum AudioSessionConfig {
    /// `.record` keeps the mic alive in the background (with the `audio`
    /// background mode). `.voiceChat` turns on Apple's echo cancellation and
    /// noise suppression; `.measurement` is the raw, unprocessed signal.
    static func activate(voiceProcessing: Bool) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: voiceProcessing ? .voiceChat : .measurement,
                                options: [.allowBluetoothHFP])
        try session.setPreferredSampleRate(OpusFormat.sampleRate)
        try session.setPreferredIOBufferDuration(0.02)
        try session.setActive(true)
    }

    static func deactivate() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    static func requestPermission() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }
}
