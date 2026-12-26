import ActivityKit
import SwiftUI
import WidgetKit

struct TransmissionLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TransmissionActivityAttributes.self) { context in
            LockScreenLiveActivityView(state: context.state)
                .activityBackgroundTint(.black.opacity(0.28))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: context.state.isTurtleMode ? "tortoise.fill" : "arrow.down.circle.fill")
                            .font(.headline)
                            .foregroundStyle(context.state.isTurtleMode ? .cyan : .red)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Transmission")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text("\(context.state.activeCount) Active")
                                .font(.caption.weight(.bold))
                        }
                    }
                }

                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Label(widgetSpeed(context.state.downloadSpeedBytesPerSec), systemImage: "arrow.down")
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.blue)
                        Label(widgetSpeed(context.state.uploadSpeedBytesPerSec), systemImage: "arrow.up")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.green)
                    }
                }

                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.leadTorrentName)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        ProgressView(value: context.state.overallProgress)
                            .tint(context.state.downloadingCount > 0 ? .blue : .green)
                        HStack {
                            Text("\(Int((context.state.overallProgress * 100).rounded()))%")
                                .font(.caption2.monospacedDigit().weight(.semibold))
                            Spacer()
                            if context.state.leadTorrentETA >= 0 {
                                Text("\(widgetDuration(context.state.leadTorrentETA)) remaining")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            } else if context.state.seedingCount > 0 {
                                Text("Seeding \(context.state.seedingCount)")
                                    .font(.caption2)
                                    .foregroundStyle(.green)
                            }
                        }
                    }
                    .padding(.top, 2)
                }
            } compactLeading: {
                Image(systemName: context.state.isTurtleMode ? "tortoise.fill" : "arrow.down.circle.fill")
                    .foregroundStyle(context.state.isTurtleMode ? .cyan : .red)
            } compactTrailing: {
                Text(widgetCompactSpeed(context.state.downloadSpeedBytesPerSec))
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(context.state.downloadingCount > 0 ? .blue : .green)
            } minimal: {
                Gauge(value: context.state.overallProgress) {
                    Image(systemName: "arrow.down")
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .tint(context.state.downloadingCount > 0 ? .blue : .green)
            }
        }
    }
}

private struct LockScreenLiveActivityView: View {
    let state: TransmissionActivityAttributes.ContentState
    @Environment(\.widgetRenderingMode) private var widgetRenderingMode

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(
                            widgetRenderingMode == .accented
                                ? AnyShapeStyle(.primary.opacity(0.18))
                                : AnyShapeStyle(Color(red: 0.78, green: 0.16, blue: 0.17).gradient)
                        )
                        .frame(width: 28, height: 28)
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                }
                .widgetAccentable()

                VStack(alignment: .leading, spacing: 1) {
                    Text(state.leadTorrentName)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if state.isTurtleMode {
                    Image(systemName: "tortoise.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.cyan)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(.cyan.opacity(0.18), in: Capsule())
                        .widgetAccentable()
                }

                Text("\(Int((state.overallProgress * 100).rounded()))%")
                    .font(.headline.monospacedDigit().weight(.bold))
                    .widgetAccentable()
            }

            ProgressView(value: state.overallProgress)
                .tint(state.downloadingCount > 0 ? .blue : .green)
                .widgetAccentable()

            HStack {
                Label(widgetSpeed(state.downloadSpeedBytesPerSec), systemImage: "arrow.down")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.blue)
                    .widgetAccentable()
                Spacer()
                Label(widgetSpeed(state.uploadSpeedBytesPerSec), systemImage: "arrow.up")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.green)
                    .widgetAccentable()
                if state.leadTorrentETA >= 0 {
                    Spacer()
                    Label(widgetDuration(state.leadTorrentETA), systemImage: "clock")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(14)
    }

    private var subtitle: String {
        if state.activeCount == 1 {
            return state.downloadingCount > 0 ? "Downloading" : "Seeding"
        }
        return "\(state.downloadingCount) downloading • \(state.seedingCount) seeding"
    }
}

private func widgetSpeed(_ bytesPerSec: UInt64) -> String {
    let d = Double(bytesPerSec)
    if d >= 1_000_000_000 { return String(format: "%.1f GB/s", d / 1_000_000_000) }
    if d >= 1_000_000 { return String(format: "%.1f MB/s", d / 1_000_000) }
    if d >= 1_000 { return String(format: "%.0f KB/s", d / 1_000) }
    return "\(bytesPerSec) B/s"
}

private func widgetCompactSpeed(_ bytesPerSec: UInt64) -> String {
    let d = Double(bytesPerSec)
    if d >= 1_000_000 { return String(format: "%.1fM", d / 1_000_000) }
    if d >= 1_000 { return String(format: "%.0fK", d / 1_000) }
    return "\(bytesPerSec)B"
}

private func widgetDuration(_ seconds: Int) -> String {
    let h = seconds / 3600
    let m = (seconds % 3600) / 60
    let s = seconds % 60
    if h > 0 { return "\(h)h \(m)m" }
    if m > 0 { return "\(m)m \(s)s" }
    return "\(s)s"
}
