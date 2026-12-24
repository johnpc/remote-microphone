import Foundation

/// Anything that produces 48 kHz mono Int16 samples: the real microphone, or a
/// synthetic tone for simulators (no input device) and store screenshots.
protocol SampleSource: AnyObject {
    func start() throws
    func stop()
}

typealias SampleSourceFactory = (@escaping ([Int16]) -> Void) -> SampleSource

extension MicrophoneCapture: SampleSource {}

/// Steady 20 ms ticks of a tone whose loudness breathes, so the meter moves.
final class SyntheticToneSource: SampleSource {
    private let handler: ([Int16]) -> Void
    private var timer: DispatchSourceTimer?
    private var phase: Double = 0
    private var tick = 0

    init(handler: @escaping ([Int16]) -> Void) {
        self.handler = handler
    }

    func start() throws {
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "remotemic.synthetic"))
        timer.schedule(deadline: .now(), repeating: .milliseconds(20))
        timer.setEventHandler { [weak self] in self?.emit() }
        timer.resume()
        self.timer = timer
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }

    private func emit() {
        tick += 1
        let amplitude = 0.25 + 0.2 * sin(Double(tick) / 25)
        let step = 2 * Double.pi * 220 / OpusFormat.sampleRate
        let frame = (0 ..< OpusFormat.frameLength).map { _ -> Int16 in
            phase += step
            return Int16(amplitude * Double(Int16.max) * sin(phase))
        }
        handler(frame)
    }
}
