import SwiftUI

struct TransferRowView: View {
    let item: TorrentItem
    let isSelected: Bool

    @Environment(TransmissionStore.self) private var store

    var body: some View {
        let group = store.group(for: item)
        let isCompact = store.rowStyle == .compact

        VStack(alignment: .leading, spacing: isCompact ? 6 : 9) {
            HStack(alignment: .top, spacing: 10) {
                statusBadge(groupColor: group?.colorPreset.color)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(item.name)
                            .font(isCompact ? .subheadline.weight(.semibold) : .headline)
                            .foregroundStyle(.primary)
                            .lineLimit(isCompact ? 1 : 2)
                            .multilineTextAlignment(.leading)

                        if item.priority != .normal {
                            Image(systemName: item.priority.symbolName)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(item.priority == .high ? TransmissionTheme.accentRed : .secondary)
                        }

                        if item.isPrivate {
                            Image(systemName: "lock.fill")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if !isCompact {
                        HStack(spacing: 6) {
                            if let group {
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(group.colorPreset.color)
                                        .frame(width: 6, height: 6)
                                    Text(group.name)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(group.colorPreset.color.opacity(0.12), in: Capsule())
                                .fixedSize(horizontal: true, vertical: false)
                            }
                            Text(item.progressSummary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }

                Spacer(minLength: 4)

                Button {
                    withAnimation(.snappy) {
                        store.togglePlayPause(item)
                    }
                } label: {
                    Image(systemName: item.status.isActive ? "pause.fill" : "play.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(item.status.isActive ? .primary : item.barColor)
                        .frame(width: 32, height: 32)
                        .glassEffect(.regular.interactive(), in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.status.isActive ? "Pause \(item.name)" : "Resume \(item.name)")
            }

            if store.showPiecesBarInList && item.hasMetadata {
                MiniPiecesBarView(
                    completeness: store.pieceCompleteness(for: item.id, cellCount: 72),
                    tintColor: item.barColor
                )
                .frame(height: isCompact ? 6 : 9)
            } else {
                TransmissionProgressBar(
                    progress: item.displayProgress,
                    color: item.barColor,
                    isCompact: isCompact
                )
            }

            HStack(spacing: 6) {
                Text(item.statusLine)
                    .font(.caption)
                    .foregroundStyle(item.hasError ? TransmissionTheme.errorRed : .secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 4)

                if item.downloadSpeed > 0 || item.uploadSpeed > 0 {
                    HStack(spacing: 8) {
                        if item.downloadSpeed > 0 {
                            Label(TRFormat.compactSpeed(item.downloadSpeed), systemImage: "arrow.down")
                                .font(.caption2.monospacedDigit().weight(.semibold))
                                .foregroundStyle(TransmissionTheme.downloadingBlue)
                        }
                        if item.uploadSpeed > 0 {
                            Label(TRFormat.compactSpeed(item.uploadSpeed), systemImage: "arrow.up")
                                .font(.caption2.monospacedDigit().weight(.semibold))
                                .foregroundStyle(TransmissionTheme.seedingGreen)
                        }
                    }
                    .labelStyle(CompactSpeedLabelStyle())
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(2)
                } else if isCompact {
                    Text(TRFormat.percent(item.displayProgress))
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, isCompact ? 10 : 13)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(isSelected ? TransmissionTheme.accentRed.opacity(0.11) : Color(.secondarySystemGroupedBackground))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(
                            isSelected ? TransmissionTheme.accentRed.opacity(0.45) : Color.primary.opacity(0.06),
                            lineWidth: isSelected ? 1.5 : 0.75
                        )
                }
        }
    }

    private func statusBadge(groupColor: Color?) -> some View {
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(item.barColor.opacity(0.14))
                .frame(width: 36, height: 36)
                .overlay {
                    Image(systemName: iconName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(item.barColor)
                }

            if let groupColor {
                Circle()
                    .fill(groupColor)
                    .frame(width: 10, height: 10)
                    .overlay(Circle().stroke(Color(.secondarySystemGroupedBackground), lineWidth: 1.5))
                    .offset(x: 2, y: 2)
            }
        }
    }

    private var iconName: String {
        if item.hasError { return "exclamationmark.triangle.fill" }
        if !item.hasMetadata { return "link" }
        switch item.status {
        case .checking, .checkWait: return "checkmark.shield.fill"
        case .downloading, .downloadWait: return item.isFolder ? "folder.fill" : "doc.fill"
        case .seeding, .seedWait: return "checkmark.circle.fill"
        case .stopped: return item.isComplete ? "checkmark.circle" : (item.isFolder ? "folder" : "doc")
        }
    }
}

/// Classic Transmission gradient progress bar reimagined for iOS 27.
struct TransmissionProgressBar: View {
    let progress: Double
    let color: Color
    var isCompact: Bool = false

    var body: some View {
        let clamped = max(0, min(1, progress))
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.09))

                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [color.opacity(0.88), color],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: max(clamped > 0 ? 6 : 0, proxy.size.width * clamped))
                    .animation(.smooth(duration: 0.35), value: clamped)
            }
        }
        .frame(height: isCompact ? 5 : 8)
    }
}

private struct CompactSpeedLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 2) {
            configuration.icon
            configuration.title
        }
    }
}
