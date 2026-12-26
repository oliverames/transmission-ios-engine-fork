import ActivityKit
import Foundation

/// Coordinates ActivityKit Live Activities (Lock Screen + Dynamic Island) for active Transmission transfers.
@MainActor
@Observable
final class LiveActivityCoordinator {
    private(set) var isActivityActive = false
    private(set) var lastStatusNote: String = "Idle"

    private var currentActivityID: String?
    private var lastUpdateDate: Date = .distantPast
    private let minimumUpdateInterval: TimeInterval = 1.5

    var isSupportedBySystem: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    func sync(
        enabled: Bool,
        torrents: [TorrentItem],
        totalDownloadSpeed: UInt64,
        totalUploadSpeed: UInt64,
        isTurtleMode: Bool
    ) {
        guard enabled, isSupportedBySystem else {
            if currentActivityID != nil || !Activity<TransmissionActivityAttributes>.activities.isEmpty {
                endActivity()
            }
            lastStatusNote = enabled ? "Live Activities disabled in iOS Settings" : "Disabled"
            return
        }

        let activeTorrents = torrents.filter { $0.status.isActive }
        let downloading = activeTorrents.filter { $0.status == .downloading || $0.status == .downloadWait }
        let seeding = activeTorrents.filter { $0.status == .seeding || $0.status == .seedWait }

        guard !activeTorrents.isEmpty else {
            if currentActivityID != nil || !Activity<TransmissionActivityAttributes>.activities.isEmpty {
                endActivity()
            }
            lastStatusNote = "No active transfers"
            return
        }

        let lead = downloading.max(by: { $0.downloadSpeed < $1.downloadSpeed })
            ?? activeTorrents.first!

        let totalBytes = downloading.reduce(UInt64(0)) { $0 + $1.sizeWhenDone }
        let doneBytes = downloading.reduce(UInt64(0)) {
            $0 + ($1.sizeWhenDone >= $1.leftUntilDone ? ($1.sizeWhenDone - $1.leftUntilDone) : 0)
        }
        let overallProgress: Double = {
            if totalBytes > 0 {
                return Double(doneBytes) / Double(totalBytes)
            }
            return lead.displayProgress
        }()

        let state = TransmissionActivityAttributes.ContentState(
            activeCount: activeTorrents.count,
            downloadingCount: downloading.count,
            seedingCount: seeding.count,
            downloadSpeedBytesPerSec: totalDownloadSpeed,
            uploadSpeedBytesPerSec: totalUploadSpeed,
            overallProgress: overallProgress,
            leadTorrentName: lead.name,
            leadTorrentProgress: lead.displayProgress,
            leadTorrentETA: lead.eta,
            isTurtleMode: isTurtleMode,
            isPaused: false
        )

        if let existingID = currentActivityID ?? Activity<TransmissionActivityAttributes>.activities.first?.id {
            currentActivityID = existingID
            isActivityActive = true
            let now = Date()
            guard now.timeIntervalSince(lastUpdateDate) >= minimumUpdateInterval else { return }
            lastUpdateDate = now
            let staleDate = now.addingTimeInterval(60)
            Task {
                await Self.updateActivity(id: existingID, state: state, staleDate: staleDate)
            }
            lastStatusNote = "Live • \(activeTorrents.count) active"
        } else {
            do {
                let attributes = TransmissionActivityAttributes(sessionStartedAt: .now)
                let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(60))
                let activity = try Activity.request(attributes: attributes, content: content, pushType: nil)
                currentActivityID = activity.id
                isActivityActive = true
                lastUpdateDate = .now
                lastStatusNote = "Live • \(activeTorrents.count) active"
            } catch {
                isActivityActive = false
                lastStatusNote = "Unavailable: \(error.localizedDescription)"
            }
        }
    }

    func endActivity() {
        let targetID = currentActivityID ?? Activity<TransmissionActivityAttributes>.activities.first?.id
        currentActivityID = nil
        isActivityActive = false
        lastStatusNote = "Ended"

        guard let targetID else { return }
        let finalState = TransmissionActivityAttributes.ContentState(
            activeCount: 0,
            downloadingCount: 0,
            seedingCount: 0,
            downloadSpeedBytesPerSec: 0,
            uploadSpeedBytesPerSec: 0,
            overallProgress: 1.0,
            leadTorrentName: "Transfers complete",
            leadTorrentProgress: 1.0,
            leadTorrentETA: -1,
            isTurtleMode: false,
            isPaused: true
        )
        Task {
            await Self.endActivity(id: targetID, finalState: finalState)
        }
    }

    private nonisolated static func updateActivity(
        id: String,
        state: TransmissionActivityAttributes.ContentState,
        staleDate: Date
    ) async {
        guard let activity = Activity<TransmissionActivityAttributes>.activities.first(where: { $0.id == id }) else {
            return
        }
        await activity.update(ActivityContent(state: state, staleDate: staleDate))
    }

    private nonisolated static func endActivity(
        id: String,
        finalState: TransmissionActivityAttributes.ContentState
    ) async {
        guard let activity = Activity<TransmissionActivityAttributes>.activities.first(where: { $0.id == id }) else {
            return
        }
        await activity.end(ActivityContent(state: finalState, staleDate: nil), dismissalPolicy: .immediate)
    }
}
