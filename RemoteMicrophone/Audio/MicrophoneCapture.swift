import AVFoundation

/// Pulls microphone audio and delivers it as 48 kHz mono Int16 samples.
///
/// The engine's input runs at whatever rate the hardware picked; an
/// `AVAudioConverter` resamples each tap buffer into the stream format.
final class MicrophoneCapture {
    typealias SampleHandler = ([Int16]) -> Void

    private let engine = AVAudioEngine()
    private var converter: AVAudioConverter?
    private let handler: SampleHandler

    init(handler: @escaping SampleHandler) {
        self.handler = handler
    }

    func start() throws {
        let input = engine.inputNode
        let hardwareFormat = input.outputFormat(forBus: 0)
        guard hardwareFormat.sampleRate > 0, hardwareFormat.channelCount > 0 else {
            throw CaptureError.noInput
        }
        converter = AVAudioConverter(from: hardwareFormat, to: OpusFormat.pcm)
        let bufferSize = AVAudioFrameCount(hardwareFormat.sampleRate * 0.02)
        input.installTap(onBus: 0, bufferSize: bufferSize, format: hardwareFormat) { [weak self] buffer, _ in
            self?.deliver(buffer)
        }
        engine.prepare()
        try engine.start()
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        converter = nil
    }

    private func deliver(_ buffer: AVAudioPCMBuffer) {
        guard let converter else { return }
        let ratio = OpusFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 16
        guard let converted = AVAudioPCMBuffer(pcmFormat: OpusFormat.pcm, frameCapacity: capacity) else { return }
        var consumed = false
        var error: NSError?
        converter.convert(to: converted, error: &error) { _, status in
            if consumed { status.pointee = .noDataNow; return nil }
            consumed = true
            status.pointee = .haveData
            return buffer
        }
        guard error == nil, converted.frameLength > 0, let channel = converted.int16ChannelData else { return }
        handler(Array(UnsafeBufferPointer(start: channel[0], count: Int(converted.frameLength))))
    }

    enum CaptureError: Error { case noInput }
}
