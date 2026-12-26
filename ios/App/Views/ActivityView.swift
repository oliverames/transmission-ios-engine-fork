import Charts
import SwiftUI

struct ActivityView: View {
    @Environment(TransmissionStore.self) private var store
    @State private var isConfirmingResetStats = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                liveBandwidthCard
                speedChartCard
                systemIntegrationsCard
                statsSection(title: "Current Session", stats: store.sessionStats)
                statsSection(title: "Cumulative (All Sessions)", stats: store.cumulativeStats)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Activity")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Reset Stats", role: .destructive) {
                    isConfirmingResetStats = true
                }
            }
        }
        .confirmationDialog("Reset Cumulative Statistics?", isPresented: $isConfirmingResetStats, titleVisibility: .visible) {
            Button("Reset All Statistics", role: .destructive) {
                store.resetStats()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This clears your all-time downloaded, uploaded, and active time counters in libtransmission.")
        }
    }

    private var liveBandwidthCard: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                speedTile(
                    label: "Download",
                    value: TRFormat.speed(store.totalDownloadSpeed),
                    symbol: "arrow.down.circle.fill",
                    color: TransmissionTheme.downloadingBlue
                )
                speedTile(
                    label: "Upload",
                    value: TRFormat.speed(store.totalUploadSpeed),
                    symbol: "arrow.up.circle.fill",
                    color: TransmissionTheme.seedingGreen
                )
            }

            HStack {
                Button {
                    withAnimation(.snappy) {
                        store.toggleTurtleMode()
                    }
                } label: {
                    Label(
                        store.settings.altSpeedEnabled
                            ? "Turtle Mode Active (\(store.settings.altSpeedDownKBps)↓ / \(store.settings.altSpeedUpKBps)↑ KB/s)"
                            : "Enable Speed Limit Mode",
                        systemImage: store.settings.altSpeedEnabled ? "tortoise.fill" : "tortoise"
                    )
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                .tint(store.settings.altSpeedEnabled ? TransmissionTheme.turtleTeal : .primary)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func speedTile(label: String, value: String, symbol: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(label, systemImage: symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(color)
            Text(value)
                .font(.title3.monospacedDigit().weight(.bold))
                .minimumScaleFactor(0.75)
                .lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var speedChartCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Real-Time Throughput")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                HStack(spacing: 12) {
                    Label("Down", systemImage: "circle.fill")
                        .foregroundStyle(TransmissionTheme.downloadingBlue)
                    Label("Up", systemImage: "circle.fill")
                        .foregroundStyle(TransmissionTheme.seedingGreen)
                }
                .font(.caption2.weight(.semibold))
            }

            if store.globalSpeedHistory.count >= 2 {
                Chart {
                    ForEach(store.globalSpeedHistory) { sample in
                        AreaMark(
                            x: .value("Time", sample.timestamp),
                            y: .value("Download", Double(sample.downloadBytesPerSec) / 1_000_000.0)
                        )
                        .foregroundStyle(TransmissionTheme.downloadingBlue.opacity(0.2))
                        .interpolationMethod(.catmullRom)

                        LineMark(
                            x: .value("Time", sample.timestamp),
                            y: .value("Download", Double(sample.downloadBytesPerSec) / 1_000_000.0)
                        )
                        .foregroundStyle(TransmissionTheme.downloadingBlue)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                        .interpolationMethod(.catmullRom)

                        LineMark(
                            x: .value("Time", sample.timestamp),
                            y: .value("Upload", Double(sample.uploadBytesPerSec) / 1_000_000.0)
                        )
                        .foregroundStyle(TransmissionTheme.seedingGreen)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                        .interpolationMethod(.catmullRom)
                    }
                }
                .chartYAxisLabel("MB/s")
                .chartXAxis(.hidden)
                .frame(height: 170)
            } else {
                Text("Start a transfer to see live bandwidth history.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 110)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var systemIntegrationsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("iOS Background & Live Activity")
                .font(.subheadline.weight(.semibold))

            HStack {
                Label("Background Transfers", systemImage: "arrow.down.circle.dotted")
                    .font(.subheadline)
                Spacer()
                Text(store.backgroundCoordinator.backgroundStatusSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }

            Divider()

            HStack {
                Label("Live Activity", systemImage: "platter.filled.top.and.arrow.up.iphone")
                    .font(.subheadline)
                Spacer()
                Text(store.liveActivity.lastStatusNote)
                    .font(.caption)
                    .foregroundStyle(store.liveActivity.isActivityActive ? TransmissionTheme.seedingGreen : .secondary)
            }

            Divider()

            HStack {
                Label("Port Forwarding", systemImage: "network")
                    .font(.subheadline)
                Spacer()
                Text(portForwardingLabel)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(store.portForwardingState == .mapped ? TransmissionTheme.seedingGreen : .secondary)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var portForwardingLabel: String {
        switch store.portForwardingState {
        case .mapped: "Mapped (Port \(store.settings.peerPort))"
        case .mapping: "Mapping…"
        case .unmapping: "Unmapping…"
        case .error: "Error"
        default: "Unmapped"
        }
    }

    private func statsSection(title: String, stats: SessionStatsModel) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.semibold))
            statRow("Downloaded", TRFormat.bytes(stats.downloadedBytes))
            statRow("Uploaded", TRFormat.bytes(stats.uploadedBytes))
            statRow("Share Ratio", TRFormat.ratio(stats.ratio))
            statRow("Time Active", TRFormat.duration(stats.secondsActive))
            statRow("Torrents Added", stats.filesAdded.formatted())
            if stats.sessionCount > 1 {
                statRow("Sessions Started", stats.sessionCount.formatted())
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func statRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.subheadline.monospacedDigit().weight(.medium))
        }
    }
}
