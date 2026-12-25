import SwiftUI

struct WatchContentView: View {
    @EnvironmentObject private var model: WatchModel
    @State private var holding = false

    var body: some View {
        VStack(spacing: 8) {
            Text(model.state.title).font(.footnote).multilineTextAlignment(.center).lineLimit(2)
            meter
            if model.state.active {
                if model.state.pushToTalk {
                    talkButton
                } else {
                    Button(model.state.muted ? "Unmute" : "Mute") { model.send(.toggleMute) }
                        .tint(model.state.muted ? .orange : .green)
                }
                Button("Stop") { model.send(.stop) }.tint(.red)
            } else {
                Button("Start") { model.send(.start) }.tint(.blue)
            }
            if !model.reachable {
                Text("Open Remote Mic on iPhone").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 4)
    }

    private var meter: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.gray.opacity(0.3))
                Capsule().fill(model.state.muted ? Color.orange : Color.green)
                    .frame(width: geo.size.width * CGFloat(model.state.active ? model.state.level : 0))
            }
        }
        .frame(height: 8)
    }

    private var talkButton: some View {
        Text(holding ? "Talking" : "Hold to talk")
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(holding ? Color.green : Color.gray.opacity(0.3), in: RoundedRectangle(cornerRadius: 12))
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in if !holding { holding = true; model.send(.holdStart) } }
                .onEnded { _ in holding = false; model.send(.holdEnd) })
    }
}
