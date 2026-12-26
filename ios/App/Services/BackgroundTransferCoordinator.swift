import BackgroundTasks
import Foundation
import UIKit

/// Coordinates iOS 27 background downloads using BGContinuedProcessingTask (iOS 26+/27),
/// BGProcessingTask, BGAppRefreshTask, and short-term UIApplication background task assertions.
@MainActor
@Observable
final class BackgroundTransferCoordinator {
    static let shared = BackgroundTransferCoordinator()

    static let refreshTaskIdentifier = "org.transmissionbt.transmission.ios.refresh"
    static let processingTaskIdentifier = "org.transmissionbt.transmission.ios.processing"
    static let continuedTaskPrefix = "org.transmissionbt.transmission.ios.transfer"

    private(set) var isContinuedTaskRunning = false
    private(set) var backgroundStatusSummary: String = "Standby"
    private(set) var lastScheduledAt: Date?

    private var activeContinuedTask: BGContinuedProcessingTask?
    private var activeContinuedTaskIdentifier: String?
    private var uiBackgroundTaskID: UIBackgroundTaskIdentifier = .invalid
    private weak var store: TransmissionStore?

    private init() {}

    func attach(store: TransmissionStore) {
        self.store = store
    }

    /// Must be called during application launch before `didFinishLaunchingWithOptions` returns.
    func registerBackgroundTasks() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.refreshTaskIdentifier, using: nil) { task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            Task { @MainActor in
                await Self.shared.handleAppRefresh(refreshTask)
            }
        }

        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.processingTaskIdentifier, using: nil) { task in
            guard let processingTask = task as? BGProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            Task { @MainActor in
                await Self.shared.handleBackgroundProcessing(processingTask)
            }
        }
    }

    /// Requests an iOS 26/27 Continued Processing Task so user-initiated downloads keep running in background.
    func ensureContinuedProcessingIfNeeded(enabled: Bool, activeDownloads: [TorrentItem], totalDownloadSpeed: UInt64) {
        guard enabled else {
            finishContinuedTask(success: true)
            backgroundStatusSummary = "Background downloads disabled"
            return
        }

        guard !activeDownloads.isEmpty else {
            finishContinuedTask(success: true)
            backgroundStatusSummary = "Standby"
            return
        }

        if let task = activeContinuedTask {
            updateContinuedTaskProgress(task, downloads: activeDownloads, totalDownloadSpeed: totalDownloadSpeed)
            return
        }

        guard activeContinuedTaskIdentifier == nil else { return }

        let taskID = "\(Self.continuedTaskPrefix).\(UUID().uuidString.prefix(8))"
        let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: taskID, using: nil) { task in
            guard let continuedTask = task as? BGContinuedProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            Task { @MainActor in
                Self.shared.handleContinuedProcessing(continuedTask)
            }
        }
        guard registered else {
            backgroundStatusSummary = "Background continued processing unavailable"
            return
        }

        let title = activeDownloads.count == 1
            ? activeDownloads[0].name
            : "Downloading \(activeDownloads.count) transfers"
        let subtitle = "↓ \(TRFormat.compactSpeed(totalDownloadSpeed))"

        let request = BGContinuedProcessingTaskRequest(
            identifier: taskID,
            title: title,
            subtitle: subtitle
        )
        request.strategy = .queue
        request.requiredResources = []

        activeContinuedTaskIdentifier = taskID
        lastScheduledAt = .now
        backgroundStatusSummary = "Active continued background transfer"

        Task {
            do {
                try await BGTaskScheduler.shared.submitTaskRequest(request)
            } catch {
                await MainActor.run {
                    if self.activeContinuedTaskIdentifier == taskID {
                        self.activeContinuedTaskIdentifier = nil
                    }
                    self.backgroundStatusSummary = "Fallback background mode"
                }
            }
        }
    }

    func handleSceneDidEnterBackground(enabled: Bool, hasActiveTransfers: Bool) {
        guard enabled, hasActiveTransfers else { return }

        scheduleBackgroundProcessing()
        scheduleAppRefresh()

        if uiBackgroundTaskID == .invalid {
            uiBackgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "TransmissionTransfers") { [weak self] in
                Task { @MainActor in
                    self?.endUIBackgroundAssertion()
                }
            }
        }
    }

    func handleSceneDidBecomeActive() {
        endUIBackgroundAssertion()
    }

    private func endUIBackgroundAssertion() {
        if uiBackgroundTaskID != .invalid {
            UIApplication.shared.endBackgroundTask(uiBackgroundTaskID)
            uiBackgroundTaskID = .invalid
        }
    }

    private func handleContinuedProcessing(_ task: BGContinuedProcessingTask) {
        activeContinuedTask = task
        isContinuedTaskRunning = true
        backgroundStatusSummary = "Running in background"

        task.expirationHandler = { [weak self] in
            Task { @MainActor in
                self?.store?.saveSessionState()
                self?.finishContinuedTask(success: true)
                self?.scheduleBackgroundProcessing()
            }
        }

        if let store {
            let active = store.torrents.filter { $0.status == .downloading || $0.status == .downloadWait }
            updateContinuedTaskProgress(task, downloads: active, totalDownloadSpeed: store.totalDownloadSpeed)
        }
    }

    private func updateContinuedTaskProgress(
        _ task: BGContinuedProcessingTask,
        downloads: [TorrentItem],
        totalDownloadSpeed: UInt64
    ) {
        let totalBytes = downloads.reduce(UInt64(0)) { $0 + $1.sizeWhenDone }
        let doneBytes = downloads.reduce(UInt64(0)) {
            $0 + ($1.sizeWhenDone >= $1.leftUntilDone ? ($1.sizeWhenDone - $1.leftUntilDone) : 0)
        }

        task.progress.totalUnitCount = 1000
        let fraction = totalBytes > 0 ? Double(doneBytes) / Double(totalBytes) : 0
        task.progress.completedUnitCount = Int64(max(0, min(1000, Int(fraction * 1000.0))))

        let title = downloads.count == 1
            ? downloads[0].name
            : "Downloading \(downloads.count) transfers"
        let subtitle = "\(TRFormat.percent(fraction)) • ↓ \(TRFormat.compactSpeed(totalDownloadSpeed))"
        task.updateTitle(title, subtitle: subtitle)
    }

    private func finishContinuedTask(success: Bool) {
        if let task = activeContinuedTask {
            task.setTaskCompleted(success: success)
            activeContinuedTask = nil
        }
        activeContinuedTaskIdentifier = nil
        isContinuedTaskRunning = false
    }

    private func scheduleBackgroundProcessing() {
        let request = BGProcessingTaskRequest(identifier: Self.processingTaskIdentifier)
        request.requiresNetworkConnectivity = true
        request.requiresExternalPower = false
        request.earliestBeginDate = Date(timeIntervalSinceNow: 60)
        lastScheduledAt = .now
        Task {
            try? await BGTaskScheduler.shared.submitTaskRequest(request)
        }
    }

    private func scheduleAppRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTaskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        Task {
            try? await BGTaskScheduler.shared.submitTaskRequest(request)
        }
    }

    private func handleAppRefresh(_ task: BGAppRefreshTask) async {
        scheduleAppRefresh()
        store?.refreshSnapshot()
        try? await Task.sleep(for: .seconds(5))
        store?.refreshSnapshot()
        store?.saveSessionState()
        task.setTaskCompleted(success: true)
    }

    private func handleBackgroundProcessing(_ task: BGProcessingTask) async {
        var expired = false
        task.expirationHandler = {
            expired = true
        }

        // Allow libtransmission's background thread to transfer while iOS grants processing time.
        let deadline = Date().addingTimeInterval(25)
        while !expired, Date() < deadline {
            store?.refreshSnapshot()
            let stillActive = store?.torrents.contains(where: { $0.status == .downloading }) ?? false
            if !stillActive {
                break
            }
            try? await Task.sleep(for: .seconds(2))
        }

        store?.saveSessionState()
        if let store, store.torrents.contains(where: { $0.status == .downloading }) {
            scheduleBackgroundProcessing()
        }
        task.setTaskCompleted(success: !expired)
    }
}
