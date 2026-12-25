import Foundation

/// Messages between the iPhone app and the Watch companion (WatchConnectivity).
enum WatchMessage {
    /// Phone → watch: what to show.
    struct State: Codable, Equatable {
        var active: Bool
        var connected: Bool
        var title: String
        var level: Float
        var muted: Bool
        var pushToTalk: Bool

        static let off = State(active: false, connected: false, title: "Off", level: 0, muted: false, pushToTalk: false)
    }

    /// Watch → phone.
    enum Command: String, Codable, CaseIterable {
        case start, stop, toggleMute, holdStart, holdEnd
    }

    static let stateKey = "state"
    static let commandKey = "command"

    static func encode(_ state: State) -> [String: Any] {
        [stateKey: (try? JSONEncoder().encode(state)) ?? Data()]
    }

    static func decodeState(_ dictionary: [String: Any]) -> State? {
        guard let data = dictionary[stateKey] as? Data else { return nil }
        return try? JSONDecoder().decode(State.self, from: data)
    }

    static func encode(_ command: Command) -> [String: Any] {
        [commandKey: command.rawValue]
    }

    static func decodeCommand(_ dictionary: [String: Any]) -> Command? {
        (dictionary[commandKey] as? String).flatMap(Command.init(rawValue:))
    }
}
