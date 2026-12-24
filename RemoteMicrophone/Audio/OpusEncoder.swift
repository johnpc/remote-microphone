import AVFoundation

/// Stream format shared by the capture, encoder, and protocol layers.
enum OpusFormat {
    static let sampleRate: Double = 48_000
    static let channels: AVAudioChannelCount = 1
    /// 20 ms at 48 kHz.
    static let frameLength = 960

    static var pcm: AVAudioFormat {
        AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: sampleRate, channels: channels, interleaved: true)!
    }

    static var opus: AVAudioFormat? {
        var description = AudioStreamBasicDescription(
            mSampleRate: sampleRate, mFormatID: kAudioFormatOpus, mFormatFlags: 0,
            mBytesPerPacket: 0, mFramesPerPacket: UInt32(frameLength), mBytesPerFrame: 0,
            mChannelsPerFrame: channels, mBitsPerChannel: 0, mReserved: 0)
        return AVAudioFormat(streamDescription: &description)
    }
}

enum OpusEncoderError: Error {
    case formatUnavailable
    case converterUnavailable
    case conversionFailed(String)
}

/// Encodes 20 ms PCM frames to Opus packets with the system codec.
final class OpusEncoder {
    private let converter: AVAudioConverter
    private let input: AVAudioPCMBuffer
    private let output: AVAudioCompressedBuffer

    init(bitRate: Int) throws {
        guard let opus = OpusFormat.opus else { throw OpusEncoderError.formatUnavailable }
        guard let converter = AVAudioConverter(from: OpusFormat.pcm, to: opus) else {
            throw OpusEncoderError.converterUnavailable
        }
        converter.bitRate = bitRate
        self.converter = converter
        input = AVAudioPCMBuffer(pcmFormat: OpusFormat.pcm, frameCapacity: AVAudioFrameCount(OpusFormat.frameLength))!
        output = AVAudioCompressedBuffer(format: opus, packetCapacity: 1, maximumPacketSize: converter.maximumOutputPacketSize)
    }

    var bitRate: Int { converter.bitRate }

    /// Encodes exactly one frame of `OpusFormat.frameLength` samples.
    func encode(_ samples: [Int16]) throws -> Data {
        precondition(samples.count == OpusFormat.frameLength, "Opus frame must be \(OpusFormat.frameLength) samples")
        input.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { source in
            input.int16ChannelData![0].update(from: source.baseAddress!, count: samples.count)
        }
        output.packetCount = 0
        output.byteLength = 0
        var consumed = false
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, outStatus in
            if consumed { outStatus.pointee = .noDataNow; return nil }
            consumed = true
            outStatus.pointee = .haveData
            return self.input
        }
        if status == .error {
            throw OpusEncoderError.conversionFailed(error?.localizedDescription ?? "unknown converter error")
        }
        return Data(bytes: output.data, count: Int(output.byteLength))
    }
}
