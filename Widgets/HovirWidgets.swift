import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct HovirWidgets: WidgetBundle {
    init() { AppLanguage.apply() }  // Russian phone: Ukrainian

    var body: some Widget {
        StartHovirControl()
        SessionLiveActivity()
    }
}

private let brand = Color.brand

/// Control Center / Lock Screen / Action button: starts the session without opening the app.
struct StartHovirControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.mju5bgnrys.hovir.start") {
            ControlWidgetButton(action: StartSessionIntent()) {
                Label("Start Hovir", systemImage: "waveform")
            }
        }
        .displayName("Start Hovir")
        .description("Turns on Hovir so its keyboard can dictate in any app.")
    }
}

/// Shown while the session holds the mic. Stop frees the mic without opening the app.
struct SessionLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: HovirActivityAttributes.self) { context in
            HStack(spacing: 12) {
                Image(systemName: "waveform")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(context.state.listening ? Color.live : brand, in: .circle)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Hovir").font(.headline)
                    Text((context.state.listening ? "Listening…" : "Ready: dictate from the keyboard").localized)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                StopButton()
            }
            .padding(16)
            .activityBackgroundTint(nil)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("Hovir", systemImage: "waveform")
                        .font(.headline)
                        .foregroundStyle(context.state.listening ? Color.live : brand)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    StopButton()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text((context.state.listening ? "Listening…" : "Ready: dictate from the keyboard").localized)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } compactLeading: {
                Image(systemName: "waveform")
                    .foregroundStyle(context.state.listening ? Color.live : brand)
            } compactTrailing: {
                Text((context.state.listening ? "Live" : "On").localized)
                    .font(.caption2.weight(.semibold))
            } minimal: {
                Image(systemName: "waveform")
                    .foregroundStyle(context.state.listening ? Color.live : brand)
            }
            .keylineTint(brand)
        }
    }
}

private struct StopButton: View {
    var body: some View {
        Button(intent: StopSessionIntent()) {
            Label("Stop", systemImage: "stop.fill")
                .font(.subheadline.weight(.semibold))
        }
        .tint(Color.live)
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
    }
}
