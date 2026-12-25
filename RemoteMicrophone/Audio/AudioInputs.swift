import AVFoundation

/// A selectable microphone: built-in, wired, Bluetooth headset, USB.
struct AudioInput: Identifiable, Equatable {
    let id: String   // AVAudioSessionPortDescription.uid
    let name: String
    let kind: String // portType raw value

    init(id: String, name: String, kind: String) {
        self.id = id
        self.name = name
        self.kind = kind
    }

    init(_ port: AVAudioSessionPortDescription) {
        self.init(id: port.uid, name: port.portName, kind: port.portType.rawValue)
    }

    /// Human label for the port type.
    var kindLabel: String { Self.label(forPortType: kind) }

    static func label(forPortType raw: String) -> String {
        switch AVAudioSession.Port(rawValue: raw) {
        case .builtInMic: return "Built-in"
        case .bluetoothHFP: return "Bluetooth"
        case .headsetMic: return "Wired headset"
        case .usbAudio: return "USB"
        case .carAudio: return "Car"
        default: return raw
        }
    }
}

/// Thin wrapper over AVAudioSession input routing.
enum AudioInputs {
    static func available() -> [AudioInput] {
        (AVAudioSession.sharedInstance().availableInputs ?? []).map(AudioInput.init)
    }

    static func current() -> AudioInput? {
        AVAudioSession.sharedInstance().currentRoute.inputs.first.map(AudioInput.init)
    }

    /// Applies the user's preferred input; `nil` means system default.
    static func select(uid: String?) {
        let session = AVAudioSession.sharedInstance()
        let port = uid.flatMap { id in session.availableInputs?.first { $0.uid == id } }
        try? session.setPreferredInput(port)
    }

    /// Pure: the input to show as live given the preference and what exists.
    static func resolve(preferred: String?, available: [AudioInput], current: AudioInput?) -> AudioInput? {
        if let preferred, let match = available.first(where: { $0.id == preferred }) { return match }
        return current ?? available.first
    }
}
