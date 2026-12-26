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
                    HStack(spacing: 4) {
                        Circle().fill(TransmissionTheme.downloadingBlue).frame(width: 7, height: 7)
                        Text("Down")
                    }
                    HStack(spacing: 4) {
                        Circle().fill(TransmissionTheme.seedingGreen).frame(width: 7, height: 7)
                        Text("Up")
                    }
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            }

            if store.globalSpeedHistory.count >= 2 {
                Chart {
                    ForEach(store.globalSpeedHistory) { sample in
                        AreaMark(
                            x: .value("Time", sample.timestamp),
                            y: .value("Download", Double(sample.downloadBytesPerSec) / 1_000_000.0),
                            series: .value("Series", "DownloadArea"),
                            stacking: .unstacked
                        )
                        .foregroundStyle(
                            LinearGradient(
                                colors: [TransmissionTheme.downloadingBlue.opacity(0.24), TransmissionTheme.downloadingBlue.opacity(0.02)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .interpolationMethod(.catmullRom)

                        LineMark(
                            x: .value("Time", sample.timestamp),
                            y: .value("Download", Double(sample.downloadBytesPerSec) / 1_000_000.0),
                            series: .value("Series", "Download")
                        )
                        .foregroundStyle(TransmissionTheme.downloadingBlue)
                        .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
                        .interpolationMethod(.catmullRom)

                        AreaMark(
                            x: .value("Time", sample.timestamp),
                            y: .value("Upload", Double(sample.uploadBytesPerSec) / 1_000_000.0),
                            series: .value("Series", "UploadArea"),
                            stacking: .unstacked
                        )
                        .foregroundStyle(
                            LinearGradient(
                                colors: [TransmissionTheme.seedingGreen.opacity(0.20), TransmissionTheme.seedingGreen.opacity(0.02)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .interpolationMethod(.catmullRom)

                        LineMark(
                            x: .value("Time", sample.timestamp),
                            y: .value("Upload", Double(sample.uploadBytesPerSec) / 1_000_000.0),
                            series: .value("Series", "Upload")
                        )
                        .foregroundStyle(TransmissionTheme.seedingGreen)
                        .lineStyle(StrokeStyle(lineWidth: 2.0, lineCap: .round))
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

            HStack(spacing: 8) {
                Label("Background Transfers", systemImage: "arrow.down.circle.dotted")
                    .font(.subheadline)
                    .lineLimit(1)
                    .layoutPriority(1)
                Spacer(minLength: 4)
                Text(store.backgroundCoordinator.backgroundStatusSummary)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Divider()

            HStack(spacing: 8) {
                Label("Live Activity", systemImage: "platter.filled.top.and.arrow.up.iphone")
                    .font(.subheadline)
                    .lineLimit(1)
                    .layoutPriority(1)
                Spacer(minLength: 4)
                Text(store.liveActivity.lastStatusNote)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(store.liveActivity.isActivityActive ? TransmissionTheme.seedingGreen : .secondary)
                    .lineLimit(1)
            }

            Divider()

            HStack(spacing: 8) {
                Label("Port Forwarding", systemImage: "network")
                    .font(.subheadline)
                    .lineLimit(1)
                    .layoutPriority(1)
                Spacer(minLength: 4)
                Text(portForwardingLabel)
                    .font(.caption.monospacedDigit().weight(.medium))
                    .foregroundStyle(store.portForwardingState == .mapped ? TransmissionTheme.seedingGreen : .secondary)
                    .lineLimit(1)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var portForwardingLabel: String {
        switch store.portForwardingState {
        case .mapped: "Mapped (Port \(String(store.settings.peerPort)))"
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
            Divider()
            statRow("Uploaded", TRFormat.bytes(stats.uploadedBytes))
            Divider()
            statRow("Share Ratio", TRFormat.ratio(stats.ratio))
            Divider()
            statRow("Time Active", TRFormat.duration(stats.secondsActive))
            Divider()
            statRow("Torrents Added", stats.filesAdded.formatted())
            if stats.sessionCount > 1 {
                Divider()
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
