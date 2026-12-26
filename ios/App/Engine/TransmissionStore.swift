import Compression
import Foundation
import Network
import SwiftUI
import UIKit
import UserNotifications

enum PortCheckStatus: Equatable, Sendable {
    case unknown
    case checking
    case open
    case closed
    case error(String)
}

@MainActor
@Observable
final class TransmissionStore {
    // MARK: - Live State

    private(set) var torrents: [TorrentItem] = []
    private(set) var settings = SessionSettingsModel()
    private(set) var sessionStats = SessionStatsModel()
    private(set) var cumulativeStats = SessionStatsModel()
    private(set) var portForwardingState: TRPortForwardingState = .unmapped
    private(set) var portCheckStatus: PortCheckStatus = .unknown
    private(set) var logEntries: [LogEntryItem] = []
    private(set) var globalSpeedHistory: [SpeedSample] = []
    private(set) var torrentSpeedHistory: [Int: [SpeedSample]] = [:]

    // MARK: - UI & Filter State

    var selectedFilter: TransferFilter = .all
    var selectedGroupFilter: UUID? = nil
    var sortOption: TransferSort = .queueOrder
    var sortAscending: Bool = true
    var searchText: String = ""
    var selectedTorrentID: Int? = nil

    // MARK: - Presentation State

    var pendingAdd: PendingTorrentAdd? = nil
    var activeAlertMessage: String? = nil
    var isUpdatingBlocklist: Bool = false
    var blocklistUpdateStatus: String? = nil
    var isFetchingTorrentURL: Bool = false

    // MARK: - App Preferences (persisted in UserDefaults)

    var rowStyle: TransferRowStyle = .detailed {
        didSet { UserDefaults.standard.set(rowStyle.rawValue, forKey: Keys.rowStyle) }
    }
    var showPiecesBarInList: Bool = false {
        didSet { UserDefaults.standard.set(showPiecesBarInList, forKey: Keys.showPiecesBar) }
    }
    var showAddOptionsSheet: Bool = true {
        didSet { UserDefaults.standard.set(showAddOptionsSheet, forKey: Keys.showAddOptions) }
    }
    var trashSourceTorrentAfterAdd: Bool = false {
        didSet { UserDefaults.standard.set(trashSourceTorrentAfterAdd, forKey: Keys.trashSourceTorrent) }
    }
    var backgroundDownloadsEnabled: Bool = true {
        didSet { UserDefaults.standard.set(backgroundDownloadsEnabled, forKey: Keys.backgroundDownloads) }
    }
    var liveActivitiesEnabled: Bool = true {
        didSet {
            UserDefaults.standard.set(liveActivitiesEnabled, forKey: Keys.liveActivities)
            syncSystemIntegrations()
        }
    }
    var completionNotificationsEnabled: Bool = true {
        didSet {
            UserDefaults.standard.set(completionNotificationsEnabled, forKey: Keys.completionNotifications)
            if completionNotificationsEnabled {
                Task { await requestNotificationPermission() }
            }
        }
    }
    var keepScreenAwakeWhileActive: Bool = false {
        didSet {
            UserDefaults.standard.set(keepScreenAwakeWhileActive, forKey: Keys.keepScreenAwake)
            updateIdleTimer()
        }
    }
    var removeWhenFinishedSeedingDefault: Bool = false {
        didSet { UserDefaults.standard.set(removeWhenFinishedSeedingDefault, forKey: Keys.removeWhenFinishedSeedingDefault) }
    }
    var badgeIconWithActiveCount: Bool = true {
        didSet {
            UserDefaults.standard.set(badgeIconWithActiveCount, forKey: Keys.badgeIconWithActiveCount)
            updateAppBadge()
        }
    }
    var removeWhenFinishedSeedingHashes: Set<String> = [] {
        didSet { UserDefaults.standard.set(Array(removeWhenFinishedSeedingHashes), forKey: Keys.removeWhenFinishedSeedingHashes) }
    }
    var logLevel: LogSeverity = .info {
        didSet {
            UserDefaults.standard.set(logLevel.rawValue, forKey: Keys.logLevel)
            bridge?.setLogLevel(TRLogLevel(rawValue: logLevel.rawValue) ?? .info)
        }
    }

    // MARK: - Transfer Groups (Mac GroupsController parity)

    var groups: [TransferGroup] = [] {
        didSet { saveGroups() }
    }
    /// Maps torrent hashString -> TransferGroup.id
    var torrentGroupAssignments: [String: UUID] = [:] {
        didSet { saveGroupAssignments() }
    }

    // MARK: - Coordinators

    let liveActivity = LiveActivityCoordinator()
    let backgroundCoordinator = BackgroundTransferCoordinator.shared

    // MARK: - Internals

    private var bridge: TRSessionBridge?
    private var pollTask: Task<Void, Never>?
    private let isDemoMode: Bool
    private let maxHistorySamples = 90
    private let maxLogEntries = 1000

    private enum Keys {
        static let rowStyle = "tr.ios.rowStyle"
        static let showPiecesBar = "tr.ios.showPiecesBar"
        static let showAddOptions = "tr.ios.showAddOptions"
        static let trashSourceTorrent = "tr.ios.trashSourceTorrent"
        static let backgroundDownloads = "tr.ios.backgroundDownloads"
        static let liveActivities = "tr.ios.liveActivities"
        static let completionNotifications = "tr.ios.completionNotifications"
        static let keepScreenAwake = "tr.ios.keepScreenAwake"
        static let removeWhenFinishedSeedingDefault = "tr.ios.removeWhenFinishedSeedingDefault"
        static let removeWhenFinishedSeedingHashes = "tr.ios.removeWhenFinishedSeedingHashes"
        static let badgeIconWithActiveCount = "tr.ios.badgeIconWithActiveCount"
        static let logLevel = "tr.ios.logLevel"
        static let groups = "tr.ios.groups"
        static let groupAssignments = "tr.ios.groupAssignments"
    }

    // MARK: - Computed Properties

    var totalDownloadSpeed: UInt64 {
        torrents.reduce(0) { $0 + $1.downloadSpeed }
    }

    var totalUploadSpeed: UInt64 {
        torrents.reduce(0) { $0 + $1.uploadSpeed }
    }

    var activeTorrentCount: Int {
        torrents.filter { $0.status.isActive }.count
    }

    var downloadingTorrentCount: Int {
        torrents.filter { $0.status == .downloading || $0.status == .downloadWait }.count
    }

    var seedingTorrentCount: Int {
        torrents.filter { $0.status == .seeding || $0.status == .seedWait }.count
    }

    var completedTorrentCount: Int {
        torrents.filter { $0.isComplete }.count
    }

    var pausedTorrentCount: Int {
        torrents.filter { $0.status == .stopped }.count
    }

    var errorTorrentCount: Int {
        torrents.filter { $0.hasError }.count
    }

    var hasActiveDownloads: Bool {
        torrents.contains { $0.status == .downloading || $0.status == .downloadWait || $0.status == .checking }
    }

    var transmissionVersion: String {
        TRSessionBridge.shortVersionString
    }

    var transmissionLongVersion: String {
        TRSessionBridge.longVersionString
    }

    var defaultDownloadDirectoryURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return docs.appendingPathComponent("Downloads", isDirectory: true)
    }

    var configDirectoryURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return appSupport.appendingPathComponent("Transmission", isDirectory: true)
    }

    var filteredTorrents: [TorrentItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let filtered = torrents.filter { item in
            // Filter category
            let matchesCategory: Bool = switch selectedFilter {
            case .all: true
            case .active: item.isTransmitting || item.status == .checking
            case .downloading: item.status == .downloading || item.status == .downloadWait
            case .seeding: item.status == .seeding || item.status == .seedWait
            case .paused: item.status == .stopped
            case .completed: item.isComplete
            case .errors: item.hasError
            }
            guard matchesCategory else { return false }

            // Group filter
            if let groupID = selectedGroupFilter {
                guard torrentGroupAssignments[item.hashString] == groupID else { return false }
            }

            // Search query
            if !query.isEmpty {
                let nameMatch = item.name.lowercased().contains(query)
                let hashMatch = item.hashString.lowercased().contains(query)
                let trackerMatch = item.trackerHosts.contains { $0.lowercased().contains(query) }
                guard nameMatch || hashMatch || trackerMatch else { return false }
            }

            return true
        }

        return filtered.sorted { lhs, rhs in
            let ordered: Bool = switch sortOption {
            case .queueOrder:
                lhs.queuePosition != rhs.queuePosition ? lhs.queuePosition < rhs.queuePosition : lhs.id < rhs.id
            case .name:
                lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            case .state:
                lhs.status.rawValue != rhs.status.rawValue
                    ? lhs.status.rawValue > rhs.status.rawValue
                    : lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            case .progress:
                lhs.displayProgress != rhs.displayProgress
                    ? lhs.displayProgress < rhs.displayProgress
                    : lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            case .activity:
                (lhs.downloadSpeed + lhs.uploadSpeed) > (rhs.downloadSpeed + rhs.uploadSpeed)
            case .dateAdded:
                (lhs.addedDate ?? .distantPast) > (rhs.addedDate ?? .distantPast)
            case .size:
                lhs.totalSize > rhs.totalSize
            case .ratio:
                lhs.uploadRatio > rhs.uploadRatio
            }
            return sortAscending ? ordered : !ordered
        }
    }

    // MARK: - Init & Lifecycle

    init(demoMode: Bool = ProcessInfo.processInfo.arguments.contains("--ui-testing-demo")) {
        self.isDemoMode = demoMode
        loadPreferences()
        backgroundCoordinator.attach(store: self)

        if demoMode {
            populateDemoFixtures()
            startPolling()
        } else {
            startEngine()
        }
    }

    private func loadPreferences() {
        let ud = UserDefaults.standard
        if let raw = ud.string(forKey: Keys.rowStyle), let style = TransferRowStyle(rawValue: raw) {
            rowStyle = style
        }
        if ud.object(forKey: Keys.showPiecesBar) != nil {
            showPiecesBarInList = ud.bool(forKey: Keys.showPiecesBar)
        }
        if ud.object(forKey: Keys.showAddOptions) != nil {
            showAddOptionsSheet = ud.bool(forKey: Keys.showAddOptions)
        }
        if ud.object(forKey: Keys.trashSourceTorrent) != nil {
            trashSourceTorrentAfterAdd = ud.bool(forKey: Keys.trashSourceTorrent)
        }
        if ud.object(forKey: Keys.backgroundDownloads) != nil {
            backgroundDownloadsEnabled = ud.bool(forKey: Keys.backgroundDownloads)
        }
        if ud.object(forKey: Keys.liveActivities) != nil {
            liveActivitiesEnabled = ud.bool(forKey: Keys.liveActivities)
        }
        if ud.object(forKey: Keys.completionNotifications) != nil {
            completionNotificationsEnabled = ud.bool(forKey: Keys.completionNotifications)
        }
        if ud.object(forKey: Keys.keepScreenAwake) != nil {
            keepScreenAwakeWhileActive = ud.bool(forKey: Keys.keepScreenAwake)
        }
        if ud.object(forKey: Keys.removeWhenFinishedSeedingDefault) != nil {
            removeWhenFinishedSeedingDefault = ud.bool(forKey: Keys.removeWhenFinishedSeedingDefault)
        }
        if ud.object(forKey: Keys.badgeIconWithActiveCount) != nil {
            badgeIconWithActiveCount = ud.bool(forKey: Keys.badgeIconWithActiveCount)
        }
        if let hashes = ud.stringArray(forKey: Keys.removeWhenFinishedSeedingHashes) {
            removeWhenFinishedSeedingHashes = Set(hashes)
        }
        if ud.object(forKey: Keys.logLevel) != nil, let lvl = LogSeverity(rawValue: ud.integer(forKey: Keys.logLevel)) {
            logLevel = lvl
        }
        if let data = ud.data(forKey: Keys.groups), let decoded = try? JSONDecoder().decode([TransferGroup].self, from: data) {
            groups = decoded
        } else {
            groups = [
                TransferGroup(name: "Linux ISOs", colorPreset: .blue, usesCustomSubfolder: true, customSubfolder: "Linux"),
                TransferGroup(name: "Open Media", colorPreset: .green, usesCustomSubfolder: true, customSubfolder: "Media"),
                TransferGroup(name: "Archives", colorPreset: .orange)
            ]
        }
        if let data = ud.data(forKey: Keys.groupAssignments),
           let decoded = try? JSONDecoder().decode([String: UUID].self, from: data) {
            torrentGroupAssignments = decoded
        }
    }

    private func saveGroups() {
        if let data = try? JSONEncoder().encode(groups) {
            UserDefaults.standard.set(data, forKey: Keys.groups)
        }
    }

    private func saveGroupAssignments() {
        if let data = try? JSONEncoder().encode(torrentGroupAssignments) {
            UserDefaults.standard.set(data, forKey: Keys.groupAssignments)
        }
    }

    private func startEngine() {
        let sessionBridge = TRSessionBridge(
            configDir: configDirectoryURL.path,
            downloadDir: defaultDownloadDirectoryURL.path
        )

        sessionBridge.onTorrentCompleted = { [weak self] torrentId, completeness, wasRunning in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.refreshSnapshot()
                if wasRunning, completeness != .leech, let item = self.torrents.first(where: { $0.id == torrentId }) {
                    self.postCompletionNotification(for: item)
                }
            }
        }

        sessionBridge.onMetadataRetrieved = { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshSnapshot()
            }
        }

        sessionBridge.onRatioLimitHit = { [weak self] torrentId in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.handleFinishedSeeding(torrentId: torrentId)
            }
        }

        sessionBridge.onIdleLimitHit = { [weak self] torrentId in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.handleFinishedSeeding(torrentId: torrentId)
            }
        }

        sessionBridge.onAltSpeedChanged = { [weak self] active, _ in
            Task { @MainActor [weak self] in
                self?.settings.altSpeedEnabled = active
                self?.syncSystemIntegrations()
            }
        }

        sessionBridge.onRPCChanged = { [weak self] in
            Task { @MainActor [weak self] in
                self?.refreshSnapshot()
            }
        }

        guard sessionBridge.start() else {
            activeAlertMessage = "Failed to initialize libtransmission session."
            return
        }

        sessionBridge.setLogLevel(TRLogLevel(rawValue: logLevel.rawValue) ?? .info)
        self.bridge = sessionBridge
        self.settings = SessionSettingsModel(snapshot: sessionBridge.sessionSettings())
        refreshSnapshot()
        startPolling()
    }

    func saveSessionState() {
        bridge?.saveSettings()
    }

    func shutdownEngine() {
        pollTask?.cancel()
        pollTask = nil
        liveActivity.endActivity()
        bridge?.stop(withTimeout: 3.0)
    }

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { break }
                self?.refreshSnapshot()
            }
        }
    }

    func refreshSnapshot() {
        if isDemoMode {
            tickDemoTelemetry()
            syncSystemIntegrations()
            return
        }

        guard let bridge else { return }

        let snapshots = bridge.allTorrents()
        torrents = snapshots.map { TorrentItem(snapshot: $0) }
        sessionStats = SessionStatsModel(snapshot: bridge.sessionStats())
        cumulativeStats = SessionStatsModel(snapshot: bridge.cumulativeStats())
        portForwardingState = bridge.portForwardingState()

        let now = Date()
        let sample = SpeedSample(
            timestamp: now,
            downloadBytesPerSec: totalDownloadSpeed,
            uploadBytesPerSec: totalUploadSpeed
        )
        globalSpeedHistory.append(sample)
        if globalSpeedHistory.count > maxHistorySamples {
            globalSpeedHistory.removeFirst(globalSpeedHistory.count - maxHistorySamples)
        }

        for item in torrents {
            var arr = torrentSpeedHistory[item.id] ?? []
            arr.append(SpeedSample(timestamp: now, downloadBytesPerSec: item.downloadSpeed, uploadBytesPerSec: item.uploadSpeed))
            if arr.count > maxHistorySamples {
                arr.removeFirst(arr.count - maxHistorySamples)
            }
            torrentSpeedHistory[item.id] = arr
        }

        let newLogs = bridge.drainLogMessages().map { LogEntryItem(snapshot: $0) }
        if !newLogs.isEmpty {
            logEntries.append(contentsOf: newLogs)
            if logEntries.count > maxLogEntries {
                logEntries.removeFirst(logEntries.count - maxLogEntries)
            }
        }

        syncSystemIntegrations()
        updateIdleTimer()
        updateAppBadge()
    }

    private func handleFinishedSeeding(torrentId: Int) {
        refreshSnapshot()
        if let item = torrents.first(where: { $0.id == torrentId }),
           shouldRemoveWhenFinishedSeeding(for: item) {
            removeTorrent(torrentId, deleteLocalData: false)
        }
    }

    func shouldRemoveWhenFinishedSeeding(for item: TorrentItem) -> Bool {
        removeWhenFinishedSeedingHashes.contains(item.hashString)
    }

    func setRemoveWhenFinishedSeeding(_ enabled: Bool, for item: TorrentItem) {
        if enabled {
            removeWhenFinishedSeedingHashes.insert(item.hashString)
        } else {
            removeWhenFinishedSeedingHashes.remove(item.hashString)
        }
    }

    private func updateAppBadge() {
        let count = badgeIconWithActiveCount ? downloadingTorrentCount : 0
        Task {
            try? await UNUserNotificationCenter.current().setBadgeCount(count)
        }
    }

    private func syncSystemIntegrations() {
        liveActivity.sync(
            enabled: liveActivitiesEnabled,
            torrents: torrents,
            totalDownloadSpeed: totalDownloadSpeed,
            totalUploadSpeed: totalUploadSpeed,
            isTurtleMode: settings.altSpeedEnabled
        )

        let activeDownloads = torrents.filter { $0.status == .downloading || $0.status == .downloadWait }
        backgroundCoordinator.ensureContinuedProcessingIfNeeded(
            enabled: backgroundDownloadsEnabled,
            activeDownloads: activeDownloads,
            totalDownloadSpeed: totalDownloadSpeed
        )
    }

    private func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = keepScreenAwakeWhileActive && activeTorrentCount > 0
    }

    func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .background:
            saveSessionState()
            backgroundCoordinator.handleSceneDidEnterBackground(
                enabled: backgroundDownloadsEnabled,
                hasActiveTransfers: activeTorrentCount > 0
            )
        case .active:
            backgroundCoordinator.handleSceneDidBecomeActive()
            refreshSnapshot()
        case .inactive:
            saveSessionState()
        @unknown default:
            break
        }
    }

    // MARK: - URL & File Opening (Magnet Links + .torrent Files)

    func handleIncomingURL(_ url: URL) {
        if url.scheme?.lowercased() == "magnet" {
            prepareAddMagnet(url.absoluteString)
            return
        }

        if url.isFileURL {
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed { url.stopAccessingSecurityScopedResource() }
            }
            do {
                let data = try Data(contentsOf: url)
                prepareAddTorrentData(data, sourceURL: url)
            } catch {
                activeAlertMessage = "Could not open torrent file: \(error.localizedDescription)"
            }
            return
        }

        if let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
            Task { await fetchAndPrepareTorrentURL(url.absoluteString) }
        }
    }

    func prepareAddTorrentData(_ data: Data, sourceURL: URL? = nil) {
        let preview: TRMetainfoPreview
        do {
            preview = try TRSessionBridge.inspectTorrentData(data)
        } catch {
            activeAlertMessage = error.localizedDescription
            return
        }

        let pending = PendingTorrentAdd(
            data: data,
            magnetLink: nil,
            sourceFileURL: sourceURL,
            name: preview.name,
            hashString: preview.hashString,
            totalSize: preview.totalSize,
            pieceCount: preview.pieceCount,
            pieceSize: preview.pieceSize,
            isPrivate: preview.isPrivate,
            comment: preview.comment,
            creator: preview.creator,
            trackers: preview.trackers,
            files: preview.files.map {
                PendingTorrentAdd.PendingTorrentFile(id: Int($0.index), path: $0.path, length: $0.length)
            }
        )

        if showAddOptionsSheet {
            pendingAdd = pending
        } else {
            let autoGroup = autoAssignedGroup(name: pending.name, trackers: pending.trackers)
            confirmAdd(
                pending,
                unwantedFileIndexes: [],
                groupID: autoGroup?.id,
                priority: .normal,
                startImmediately: settings.startAddedTorrents,
                trashSourceFile: trashSourceTorrentAfterAdd
            )
        }
    }

    func prepareAddMagnet(_ rawMagnet: String) {
        let trimmed = rawMagnet.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let preview: TRMetainfoPreview
        do {
            preview = try TRSessionBridge.inspectMagnetLink(trimmed)
        } catch {
            activeAlertMessage = error.localizedDescription
            return
        }

        let pending = PendingTorrentAdd(
            data: nil,
            magnetLink: trimmed,
            sourceFileURL: nil,
            name: preview.name,
            hashString: preview.hashString,
            totalSize: 0,
            pieceCount: 0,
            pieceSize: 0,
            isPrivate: false,
            comment: "",
            creator: "",
            trackers: preview.trackers,
            files: []
        )

        if showAddOptionsSheet {
            pendingAdd = pending
        } else {
            let autoGroup = autoAssignedGroup(name: pending.name, trackers: pending.trackers)
            confirmAdd(
                pending,
                unwantedFileIndexes: [],
                groupID: autoGroup?.id,
                priority: .normal,
                startImmediately: settings.startAddedTorrents,
                trashSourceFile: false
            )
        }
    }

    func fetchAndPrepareTorrentURL(_ rawURL: String) async {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("magnet:") {
            prepareAddMagnet(trimmed)
            return
        }
        guard let url = URL(string: trimmed) else {
            activeAlertMessage = "Please enter a valid http, https, or magnet URL."
            return
        }

        isFetchingTorrentURL = true
        defer { isFetchingTorrentURL = false }

        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                activeAlertMessage = "Server returned HTTP \(http.statusCode)."
                return
            }
            prepareAddTorrentData(data)
        } catch {
            activeAlertMessage = "Download failed: \(error.localizedDescription)"
        }
    }

    func clipboardMagnetOrTorrentURL() -> String? {
        guard let text = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else {
            return nil
        }
        let lower = text.lowercased()
        if lower.hasPrefix("magnet:?") || (lower.hasPrefix("http") && lower.contains(".torrent")) {
            return text
        }
        return nil
    }

    func autoAssignedGroup(name: String, trackers: [String]) -> TransferGroup? {
        groups.first { $0.matchesAutoAssign(name: name, trackers: trackers) }
    }

    func downloadDirectory(forGroupID groupID: UUID?) -> String {
        let base = settings.downloadDir.isEmpty ? defaultDownloadDirectoryURL.path : settings.downloadDir
        guard let groupID,
              let group = groups.first(where: { $0.id == groupID }),
              group.usesCustomSubfolder else {
            return base
        }
        let cleaned = group.customSubfolder.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard !cleaned.isEmpty else { return base }
        return (base as NSString).appendingPathComponent(cleaned)
    }

    func confirmAdd(
        _ pending: PendingTorrentAdd,
        unwantedFileIndexes: Set<Int>,
        groupID: UUID?,
        priority: TorrentPriorityLevel,
        startImmediately: Bool,
        trashSourceFile: Bool
    ) {
        let targetDir = downloadDirectory(forGroupID: groupID)
        let trPriority = TRPriority(rawValue: priority.rawValue) ?? .normal

        if isDemoMode {
            let nextID = (torrents.map(\.id).max() ?? 0) + 1
            let item = TorrentItem(
                id: nextID,
                hashString: pending.hashString.isEmpty ? UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased() : pending.hashString,
                name: pending.name,
                downloadDir: targetDir,
                currentDir: targetDir,
                status: startImmediately ? .downloading : .stopped,
                priority: priority,
                isPrivate: pending.isPrivate,
                hasMetadata: pending.magnetLink == nil,
                totalSize: pending.totalSize,
                sizeWhenDone: pending.totalSize,
                leftUntilDone: pending.totalSize,
                percentComplete: 0,
                percentDone: 0,
                queuePosition: torrents.count,
                trackerHosts: pending.trackers
            )
            torrents.append(item)
            if let groupID {
                torrentGroupAssignments[item.hashString] = groupID
            }
            pendingAdd = nil
            return
        }

        guard let bridge else { return }
        var duplicateName: NSString?
        var nsError: NSError?
        let addedID: Int

        if let data = pending.data {
            let indexSet = IndexSet(unwantedFileIndexes)
            addedID = bridge.addTorrentData(
                data,
                downloadDir: targetDir,
                paused: !startImmediately,
                priority: trPriority,
                unwantedFileIndexes: indexSet.isEmpty ? nil : indexSet,
                duplicateName: &duplicateName,
                error: &nsError
            )
        } else if let magnet = pending.magnetLink {
            addedID = bridge.addMagnetLink(
                magnet,
                downloadDir: targetDir,
                paused: !startImmediately,
                priority: trPriority,
                duplicateName: &duplicateName,
                error: &nsError
            )
        } else {
            return
        }

        pendingAdd = nil

        if addedID < 0 {
            if let dup = duplicateName {
                activeAlertMessage = "\"\(dup)\" is already in your transfer list."
            } else {
                activeAlertMessage = nsError?.localizedDescription ?? "Could not add torrent."
            }
            return
        }

        if let groupID, !pending.hashString.isEmpty {
            torrentGroupAssignments[pending.hashString] = groupID
        }
        if removeWhenFinishedSeedingDefault, !pending.hashString.isEmpty {
            removeWhenFinishedSeedingHashes.insert(pending.hashString)
        }

        if trashSourceFile, let sourceURL = pending.sourceFileURL {
            try? FileManager.default.removeItem(at: sourceURL)
        }

        selectedTorrentID = addedID
        refreshSnapshot()
    }

    // MARK: - Torrent Controls

    func startTorrent(_ id: Int) {
        if isDemoMode {
            mutateDemoTorrent(id) { $0.withStatus(.downloading) }
            return
        }
        bridge?.startTorrent(id)
        refreshSnapshot()
    }

    func startTorrentNow(_ id: Int) {
        if isDemoMode {
            mutateDemoTorrent(id) { $0.withStatus(.downloading) }
            return
        }
        bridge?.startTorrentNow(id)
        refreshSnapshot()
    }

    func stopTorrent(_ id: Int) {
        if isDemoMode {
            mutateDemoTorrent(id) { $0.withStatus(.stopped) }
            return
        }
        bridge?.stopTorrent(id)
        refreshSnapshot()
    }

    func togglePlayPause(_ item: TorrentItem) {
        if item.status.isActive {
            stopTorrent(item.id)
        } else {
            startTorrent(item.id)
        }
    }

    func startAll() {
        for item in torrents where !item.status.isActive {
            startTorrent(item.id)
        }
    }

    func pauseAll() {
        for item in torrents where item.status.isActive {
            stopTorrent(item.id)
        }
    }

    func resumeWaiting() {
        for item in torrents where item.status == .downloadWait || item.status == .seedWait {
            startTorrentNow(item.id)
        }
    }

    func clearCompleted() {
        let completed = torrents.filter { $0.isComplete && ($0.status == .stopped || $0.isFinished) }
        for item in completed {
            removeTorrent(item.id, deleteLocalData: false)
        }
    }

    func verifyTorrent(_ id: Int) {
        if isDemoMode {
            mutateDemoTorrent(id) { $0.withStatus(.checking) }
            return
        }
        bridge?.verifyTorrent(id)
        refreshSnapshot()
    }

    func reannounceTorrent(_ id: Int) {
        bridge?.reannounceTorrent(id)
    }

    func removeTorrent(_ id: Int, deleteLocalData: Bool) {
        if let item = torrents.first(where: { $0.id == id }) {
            torrentGroupAssignments.removeValue(forKey: item.hashString)
        }
        if selectedTorrentID == id {
            selectedTorrentID = nil
        }
        torrents.removeAll { $0.id == id }
        if isDemoMode {
            return
        }
        bridge?.removeTorrent(id, deleteLocalData: deleteLocalData)
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            self?.refreshSnapshot()
        }
    }

    func renameTorrent(_ id: Int, oldPath: String, newName: String) async -> String? {
        guard let bridge else { return nil }
        return await withCheckedContinuation { continuation in
            bridge.renameTorrent(id, oldPath: oldPath, newName: newName) { [weak self] success, message in
                Task { @MainActor in
                    self?.refreshSnapshot()
                    continuation.resume(returning: success ? nil : (message ?? "Rename failed."))
                }
            }
        }
    }

    func moveTorrent(_ id: Int, toSubfolder subfolder: String, moveData: Bool) {
        let base = settings.downloadDir.isEmpty ? defaultDownloadDirectoryURL.path : settings.downloadDir
        let trimmed = subfolder.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let destination = trimmed.isEmpty ? base : (base as NSString).appendingPathComponent(trimmed)
        bridge?.moveTorrent(id, toDirectory: destination, moveData: moveData)
        refreshSnapshot()
    }

    func setQueuePosition(_ position: Int, for id: Int) {
        bridge?.setQueuePosition(UInt(max(0, position)), forTorrent: id)
        refreshSnapshot()
    }

    func reorderQueue(orderedIDs: [Int]) {
        for (idx, torrentID) in orderedIDs.enumerated() {
            bridge?.setQueuePosition(UInt(idx), forTorrent: torrentID)
        }
        refreshSnapshot()
    }

    func setPriority(_ priority: TorrentPriorityLevel, for id: Int) {
        bridge?.setPriority(TRPriority(rawValue: priority.rawValue) ?? .normal, forTorrent: id)
        refreshSnapshot()
    }

    func setSequentialDownload(_ enabled: Bool, for id: Int) {
        bridge?.setSequentialDownload(enabled, forTorrent: id)
        refreshSnapshot()
    }

    func setGroup(_ groupID: UUID?, for item: TorrentItem) {
        if let groupID {
            torrentGroupAssignments[item.hashString] = groupID
        } else {
            torrentGroupAssignments.removeValue(forKey: item.hashString)
        }
    }

    func group(for item: TorrentItem) -> TransferGroup? {
        guard let id = torrentGroupAssignments[item.hashString] else { return nil }
        return groups.first { $0.id == id }
    }

    // MARK: - Inspector Queries & Mutations

    func files(for torrentID: Int) -> [TorrentFileItem] {
        if isDemoMode { return demoFiles(for: torrentID) }
        return bridge?.files(forTorrentId: torrentID).map { TorrentFileItem(snapshot: $0) } ?? []
    }

    func trackers(for torrentID: Int) -> [TorrentTrackerItem] {
        if isDemoMode { return demoTrackers(for: torrentID) }
        return bridge?.trackers(forTorrentId: torrentID).map { TorrentTrackerItem(snapshot: $0) } ?? []
    }

    func peers(for torrentID: Int) -> [TorrentPeerItem] {
        if isDemoMode { return demoPeers(for: torrentID) }
        return bridge?.peers(forTorrentId: torrentID).map { TorrentPeerItem(snapshot: $0) } ?? []
    }

    func webSeeds(for torrentID: Int) -> [TorrentWebSeedItem] {
        bridge?.webSeeds(forTorrentId: torrentID).map { TorrentWebSeedItem(snapshot: $0) } ?? []
    }

    func pieceCompleteness(for torrentID: Int, cellCount: Int) -> [Float] {
        if isDemoMode { return demoPieceCompleteness(for: torrentID, count: cellCount) }
        return bridge?.pieceCompleteness(forTorrentId: torrentID, cellCount: cellCount).map(\.floatValue) ?? []
    }

    func pieceAvailability(for torrentID: Int, cellCount: Int) -> [Int8] {
        if isDemoMode { return demoPieceAvailability(for: torrentID, count: cellCount) }
        return bridge?.pieceAvailability(forTorrentId: torrentID, cellCount: cellCount).map(\.int8Value) ?? []
    }

    func fileURL(for torrentID: Int, fileIndex: Int) -> URL? {
        guard let path = bridge?.filePath(forTorrentId: torrentID, fileIndex: UInt(fileIndex)) else { return nil }
        let url = URL(fileURLWithPath: path)
        return FileManager.default.fileExists(atPath: path) ? url : nil
    }

    func torrentFileURL(for torrentID: Int) -> URL? {
        guard let path = bridge?.torrentFilePath(forTorrentId: torrentID) else { return nil }
        let url = URL(fileURLWithPath: path)
        return FileManager.default.fileExists(atPath: path) ? url : nil
    }

    func magnetLink(for torrentID: Int) -> String {
        if isDemoMode, let item = torrents.first(where: { $0.id == torrentID }) {
            return "magnet:?xt=urn:btih:\(item.hashString)&dn=\(item.name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? item.name)"
        }
        return bridge?.magnetLink(forTorrentId: torrentID) ?? ""
    }

    func trackerListString(for torrentID: Int) -> String {
        bridge?.trackerListString(forTorrentId: torrentID) ?? ""
    }

    func setTrackerList(_ text: String, for torrentID: Int) -> Bool {
        let ok = bridge?.setTrackerList(text, forTorrent: torrentID) ?? false
        refreshSnapshot()
        return ok
    }

    func addTracker(_ url: String, for torrentID: Int) -> Bool {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let existing = trackerListString(for: torrentID).trimmingCharacters(in: .whitespacesAndNewlines)
        let updated = existing.isEmpty ? trimmed : "\(existing)\n\n\(trimmed)"
        return setTrackerList(updated, for: torrentID)
    }

    func setFilesWanted(_ indexes: [Int], wanted: Bool, for torrentID: Int) {
        bridge?.setFileIndexes(IndexSet(indexes), wanted: wanted, forTorrent: torrentID)
        refreshSnapshot()
    }

    func setFilesPriority(_ indexes: [Int], priority: TorrentPriorityLevel, for torrentID: Int) {
        bridge?.setFileIndexes(IndexSet(indexes), priority: TRPriority(rawValue: priority.rawValue) ?? .normal, forTorrent: torrentID)
        refreshSnapshot()
    }

    func setDownloadLimit(kbps: Int, enabled: Bool, for torrentID: Int) {
        bridge?.setDownloadLimitKBps(UInt(max(0, kbps)), enabled: enabled, forTorrent: torrentID)
        refreshSnapshot()
    }

    func setUploadLimit(kbps: Int, enabled: Bool, for torrentID: Int) {
        bridge?.setUploadLimitKBps(UInt(max(0, kbps)), enabled: enabled, forTorrent: torrentID)
        refreshSnapshot()
    }

    func setUsesSessionLimits(_ uses: Bool, for torrentID: Int) {
        bridge?.setUsesSessionLimits(uses, forTorrent: torrentID)
        refreshSnapshot()
    }

    func setRatioLimit(mode: Int, limit: Double, for torrentID: Int) {
        bridge?.setRatioMode(TRRatioMode(rawValue: mode) ?? .global, limit: limit, forTorrent: torrentID)
        refreshSnapshot()
    }

    func setIdleLimit(mode: Int, minutes: Int, for torrentID: Int) {
        bridge?.setIdleMode(TRIdleMode(rawValue: mode) ?? .global, minutes: UInt(max(0, minutes)), forTorrent: torrentID)
        refreshSnapshot()
    }

    func setPeerLimit(_ limit: Int, for torrentID: Int) {
        bridge?.setPeerLimit(UInt(max(1, limit)), forTorrent: torrentID)
        refreshSnapshot()
    }

    // MARK: - Session Settings, Turtle, Port Check & Blocklist

    func applySettings(_ updated: SessionSettingsModel) {
        settings = updated
        if let bridge {
            bridge.applySessionSettings(updated.toSnapshot())
            settings = SessionSettingsModel(snapshot: bridge.sessionSettings())
        }
        syncSystemIntegrations()
    }

    func toggleTurtleMode() {
        settings.altSpeedEnabled.toggle()
        bridge?.setAltSpeedEnabled(settings.altSpeedEnabled)
        bridge?.saveSettings()
        syncSystemIntegrations()
    }

    func randomizePeerPort() {
        if let bridge {
            let port = bridge.randomizePeerPort()
            settings.peerPort = Int(port)
            bridge.saveSettings()
        } else {
            settings.peerPort = Int.random(in: 49152...65535)
        }
        portCheckStatus = .unknown
    }

    func checkPeerPortOpen() async {
        let port = settings.peerPort
        portCheckStatus = .checking
        guard let url = URL(string: "https://portcheck.transmissionbt.com/\(port)") else {
            portCheckStatus = .error("Invalid port")
            return
        }
        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            let (data, _) = try await URLSession.shared.data(for: request)
            let body = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if body == "1" {
                portCheckStatus = .open
            } else if body == "0" {
                portCheckStatus = .closed
            } else {
                portCheckStatus = .error("Unexpected response")
            }
        } catch {
            portCheckStatus = .error(error.localizedDescription)
        }
    }

    func updateBlocklist() async {
        let urlString = settings.blocklistURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: urlString), !urlString.isEmpty else {
            blocklistUpdateStatus = "Enter a valid blocklist URL first."
            return
        }
        isUpdatingBlocklist = true
        blocklistUpdateStatus = "Downloading blocklist…"
        defer { isUpdatingBlocklist = false }

        do {
            let (rawData, response) = try await URLSession.shared.data(from: url)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                blocklistUpdateStatus = "HTTP error \(http.statusCode)"
                return
            }

            let decodedData = Self.decompressGzipIfNeeded(rawData) ?? rawData
            let tmpURL = FileManager.default.temporaryDirectory.appendingPathComponent("tr-blocklist-\(UUID().uuidString).txt")
            try decodedData.write(to: tmpURL)
            defer { try? FileManager.default.removeItem(at: tmpURL) }

            if let bridge {
                let count = bridge.importBlocklist(fromFile: tmpURL.path)
                if count >= 0 {
                    settings.blocklistRuleCount = count
                    blocklistUpdateStatus = "Updated: \(count.formatted()) rules"
                } else {
                    blocklistUpdateStatus = "Could not parse blocklist format."
                }
            }
        } catch {
            blocklistUpdateStatus = "Failed: \(error.localizedDescription)"
        }
    }

    func resetStats() {
        bridge?.resetStats()
        refreshSnapshot()
    }

    func clearLogs() {
        logEntries.removeAll()
    }

    func localLANAddress() -> String? {
        var address: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = ptr {
            let flags = Int32(current.pointee.ifa_flags)
            let addr = current.pointee.ifa_addr
            if (flags & (IFF_UP | IFF_RUNNING | IFF_LOOPBACK)) == (IFF_UP | IFF_RUNNING),
               let addr,
               addr.pointee.sa_family == UInt8(AF_INET) {
                let name = String(cString: current.pointee.ifa_name)
                var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let nullIndex = hostname.firstIndex(of: 0) ?? hostname.count
                    let utf8Bytes = hostname[..<nullIndex].map { UInt8(bitPattern: $0) }
                    let ip = String(decoding: utf8Bytes, as: UTF8.self)
                    if name == "en0" {
                        return ip
                    }
                    address = ip
                }
            }
            ptr = current.pointee.ifa_next
        }
        return address
    }

    // MARK: - Notifications

    func requestNotificationPermission() async {
        let center = UNUserNotificationCenter.current()
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    private func postCompletionNotification(for item: TorrentItem) {
        guard completionNotificationsEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = "Download Complete"
        content.body = "\(item.name) (\(TRFormat.bytes(item.sizeWhenDone)))"
        content.sound = .default

        let request = UNNotificationRequest(identifier: "tr-done-\(item.hashString)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    // MARK: - Gzip helper for Blocklists

    private static func decompressGzipIfNeeded(_ data: Data) -> Data? {
        guard data.count > 10, data[0] == 0x1F, data[1] == 0x8B else {
            return nil
        }
        // Strip standard RFC 1952 gzip header to expose raw deflate stream for Apple Compression
        var offset = 10
        let flags = data[3]
        if (flags & 0x04) != 0 { // FEXTRA
            guard offset + 2 <= data.count else { return nil }
            let xlen = Int(data[offset]) | (Int(data[offset + 1]) << 8)
            offset += 2 + xlen
        }
        if (flags & 0x08) != 0 { // FNAME
            while offset < data.count && data[offset] != 0 { offset += 1 }
            offset += 1
        }
        if (flags & 0x10) != 0 { // FCOMMENT
            while offset < data.count && data[offset] != 0 { offset += 1 }
            offset += 1
        }
        if (flags & 0x02) != 0 { // FHCRC
            offset += 2
        }
        guard offset < data.count - 8 else { return nil }
        let deflated = data.subdata(in: offset..<(data.count - 8))
        return try? (deflated as NSData).decompressed(using: .zlib) as Data
    }

    // MARK: - Isolated UI-Testing Demo Fixtures (only active when launched with --ui-testing-demo)

    private func populateDemoFixtures() {
        let linuxGroupID = groups.first?.id
        let mediaGroupID = groups.dropFirst().first?.id

        torrents = [
            TorrentItem(
                id: 1,
                hashString: "a8e19d44f60c321b5c9f11a084e19b31c4f0d921",
                name: "Ubuntu 26.04.1 LTS Desktop (ARM64)",
                comment: "Official Ubuntu 26.04 LTS ARM64 ISO image",
                creator: "mktorrent 1.1",
                downloadDir: defaultDownloadDirectoryURL.path,
                currentDir: defaultDownloadDirectoryURL.path,
                status: .downloading,
                priority: .high,
                isFolder: false,
                totalSize: 5_242_880_000,
                sizeWhenDone: 5_242_880_000,
                leftUntilDone: 1_625_292_800,
                desiredAvailable: 1_625_292_800,
                haveValid: 3_617_587_200,
                downloadedEver: 3_622_000_000,
                uploadedEver: 980_450_000,
                pieceSize: 524_288,
                pieceCount: 10_000,
                fileCount: 3,
                trackerCount: 2,
                percentComplete: 0.69,
                percentDone: 0.69,
                uploadRatio: 0.27,
                downloadSpeed: 14_820_000,
                uploadSpeed: 1_240_000,
                eta: 109,
                queuePosition: 0,
                peersConnected: 42,
                peersSendingToUs: 19,
                peersGettingFromUs: 6,
                peersFromIncoming: 4,
                peersFromTracker: 18,
                peersFromDHT: 11,
                peersFromPEX: 9,
                addedDate: .now.addingTimeInterval(-1800),
                secondsDownloading: 840,
                trackerHosts: ["torrent.ubuntu.com:443", "ipv6.torrent.ubuntu.com:443"]
            ),
            TorrentItem(
                id: 2,
                hashString: "b4c28f01e29d44a72f1900c8a47b6e12c38f9910",
                name: "Blender Open Movie: Wing It! (4K ProRes)",
                comment: "Blender Studio Open Movie, Creative Commons Attribution 4.0",
                creator: "Transmission 4.2.0",
                downloadDir: defaultDownloadDirectoryURL.path,
                currentDir: defaultDownloadDirectoryURL.path,
                status: .seeding,
                priority: .normal,
                isFolder: true,
                totalSize: 2_890_000_000,
                sizeWhenDone: 2_890_000_000,
                leftUntilDone: 0,
                haveValid: 2_890_000_000,
                downloadedEver: 2_890_000_000,
                uploadedEver: 4_768_500_000,
                pieceSize: 1_048_576,
                pieceCount: 2756,
                fileCount: 5,
                trackerCount: 2,
                percentComplete: 1.0,
                percentDone: 1.0,
                seedRatioPercentDone: 0.82,
                uploadRatio: 1.65,
                downloadSpeed: 0,
                uploadSpeed: 3_420_000,
                eta: -1,
                queuePosition: 1,
                peersConnected: 18,
                peersSendingToUs: 0,
                peersGettingFromUs: 11,
                peersFromIncoming: 7,
                peersFromTracker: 6,
                peersFromPEX: 5,
                addedDate: .now.addingTimeInterval(-86400),
                doneDate: .now.addingTimeInterval(-82000),
                secondsDownloading: 1200,
                secondsSeeding: 14200,
                trackerHosts: ["tracker.opentrackr.org:1337"]
            ),
            TorrentItem(
                id: 3,
                hashString: "c91d44028e3a77b5e1092a34f67890ab12345678",
                name: "Fedora Workstation 44 Live (aarch64)",
                comment: "Fedora Project Official Release",
                creator: "Transmission 4.2.0",
                downloadDir: defaultDownloadDirectoryURL.path,
                currentDir: defaultDownloadDirectoryURL.path,
                status: .checking,
                priority: .normal,
                isFolder: false,
                totalSize: 2_310_000_000,
                sizeWhenDone: 2_310_000_000,
                leftUntilDone: 924_000_000,
                haveValid: 1_386_000_000,
                pieceSize: 262_144,
                pieceCount: 8812,
                fileCount: 1,
                trackerCount: 1,
                percentComplete: 0.60,
                percentDone: 0.60,
                recheckProgress: 0.44,
                uploadRatio: 0.12,
                queuePosition: 2,
                addedDate: .now.addingTimeInterval(-4200),
                trackerHosts: ["torrent.fedoraproject.org:6969"]
            ),
            TorrentItem(
                id: 4,
                hashString: "d1029384756abcdeffedcba0123456789abcdef0",
                name: "Wikimedia Kiwix English Wikipedia (No Images)",
                comment: "Offline encyclopedia ZIM archive",
                creator: "Kiwix",
                downloadDir: defaultDownloadDirectoryURL.path,
                currentDir: defaultDownloadDirectoryURL.path,
                status: .stopped,
                priority: .low,
                isFolder: false,
                totalSize: 54_200_000_000,
                sizeWhenDone: 54_200_000_000,
                leftUntilDone: 35_230_000_000,
                haveValid: 18_970_000_000,
                downloadedEver: 18_970_000_000,
                uploadedEver: 5_100_000_000,
                pieceSize: 4_194_304,
                pieceCount: 12922,
                fileCount: 2,
                trackerCount: 1,
                percentComplete: 0.35,
                percentDone: 0.35,
                uploadRatio: 0.27,
                queuePosition: 3,
                addedDate: .now.addingTimeInterval(-259200),
                trackerHosts: ["download.kiwix.org:443"]
            )
        ]

        if let linuxGroupID {
            torrentGroupAssignments[torrents[0].hashString] = linuxGroupID
            torrentGroupAssignments[torrents[2].hashString] = linuxGroupID
        }
        if let mediaGroupID {
            torrentGroupAssignments[torrents[1].hashString] = mediaGroupID
        }

        sessionStats = SessionStatsModel(ratio: 1.48, uploadedBytes: 5_748_950_000, downloadedBytes: 3_880_000_000, filesAdded: 4, sessionCount: 1, secondsActive: 5420)
        cumulativeStats = SessionStatsModel(ratio: 1.92, uploadedBytes: 148_200_000_000, downloadedBytes: 77_180_000_000, filesAdded: 37, sessionCount: 19, secondsActive: 184_200)
        portForwardingState = .mapped
        portCheckStatus = .open

        let now = Date()
        globalSpeedHistory = (0..<30).map { idx in
            let wave = sin(Double(idx) * 0.35)
            return SpeedSample(
                timestamp: now.addingTimeInterval(Double(idx - 30)),
                downloadBytesPerSec: UInt64(12_000_000 + wave * 3_500_000),
                uploadBytesPerSec: UInt64(4_100_000 + cos(Double(idx) * 0.25) * 900_000)
            )
        }
        torrentSpeedHistory[1] = globalSpeedHistory

        logEntries = [
            LogEntryItem(level: .info, timestamp: now.addingTimeInterval(-120), name: "Transmission", message: "Transmission 4.2.0-dev started on iOS 27"),
            LogEntryItem(level: .info, timestamp: now.addingTimeInterval(-95), name: "Port Forwarding", message: "Mapped peer port 51413 via UPnP"),
            LogEntryItem(level: .info, timestamp: now.addingTimeInterval(-42), name: "Ubuntu 26.04.1 LTS Desktop (ARM64)", message: "Connected to 42 peers (19 sending, 6 receiving)"),
            LogEntryItem(level: .info, timestamp: now.addingTimeInterval(-18), name: "Blender Open Movie: Wing It!", message: "Tracker announce succeeded (142 seeders, 23 leechers)")
        ]
    }

    private func tickDemoTelemetry() {
        let now = Date()
        let jitterDown = UInt64(Int64(14_500_000) + Int64.random(in: -900_000...1_200_000))
        let jitterUp = UInt64(Int64(4_400_000) + Int64.random(in: -400_000...600_000))
        globalSpeedHistory.append(SpeedSample(timestamp: now, downloadBytesPerSec: jitterDown, uploadBytesPerSec: jitterUp))
        if globalSpeedHistory.count > maxHistorySamples {
            globalSpeedHistory.removeFirst()
        }
        torrentSpeedHistory[1] = globalSpeedHistory
    }

    private func mutateDemoTorrent(_ id: Int, transform: (TorrentItem) -> TorrentItem) {
        if let idx = torrents.firstIndex(where: { $0.id == id }) {
            torrents[idx] = transform(torrents[idx])
        }
    }

    private func demoFiles(for id: Int) -> [TorrentFileItem] {
        switch id {
        case 2:
            return [
                TorrentFileItem(id: 0, name: "Wing It! 4K/WingIt_4K_ProRes.mov", length: 2_650_000_000, have: 2_650_000_000, progress: 1.0, priority: .high, wanted: true),
                TorrentFileItem(id: 1, name: "Wing It! 4K/Subtitles/English.srt", length: 42_000, have: 42_000, progress: 1.0, priority: .normal, wanted: true),
                TorrentFileItem(id: 2, name: "Wing It! 4K/Subtitles/French.srt", length: 44_000, have: 44_000, progress: 1.0, priority: .normal, wanted: true),
                TorrentFileItem(id: 3, name: "Wing It! 4K/Artwork/Poster_4K.png", length: 18_400_000, have: 18_400_000, progress: 1.0, priority: .normal, wanted: true),
                TorrentFileItem(id: 4, name: "Wing It! 4K/README_LICENSE.txt", length: 8_200, have: 8_200, progress: 1.0, priority: .low, wanted: true)
            ]
        default:
            return [
                TorrentFileItem(id: 0, name: "ubuntu-26.04.1-desktop-arm64.iso", length: 5_242_000_000, have: 3_617_000_000, progress: 0.69, priority: .high, wanted: true),
                TorrentFileItem(id: 1, name: "SHA256SUMS", length: 1_024, have: 1_024, progress: 1.0, priority: .normal, wanted: true),
                TorrentFileItem(id: 2, name: "SHA256SUMS.gpg", length: 833, have: 833, progress: 1.0, priority: .normal, wanted: true)
            ]
        }
    }

    private func demoTrackers(for _: Int) -> [TorrentTrackerItem] {
        [
            TorrentTrackerItem(id: 1, tier: 0, announceURL: "https://torrent.ubuntu.com/announce", hostAndPort: "torrent.ubuntu.com:443", siteName: "ubuntu", lastAnnounceResult: "Success", announceState: 1, hasAnnounced: true, lastAnnounceSucceeded: true, seederCount: 1842, leecherCount: 214, downloadCount: 84_210, lastAnnouncePeerCount: 50),
            TorrentTrackerItem(id: 2, tier: 1, announceURL: "https://ipv6.torrent.ubuntu.com/announce", hostAndPort: "ipv6.torrent.ubuntu.com:443", siteName: "ubuntu", lastAnnounceResult: "Success", announceState: 1, hasAnnounced: true, isBackup: true, lastAnnounceSucceeded: true, seederCount: 612, leecherCount: 74, downloadCount: 19_410, lastAnnouncePeerCount: 30)
        ]
    }

    private func demoPeers(for _: Int) -> [TorrentPeerItem] {
        [
            TorrentPeerItem(address: "185.125.190.42", port: 51413, clientName: "Transmission 4.1.0", flagString: "D E H", progress: 1.0, rateToClient: 5_420_000, rateToPeer: 0, isEncrypted: true, isUTP: true, isSeed: true),
            TorrentPeerItem(address: "91.189.91.83", port: 51413, clientName: "Transmission 4.2.0", flagString: "D U E X", progress: 0.84, rateToClient: 3_810_000, rateToPeer: 620_000, isEncrypted: true, isUTP: true),
            TorrentPeerItem(address: "2001:67c:1562::18", port: 6881, clientName: "qBittorrent 5.1.0", flagString: "D E", progress: 1.0, rateToClient: 3_120_000, rateToPeer: 0, isEncrypted: true, isUTP: false, isSeed: true),
            TorrentPeerItem(address: "172.64.155.19", port: 51413, clientName: "Deluge 2.2.0", flagString: "U E I", progress: 0.42, rateToClient: 410_000, rateToPeer: 620_000, isEncrypted: true, isUTP: true, isIncoming: true)
        ]
    }

    private func demoPieceCompleteness(for id: Int, count: Int) -> [Float] {
        let pct: Float = id == 2 ? 1.0 : (id == 1 ? 0.69 : 0.35)
        return (0..<count).map { idx in
            let norm = Float(idx) / Float(max(1, count))
            if norm < pct - 0.1 { return 1.0 }
            if norm < pct + 0.12 { return (idx % 3 == 0) ? 1.0 : ((idx % 2 == 0) ? 0.55 : 0.0) }
            return 0.0
        }
    }

    private func demoPieceAvailability(for id: Int, count: Int) -> [Int8] {
        let completeness = demoPieceCompleteness(for: id, count: count)
        return completeness.enumerated().map { idx, val in
            if val >= 1.0 { return -1 }
            return Int8(2 + (idx * 7) % 10)
        }
    }
}

private extension TorrentItem {
    func withStatus(_ newStatus: TorrentStatusKind) -> TorrentItem {
        TorrentItem(
            id: id, hashString: hashString, name: name, comment: comment, creator: creator,
            source: source, downloadDir: downloadDir, currentDir: currentDir, errorString: errorString,
            status: newStatus, errorType: errorType, priority: priority, isPrivate: isPrivate,
            isFolder: isFolder, hasMetadata: hasMetadata, isFinished: isFinished, isStalled: isStalled,
            isSequentialDownload: isSequentialDownload, canManualAnnounce: canManualAnnounce,
            totalSize: totalSize, sizeWhenDone: sizeWhenDone, leftUntilDone: leftUntilDone,
            desiredAvailable: desiredAvailable, haveValid: haveValid, haveUnchecked: haveUnchecked,
            downloadedEver: downloadedEver, uploadedEver: uploadedEver, corruptEver: corruptEver,
            pieceSize: pieceSize, pieceCount: pieceCount, fileCount: fileCount, trackerCount: trackerCount,
            webSeedCount: webSeedCount, percentComplete: percentComplete, percentDone: percentDone,
            metadataPercentComplete: metadataPercentComplete, recheckProgress: recheckProgress,
            seedRatioPercentDone: seedRatioPercentDone, uploadRatio: uploadRatio,
            downloadSpeed: newStatus == .downloading ? max(downloadSpeed, 2_400_000) : 0,
            uploadSpeed: newStatus == .seeding ? max(uploadSpeed, 850_000) : 0,
            eta: eta, etaIdle: etaIdle, queuePosition: queuePosition, peersConnected: peersConnected,
            peersSendingToUs: peersSendingToUs, peersGettingFromUs: peersGettingFromUs,
            webSeedsSendingToUs: webSeedsSendingToUs, addedDate: addedDate, doneDate: doneDate,
            activityDate: activityDate, dateCreated: dateCreated,
            secondsDownloading: secondsDownloading, secondsSeeding: secondsSeeding,
            usesDownloadLimit: usesDownloadLimit, downloadLimitKBps: downloadLimitKBps,
            usesUploadLimit: usesUploadLimit, uploadLimitKBps: uploadLimitKBps,
            usesSessionLimits: usesSessionLimits, ratioMode: ratioMode, ratioLimit: ratioLimit,
            idleMode: idleMode, idleLimitMinutes: idleLimitMinutes, peerLimit: peerLimit,
            trackerHosts: trackerHosts
        )
    }
}
