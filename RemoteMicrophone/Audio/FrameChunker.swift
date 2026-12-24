import Foundation

/// Re-blocks an arbitrary stream of Int16 samples into fixed-size frames.
///
/// The microphone tap delivers whatever buffer size the hardware likes;
/// Opus wants exactly 960 samples (20 ms at 48 kHz) per packet.
struct FrameChunker {
    let frameLength: Int
    private var pending: [Int16] = []

    init(frameLength: Int = OpusFormat.frameLength) {
        self.frameLength = frameLength
    }

    /// Appends samples and returns every complete frame now available.
    mutating func append(_ samples: [Int16]) -> [[Int16]] {
        pending.append(contentsOf: samples)
        var frames: [[Int16]] = []
        while pending.count >= frameLength {
            frames.append(Array(pending[0 ..< frameLength]))
            pending.removeFirst(frameLength)
        }
        return frames
    }

    var pendingCount: Int { pending.count }

    mutating func reset() { pending.removeAll(keepingCapacity: true) }
}
