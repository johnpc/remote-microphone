import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct RemoteMicWidgetBundle: WidgetBundle {
    var body: some Widget {
        StreamLiveActivity()
        StartWidget()
        if #available(iOS 18.0, *) {
            RemoteMicControl()
        }
    }
}

/// Lock screen + Dynamic Island while streaming.
struct StreamLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: StreamActivityAttributes.self) { context in
            LockScreenView(state: context.state)
                .activityBackgroundTint(.black.opacity(0.75))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: context.state.muted ? "mic.slash.fill" : "waveform")
                        .font(.title2).foregroundStyle(context.state.muted ? .orange : .green)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.title).font(.headline)
                    Text(context.state.startedAt, style: .timer).font(.caption.monospacedDigit())
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Button(intent: MuteLiveActivityIntent()) {
                        Image(systemName: context.state.muted ? "mic.fill" : "mic.slash.fill")
                    }
                    .tint(.secondary)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    LevelStrip(level: context.state.level, active: !context.state.muted && !context.state.paused)
                }
            } compactLeading: {
                Image(systemName: context.state.muted ? "mic.slash.fill" : "mic.fill")
                    .foregroundStyle(context.state.muted ? .orange : .green)
            } compactTrailing: {
                Text(context.state.startedAt, style: .timer).font(.caption2.monospacedDigit()).frame(width: 44)
            } minimal: {
                Image(systemName: "mic.fill").foregroundStyle(.green)
            }
        }
    }
}

struct LockScreenView: View {
    let state: StreamActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: state.muted ? "mic.slash.fill" : "waveform")
                .font(.title).foregroundStyle(state.muted ? .orange : .green)
            VStack(alignment: .leading, spacing: 4) {
                Text(state.title).font(.headline).foregroundStyle(.white)
                Text(state.startedAt, style: .timer).font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.7))
                LevelStrip(level: state.level, active: !state.muted && !state.paused)
            }
            Spacer()
            Button(intent: MuteLiveActivityIntent()) {
                Image(systemName: state.muted ? "mic.fill" : "mic.slash.fill").font(.title2)
            }
            .buttonStyle(.bordered).tint(.white)
        }
        .padding()
    }
}

struct LevelStrip: View {
    let level: Double
    let active: Bool

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.15))
                Capsule().fill(active ? Color.green : Color.gray).frame(width: geo.size.width * (active ? level : 0))
            }
        }
        .frame(height: 6)
    }
}

/// Control Center button: opens Remote Mic and starts listening.
@available(iOS 18.0, *)
struct RemoteMicControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.johncorser.remotemic.start") {
            ControlWidgetButton(action: StartRemoteMicIntent()) {
                Label("Remote Mic", systemImage: "mic.fill")
            }
        }
        .displayName("Remote Mic")
        .description("Start streaming your microphone to your PC.")
    }
}

/// Home-screen widget: one tap opens the app and starts listening.
struct StartWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "com.johncorser.remotemic.startwidget", provider: StaticProvider()) { _ in
            StartWidgetView()
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Remote Mic")
        .description("Start streaming your microphone to your PC.")
        .supportedFamilies([.systemSmall])
    }
}

struct StaticEntry: TimelineEntry { let date: Date }

struct StaticProvider: TimelineProvider {
    func placeholder(in context: Context) -> StaticEntry { StaticEntry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (StaticEntry) -> Void) { completion(StaticEntry(date: .now)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<StaticEntry>) -> Void) {
        completion(Timeline(entries: [StaticEntry(date: .now)], policy: .never))
    }
}

struct StartWidgetView: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "mic.fill").font(.system(size: 34)).foregroundStyle(.blue)
            Text("Remote Mic").font(.headline)
            Button(intent: StartRemoteMicIntent()) {
                Text("Start").font(.subheadline.bold()).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(8)
    }
}
