import AVFoundation

/// Writes the processed stream to a WAV file while a PC is attached, so a
/// dropped session on the PC side still leaves a local copy.
final class BackupRecorder {
    static let folderName = "Recordings"
    private var file: AVAudioFile?
    private(set) var url: URL?
    private(set) var framesWritten: Int64 = 0

    static func recordingsFolder(base: URL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]) -> URL {
        base.appendingPathComponent(folderName, isDirectory: true)
    }

    /// `Remote Mic 2026-12-25 09.41.03 10.0.0.241.wav`
    static func fileName(host: String, at date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let safeHost = host.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        return "Remote Mic \(formatter.string(from: date)) \(safeHost).wav"
    }

    func start(host: String, folder: URL = BackupRecorder.recordingsFolder()) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(Self.fileName(host: host))
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: OpusFormat.sampleRate,
            AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ]
        file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatInt16, interleaved: true)
        self.url = url
        framesWritten = 0
    }

    func write(_ samples: [Int16]) {
        guard let file, let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(samples.count)) else { return }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { source in
            buffer.int16ChannelData![0].update(from: source.baseAddress!, count: samples.count)
        }
        try? file.write(from: buffer)
        framesWritten += Int64(samples.count)
    }

    /// Closes the file; deletes it when nothing was written.
    func stop() {
        let wrote = framesWritten > 0
        file = nil
        if !wrote, let url { try? FileManager.default.removeItem(at: url) }
    }

    var isRecording: Bool { file != nil }
}
