import AVFoundation
import Foundation
import Testing
@testable import RemoteMicrophone

struct MonitoringBackupTests {
    @Test func monitoringOnlyOnHeadphones() {
        #expect(RoutePolicy.monitoringAllowed(outputPortTypes: ["Headphones"]))
        #expect(RoutePolicy.monitoringAllowed(outputPortTypes: ["BluetoothA2DPOutput"]))
        #expect(!RoutePolicy.monitoringAllowed(outputPortTypes: ["Speaker"]))
        #expect(!RoutePolicy.monitoringAllowed(outputPortTypes: ["Headphones", "Speaker"]))
        #expect(!RoutePolicy.monitoringAllowed(outputPortTypes: []))
    }

    @Test func backupRecorderWritesWav() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("rm-test-\(UUID().uuidString)")
        let recorder = BackupRecorder()
        try recorder.start(host: "10.0.0.241:60000", folder: folder)
        #expect(recorder.isRecording)
        let url = try #require(recorder.url)
        #expect(url.lastPathComponent.hasPrefix("Remote Mic ") && url.lastPathComponent.hasSuffix(" 10.0.0.241-60000.wav"))
        let tone = (0 ..< 960 * 5).map { Int16(8000 * sin(Double($0) * 2 * .pi * 440 / 48000)) }
        for frame in stride(from: 0, to: tone.count, by: 960) { recorder.write(Array(tone[frame ..< frame + 960])) }
        recorder.stop()
        #expect(!recorder.isRecording)
        let file = try AVAudioFile(forReading: url)
        #expect(file.length == 4800)
        #expect(file.fileFormat.sampleRate == 48000 && file.fileFormat.channelCount == 1)
        try? FileManager.default.removeItem(at: folder)
    }

    @Test func emptyBackupIsDeleted() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("rm-test-\(UUID().uuidString)")
        let recorder = BackupRecorder()
        try recorder.start(host: "pc", folder: folder)
        let url = try #require(recorder.url)
        recorder.stop()
        #expect(!FileManager.default.fileExists(atPath: url.path))
        try? FileManager.default.removeItem(at: folder)
    }

    @Test func fileNameIsSortableAndSafe() {
        let name = BackupRecorder.fileName(host: "a:b/c", at: Date(timeIntervalSince1970: 0))
        #expect(name == "Remote Mic 1970-01-01 00.00.00 a-b-c.wav" || name.hasSuffix(" a-b-c.wav"))
        #expect(BackupRecorder.recordingsFolder(base: URL(fileURLWithPath: "/tmp")).path == "/tmp/Recordings")
    }

    @Test func pipelineBackupFollowsAttach() async throws {
        var settings = MicSettings()
        settings.noiseGate = false
        let pipeline = try StreamPipeline(settings: settings) { _, _ in }
        #expect(pipeline.backupURL == nil)
        pipeline.setBackupRecording(true, host: nil)
        #expect(pipeline.backupURL == nil)
        pipeline.setBackupRecording(true, host: "pc")
        let url = try #require(pipeline.backupURL)
        pipeline.detach()
        #expect(pipeline.backupURL == nil)
        try? FileManager.default.removeItem(at: url)
    }

    @Test func intentsExist() {
        #expect(String(localized: StartRemoteMicIntent.title) == "Start Remote Mic")
        #expect(String(localized: StopRemoteMicIntent.title) == "Stop Remote Mic")
        #expect(String(localized: ToggleMuteIntent.title) == "Toggle Remote Mic Mute")
        #expect(RemoteMicShortcuts.appShortcuts.count == 3)
    }
}
