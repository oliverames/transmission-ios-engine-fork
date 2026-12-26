import Foundation
import SwiftUI

// MARK: - Transfer Status & Enums

enum TorrentStatusKind: Int, Hashable, Sendable {
    case stopped = 0
    case checkWait = 1
    case checking = 2
    case downloadWait = 3
    case downloading = 4
    case seedWait = 5
    case seeding = 6

    var label: String {
        switch self {
        case .stopped: "Paused"
        case .checkWait: "Queued to Verify"
        case .checking: "Verifying"
        case .downloadWait: "Queued to Download"
        case .downloading: "Downloading"
        case .seedWait: "Queued to Seed"
        case .seeding: "Seeding"
        }
    }

    var isActive: Bool {
        self != .stopped
    }
}

enum TorrentPriorityLevel: Int, CaseIterable, Identifiable, Hashable, Sendable {
    case low = -1
    case normal = 0
    case high = 1

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .low: "Low"
        case .normal: "Normal"
        case .high: "High"
        }
    }

    var symbolName: String {
        switch self {
        case .low: "arrow.down"
        case .normal: "minus"
        case .high: "arrow.up"
        }
    }
}

enum TransferFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case active = "Active"
    case downloading = "Downloading"
    case seeding = "Seeding"
    case paused = "Paused"
    case completed = "Completed"
    case errors = "Errors"

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .all: "tray.full"
        case .active: "bolt.fill"
        case .downloading: "arrow.down.circle.fill"
        case .seeding: "arrow.up.circle.fill"
        case .paused: "pause.circle.fill"
        case .completed: "checkmark.circle.fill"
        case .errors: "exclamationmark.triangle.fill"
        }
    }
}

enum TransferSort: String, CaseIterable, Identifiable, Sendable {
    case queueOrder = "Queue Order"
    case name = "Name"
    case state = "State"
    case progress = "Progress"
    case activity = "Activity"
    case dateAdded = "Date Added"
    case size = "Size"
    case ratio = "Ratio"

    var id: String { rawValue }
}

enum TransferRowStyle: String, CaseIterable, Identifiable, Sendable {
    case detailed = "Detailed"
    case compact = "Compact"

    var id: String { rawValue }
}

// MARK: - Transfer Groups (Mac GroupsController parity)

enum GroupColorPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case red, orange, yellow, green, teal, blue, indigo, purple, pink, gray

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .teal: .teal
        case .blue: .blue
        case .indigo: .indigo
        case .purple: .purple
        case .pink: .pink
        case .gray: .gray
        }
    }

    var title: String { rawValue.capitalized }
}

enum GroupRuleField: String, CaseIterable, Identifiable, Codable, Sendable {
    case name = "Name"
    case tracker = "Tracker"

    var id: String { rawValue }
}

enum GroupRuleOperator: String, CaseIterable, Identifiable, Codable, Sendable {
    case contains = "Contains"
    case startsWith = "Starts With"
    case endsWith = "Ends With"
    case equals = "Equals"

    var id: String { rawValue }

    func matches(value: String, pattern: String) -> Bool {
        let lhs = value.lowercased()
        let rhs = pattern.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !rhs.isEmpty else { return false }
        switch self {
        case .contains: return lhs.contains(rhs)
        case .startsWith: return lhs.hasPrefix(rhs)
        case .endsWith: return lhs.hasSuffix(rhs)
        case .equals: return lhs == rhs
        }
    }
}

struct GroupAutoAssignRule: Identifiable, Codable, Hashable, Sendable {
    var id: UUID = UUID()
    var field: GroupRuleField = .name
    var op: GroupRuleOperator = .contains
    var value: String = ""

    func matches(name: String, trackers: [String]) -> Bool {
        switch field {
        case .name:
            return op.matches(value: name, pattern: value)
        case .tracker:
            return trackers.contains { op.matches(value: $0, pattern: value) }
        }
    }
}

struct TransferGroup: Identifiable, Codable, Hashable, Sendable {
    var id: UUID = UUID()
    var name: String
    var colorPreset: GroupColorPreset
    var usesCustomSubfolder: Bool = false
    var customSubfolder: String = ""
    var usesAutoAssignRules: Bool = false
    var matchAllRules: Bool = false
    var rules: [GroupAutoAssignRule] = []

    func matchesAutoAssign(name: String, trackers: [String]) -> Bool {
        guard usesAutoAssignRules, !rules.isEmpty else { return false }
        if matchAllRules {
            return rules.allSatisfy { $0.matches(name: name, trackers: trackers) }
        } else {
            return rules.contains { $0.matches(name: name, trackers: trackers) }
        }
    }
}

// MARK: - Core Torrent Value Model

struct TorrentItem: Identifiable, Hashable, Sendable {
    let id: Int
    let hashString: String
    let name: String
    let comment: String
    let creator: String
    let source: String
    let downloadDir: String
    let currentDir: String
    let errorString: String

    let status: TorrentStatusKind
    let errorType: Int
    let priority: TorrentPriorityLevel
    let isPrivate: Bool
    let isFolder: Bool
    let hasMetadata: Bool
    let isFinished: Bool
    let isStalled: Bool
    let isSequentialDownload: Bool
    let canManualAnnounce: Bool

    let totalSize: UInt64
    let sizeWhenDone: UInt64
    let leftUntilDone: UInt64
    let desiredAvailable: UInt64
    let haveValid: UInt64
    let haveUnchecked: UInt64
    let downloadedEver: UInt64
    let uploadedEver: UInt64
    let corruptEver: UInt64
    let pieceSize: UInt32
    let pieceCount: UInt32
    let fileCount: Int
    let trackerCount: Int
    let webSeedCount: Int

    let percentComplete: Double
    let percentDone: Double
    let metadataPercentComplete: Double
    let recheckProgress: Double
    let seedRatioPercentDone: Double
    let uploadRatio: Double

    let downloadSpeed: UInt64
    let uploadSpeed: UInt64
    let eta: Int
    let etaIdle: Int
    let queuePosition: Int

    let peersConnected: Int
    let peersSendingToUs: Int
    let peersGettingFromUs: Int
    let webSeedsSendingToUs: Int

    let peersFromIncoming: Int
    let peersFromLPD: Int
    let peersFromTracker: Int
    let peersFromDHT: Int
    let peersFromPEX: Int
    let peersFromResume: Int
    let peersFromLTEP: Int

    let addedDate: Date?
    let doneDate: Date?
    let activityDate: Date?
    let dateCreated: Date?
    let secondsDownloading: Int
    let secondsSeeding: Int

    let usesDownloadLimit: Bool
    let downloadLimitKBps: Int
    let usesUploadLimit: Bool
    let uploadLimitKBps: Int
    let usesSessionLimits: Bool
    let ratioMode: Int
    let ratioLimit: Double
    let idleMode: Int
    let idleLimitMinutes: Int
    let peerLimit: Int
    let trackerHosts: [String]

    var isMagnetPending: Bool { !hasMetadata }
    var hasError: Bool { errorType != 0 && !errorString.isEmpty }
    var isComplete: Bool { leftUntilDone == 0 && hasMetadata && sizeWhenDone > 0 }
    var isTransmitting: Bool { downloadSpeed > 0 || uploadSpeed > 0 }

    var displayProgress: Double {
        switch status {
        case .checking, .checkWait:
            return recheckProgress
        default:
            if !hasMetadata {
                return metadataPercentComplete
            }
            return percentDone
        }
    }

    var barColor: Color {
        if hasError && errorType >= 2 {
            return TransmissionTheme.errorRed
        }
        switch status {
        case .stopped:
            return isFinished ? TransmissionTheme.ratioSeedLightGreen : TransmissionTheme.pausedGray
        case .checkWait, .checking:
            return TransmissionTheme.checkingYellow
        case .downloadWait, .downloading:
            return TransmissionTheme.downloadingBlue
        case .seedWait, .seeding:
            return seedRatioPercentDone < 1.0 && ratioMode != 2
                ? TransmissionTheme.ratioSeedLightGreen
                : TransmissionTheme.seedingGreen
        }
    }

    var statusLine: String {
        if hasError {
            return errorString
        }
        if !hasMetadata && status.isActive {
            return "Fetching magnet metadata (\(TRFormat.percent(metadataPercentComplete)))"
        }
        switch status {
        case .stopped:
            if isFinished {
                return "Seeding complete • Ratio \(TRFormat.ratio(uploadRatio))"
            }
            return isComplete ? "Paused • Completed" : "Paused • \(TRFormat.percent(percentDone))"
        case .checkWait:
            return "Waiting to verify local data"
        case .checking:
            return "Verifying local data (\(TRFormat.percent(recheckProgress)))"
        case .downloadWait:
            return "Queued to download (#\(queuePosition + 1))"
        case .downloading:
            let sources = peersSendingToUs + webSeedsSendingToUs
            let etaText = eta >= 0 ? " • \(TRFormat.eta(eta)) left" : ""
            return "Downloading from \(sources) of \(peersConnected) peers\(etaText)"
        case .seedWait:
            return "Queued to seed (#\(queuePosition + 1))"
        case .seeding:
            let ratioText = "Ratio \(TRFormat.ratio(uploadRatio))"
            return "Seeding to \(peersGettingFromUs) of \(peersConnected) peers • \(ratioText)"
        }
    }

    var progressSummary: String {
        if !hasMetadata {
            return "Magnet link"
        }
        let have = sizeWhenDone >= leftUntilDone ? (sizeWhenDone - leftUntilDone) : haveValid
        if isComplete {
            return "\(TRFormat.bytes(sizeWhenDone)), uploaded \(TRFormat.bytes(uploadedEver)) (Ratio \(TRFormat.ratio(uploadRatio)))"
        }
        return "\(TRFormat.bytes(have)) of \(TRFormat.bytes(sizeWhenDone)) (\(TRFormat.percent(percentDone)))"
    }

    init(snapshot s: TRTorrentSnapshot) {
        id = s.torrentId
        hashString = s.hashString
        name = s.name
        comment = s.comment
        creator = s.creator
        source = s.source
        downloadDir = s.downloadDir
        currentDir = s.currentDir
        errorString = s.errorString
        status = TorrentStatusKind(rawValue: s.activity.rawValue) ?? .stopped
        errorType = s.errorType.rawValue
        priority = TorrentPriorityLevel(rawValue: s.priority.rawValue) ?? .normal
        isPrivate = s.isPrivate
        isFolder = s.isFolder
        hasMetadata = s.hasMetadata
        isFinished = s.isFinished
        isStalled = s.isStalled
        isSequentialDownload = s.isSequentialDownload
        canManualAnnounce = s.canManualAnnounce
        totalSize = s.totalSize
        sizeWhenDone = s.sizeWhenDone
        leftUntilDone = s.leftUntilDone
        desiredAvailable = s.desiredAvailable
        haveValid = s.haveValid
        haveUnchecked = s.haveUnchecked
        downloadedEver = s.downloadedEver
        uploadedEver = s.uploadedEver
        corruptEver = s.corruptEver
        pieceSize = s.pieceSize
        pieceCount = s.pieceCount
        fileCount = Int(s.fileCount)
        trackerCount = Int(s.trackerCount)
        webSeedCount = Int(s.webSeedCount)
        percentComplete = s.percentComplete
        percentDone = s.percentDone
        metadataPercentComplete = s.metadataPercentComplete
        recheckProgress = s.recheckProgress
        seedRatioPercentDone = s.seedRatioPercentDone
        uploadRatio = s.uploadRatio
        downloadSpeed = s.downloadSpeedBytesPerSec
        uploadSpeed = s.uploadSpeedBytesPerSec
        eta = s.eta
        etaIdle = s.etaIdle
        queuePosition = Int(s.queuePosition)
        peersConnected = s.peersConnected
        peersSendingToUs = s.peersSendingToUs
        peersGettingFromUs = s.peersGettingFromUs
        webSeedsSendingToUs = s.webSeedsSendingToUs
        peersFromIncoming = s.peersFromIncoming
        peersFromLPD = s.peersFromLPD
        peersFromTracker = s.peersFromTracker
        peersFromDHT = s.peersFromDHT
        peersFromPEX = s.peersFromPEX
        peersFromResume = s.peersFromResume
        peersFromLTEP = s.peersFromLTEP
        addedDate = s.addedDate
        doneDate = s.doneDate
        activityDate = s.activityDate
        dateCreated = s.dateCreated
        secondsDownloading = s.secondsDownloading
        secondsSeeding = s.secondsSeeding
        usesDownloadLimit = s.usesDownloadLimit
        downloadLimitKBps = Int(s.downloadLimitKBps)
        usesUploadLimit = s.usesUploadLimit
        uploadLimitKBps = Int(s.uploadLimitKBps)
        usesSessionLimits = s.usesSessionLimits
        ratioMode = s.ratioMode.rawValue
        ratioLimit = s.ratioLimit
        idleMode = s.idleMode.rawValue
        idleLimitMinutes = Int(s.idleLimitMinutes)
        peerLimit = Int(s.peerLimit)
        trackerHosts = s.trackerHosts
    }

    init(
        id: Int,
        hashString: String,
        name: String,
        comment: String = "",
        creator: String = "",
        source: String = "",
        downloadDir: String = "",
        currentDir: String = "",
        errorString: String = "",
        status: TorrentStatusKind,
        errorType: Int = 0,
        priority: TorrentPriorityLevel = .normal,
        isPrivate: Bool = false,
        isFolder: Bool = true,
        hasMetadata: Bool = true,
        isFinished: Bool = false,
        isStalled: Bool = false,
        isSequentialDownload: Bool = false,
        canManualAnnounce: Bool = true,
        totalSize: UInt64,
        sizeWhenDone: UInt64,
        leftUntilDone: UInt64,
        desiredAvailable: UInt64 = 0,
        haveValid: UInt64 = 0,
        haveUnchecked: UInt64 = 0,
        downloadedEver: UInt64 = 0,
        uploadedEver: UInt64 = 0,
        corruptEver: UInt64 = 0,
        pieceSize: UInt32 = 262_144,
        pieceCount: UInt32 = 100,
        fileCount: Int = 1,
        trackerCount: Int = 1,
        webSeedCount: Int = 0,
        percentComplete: Double,
        percentDone: Double,
        metadataPercentComplete: Double = 1.0,
        recheckProgress: Double = 0,
        seedRatioPercentDone: Double = 0,
        uploadRatio: Double = 0,
        downloadSpeed: UInt64 = 0,
        uploadSpeed: UInt64 = 0,
        eta: Int = -1,
        etaIdle: Int = -1,
        queuePosition: Int = 0,
        peersConnected: Int = 0,
        peersSendingToUs: Int = 0,
        peersGettingFromUs: Int = 0,
        webSeedsSendingToUs: Int = 0,
        peersFromIncoming: Int = 0,
        peersFromLPD: Int = 0,
        peersFromTracker: Int = 0,
        peersFromDHT: Int = 0,
        peersFromPEX: Int = 0,
        peersFromResume: Int = 0,
        peersFromLTEP: Int = 0,
        addedDate: Date? = .now,
        doneDate: Date? = nil,
        activityDate: Date? = .now,
        dateCreated: Date? = nil,
        secondsDownloading: Int = 0,
        secondsSeeding: Int = 0,
        usesDownloadLimit: Bool = false,
        downloadLimitKBps: Int = 100,
        usesUploadLimit: Bool = false,
        uploadLimitKBps: Int = 50,
        usesSessionLimits: Bool = true,
        ratioMode: Int = 0,
        ratioLimit: Double = 2.0,
        idleMode: Int = 0,
        idleLimitMinutes: Int = 30,
        peerLimit: Int = 50,
        trackerHosts: [String] = []
    ) {
        self.id = id
        self.hashString = hashString
        self.name = name
        self.comment = comment
        self.creator = creator
        self.source = source
        self.downloadDir = downloadDir
        self.currentDir = currentDir
        self.errorString = errorString
        self.status = status
        self.errorType = errorType
        self.priority = priority
        self.isPrivate = isPrivate
        self.isFolder = isFolder
        self.hasMetadata = hasMetadata
        self.isFinished = isFinished
        self.isStalled = isStalled
        self.isSequentialDownload = isSequentialDownload
        self.canManualAnnounce = canManualAnnounce
        self.totalSize = totalSize
        self.sizeWhenDone = sizeWhenDone
        self.leftUntilDone = leftUntilDone
        self.desiredAvailable = desiredAvailable
        self.haveValid = haveValid
        self.haveUnchecked = haveUnchecked
        self.downloadedEver = downloadedEver
        self.uploadedEver = uploadedEver
        self.corruptEver = corruptEver
        self.pieceSize = pieceSize
        self.pieceCount = pieceCount
        self.fileCount = fileCount
        self.trackerCount = trackerCount
        self.webSeedCount = webSeedCount
        self.percentComplete = percentComplete
        self.percentDone = percentDone
        self.metadataPercentComplete = metadataPercentComplete
        self.recheckProgress = recheckProgress
        self.seedRatioPercentDone = seedRatioPercentDone
        self.uploadRatio = uploadRatio
        self.downloadSpeed = downloadSpeed
        self.uploadSpeed = uploadSpeed
        self.eta = eta
        self.etaIdle = etaIdle
        self.queuePosition = queuePosition
        self.peersConnected = peersConnected
        self.peersSendingToUs = peersSendingToUs
        self.peersGettingFromUs = peersGettingFromUs
        self.webSeedsSendingToUs = webSeedsSendingToUs
        self.peersFromIncoming = peersFromIncoming
        self.peersFromLPD = peersFromLPD
        self.peersFromTracker = peersFromTracker
        self.peersFromDHT = peersFromDHT
        self.peersFromPEX = peersFromPEX
        self.peersFromResume = peersFromResume
        self.peersFromLTEP = peersFromLTEP
        self.addedDate = addedDate
        self.doneDate = doneDate
        self.activityDate = activityDate
        self.dateCreated = dateCreated
        self.secondsDownloading = secondsDownloading
        self.secondsSeeding = secondsSeeding
        self.usesDownloadLimit = usesDownloadLimit
        self.downloadLimitKBps = downloadLimitKBps
        self.usesUploadLimit = usesUploadLimit
        self.uploadLimitKBps = uploadLimitKBps
        self.usesSessionLimits = usesSessionLimits
        self.ratioMode = ratioMode
        self.ratioLimit = ratioLimit
        self.idleMode = idleMode
        self.idleLimitMinutes = idleLimitMinutes
        self.peerLimit = peerLimit
        self.trackerHosts = trackerHosts
    }
}

// MARK: - Inspector Detail Models

struct TorrentFileItem: Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let length: UInt64
    let have: UInt64
    let progress: Double
    let priority: TorrentPriorityLevel
    let wanted: Bool

    var displayName: String {
        (name as NSString).lastPathComponent
    }

    init(snapshot s: TRFileSnapshot) {
        id = Int(s.index)
        name = s.name
        length = s.length
        have = s.have
        progress = s.progress
        priority = TorrentPriorityLevel(rawValue: s.priority.rawValue) ?? .normal
        wanted = s.wanted
    }

    init(id: Int, name: String, length: UInt64, have: UInt64, progress: Double, priority: TorrentPriorityLevel, wanted: Bool) {
        self.id = id
        self.name = name
        self.length = length
        self.have = have
        self.progress = progress
        self.priority = priority
        self.wanted = wanted
    }
}

struct FileTreeNode: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let fullPath: String
    let isFolder: Bool
    let fileIndex: Int?
    let fileIndexes: [Int]
    let totalSize: UInt64
    let haveSize: UInt64
    let wantedCount: Int
    let priority: TorrentPriorityLevel?
    let children: [FileTreeNode]

    var progress: Double {
        totalSize > 0 ? Double(haveSize) / Double(totalSize) : 1.0
    }

    var allWanted: Bool { !fileIndexes.isEmpty && wantedCount == fileIndexes.count }
    var noneWanted: Bool { wantedCount == 0 }

    static func buildTree(from files: [TorrentFileItem]) -> [FileTreeNode] {
        final class Builder {
            let name: String
            let fullPath: String
            var file: TorrentFileItem?
            var children: [String: Builder] = [:]

            init(name: String, fullPath: String) {
                self.name = name
                self.fullPath = fullPath
            }

            func toNode() -> FileTreeNode {
                if let file {
                    return FileTreeNode(
                        id: "file-\(file.id)",
                        name: name,
                        fullPath: fullPath,
                        isFolder: false,
                        fileIndex: file.id,
                        fileIndexes: [file.id],
                        totalSize: file.length,
                        haveSize: file.have,
                        wantedCount: file.wanted ? 1 : 0,
                        priority: file.priority,
                        children: []
                    )
                }

                let childNodes = children.values
                    .map { $0.toNode() }
                    .sorted { lhs, rhs in
                        if lhs.isFolder != rhs.isFolder {
                            return lhs.isFolder
                        }
                        return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
                    }

                let indexes = childNodes.flatMap(\.fileIndexes)
                let total = childNodes.reduce(UInt64(0)) { $0 + $1.totalSize }
                let have = childNodes.reduce(UInt64(0)) { $0 + $1.haveSize }
                let wanted = childNodes.reduce(0) { $0 + $1.wantedCount }
                let priorities = Set(childNodes.compactMap(\.priority))
                let uniformPriority = priorities.count == 1 ? priorities.first : nil

                return FileTreeNode(
                    id: "dir-\(fullPath)",
                    name: name,
                    fullPath: fullPath,
                    isFolder: true,
                    fileIndex: nil,
                    fileIndexes: indexes,
                    totalSize: total,
                    haveSize: have,
                    wantedCount: wanted,
                    priority: uniformPriority,
                    children: childNodes
                )
            }
        }

        let root = Builder(name: "", fullPath: "")
        for file in files {
            let parts = file.name.split(separator: "/").map(String.init)
            var current = root
            var runningPath = ""
            for (idx, part) in parts.enumerated() {
                runningPath = runningPath.isEmpty ? part : "\(runningPath)/\(part)"
                let child = current.children[part] ?? {
                    let b = Builder(name: part, fullPath: runningPath)
                    current.children[part] = b
                    return b
                }()
                if idx == parts.count - 1 {
                    child.file = file
                }
                current = child
            }
        }

        let topNodes = root.children.values
            .map { $0.toNode() }
            .sorted { lhs, rhs in
                if lhs.isFolder != rhs.isFolder { return lhs.isFolder }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }

        // If the torrent has a single top-level root folder matching the torrent, show its children directly
        if topNodes.count == 1, topNodes[0].isFolder {
            return topNodes[0].children
        }
        return topNodes
    }
}

struct TorrentTrackerItem: Identifiable, Hashable, Sendable {
    let id: UInt32
    let tier: Int
    let announceURL: String
    let scrapeURL: String
    let hostAndPort: String
    let siteName: String
    let lastAnnounceResult: String
    let lastScrapeResult: String
    let announceState: Int
    let scrapeState: Int
    let hasAnnounced: Bool
    let hasScraped: Bool
    let isBackup: Bool
    let lastAnnounceSucceeded: Bool
    let lastAnnounceTimedOut: Bool
    let lastScrapeSucceeded: Bool
    let seederCount: Int
    let leecherCount: Int
    let downloadCount: Int
    let lastAnnouncePeerCount: Int
    let lastAnnounceTime: Date?
    let nextAnnounceTime: Date?
    let lastScrapeTime: Date?

    var statusText: String {
        switch announceState {
        case 3: return "Announcing…"
        case 2: return "Queued to announce"
        case 0: return isBackup ? "Backup tracker" : "Inactive"
        default:
            if hasAnnounced {
                if lastAnnounceSucceeded {
                    return "Working • \(lastAnnouncePeerCount) peers"
                } else if lastAnnounceTimedOut {
                    return "Timed out"
                } else if !lastAnnounceResult.isEmpty {
                    return lastAnnounceResult
                }
                return "Announce failed"
            }
            return "Waiting to announce"
        }
    }

    init(snapshot s: TRTrackerSnapshot) {
        id = s.trackerId
        tier = Int(s.tier)
        announceURL = s.announceURL
        scrapeURL = s.scrapeURL
        hostAndPort = s.hostAndPort
        siteName = s.siteName
        lastAnnounceResult = s.lastAnnounceResult
        lastScrapeResult = s.lastScrapeResult
        announceState = s.announceState.rawValue
        scrapeState = s.scrapeState.rawValue
        hasAnnounced = s.hasAnnounced
        hasScraped = s.hasScraped
        isBackup = s.isBackup
        lastAnnounceSucceeded = s.lastAnnounceSucceeded
        lastAnnounceTimedOut = s.lastAnnounceTimedOut
        lastScrapeSucceeded = s.lastScrapeSucceeded
        seederCount = s.seederCount
        leecherCount = s.leecherCount
        downloadCount = s.downloadCount
        lastAnnouncePeerCount = Int(s.lastAnnouncePeerCount)
        lastAnnounceTime = s.lastAnnounceTime
        nextAnnounceTime = s.nextAnnounceTime
        lastScrapeTime = s.lastScrapeTime
    }

    init(
        id: UInt32,
        tier: Int,
        announceURL: String,
        hostAndPort: String,
        siteName: String,
        lastAnnounceResult: String,
        announceState: Int,
        hasAnnounced: Bool,
        isBackup: Bool = false,
        lastAnnounceSucceeded: Bool,
        seederCount: Int,
        leecherCount: Int,
        downloadCount: Int,
        lastAnnouncePeerCount: Int,
        lastAnnounceTime: Date? = .now,
        nextAnnounceTime: Date? = .now.addingTimeInterval(1200)
    ) {
        self.id = id
        self.tier = tier
        self.announceURL = announceURL
        self.scrapeURL = ""
        self.hostAndPort = hostAndPort
        self.siteName = siteName
        self.lastAnnounceResult = lastAnnounceResult
        self.lastScrapeResult = ""
        self.announceState = announceState
        self.scrapeState = 1
        self.hasAnnounced = hasAnnounced
        self.hasScraped = true
        self.isBackup = isBackup
        self.lastAnnounceSucceeded = lastAnnounceSucceeded
        self.lastAnnounceTimedOut = false
        self.lastScrapeSucceeded = true
        self.seederCount = seederCount
        self.leecherCount = leecherCount
        self.downloadCount = downloadCount
        self.lastAnnouncePeerCount = lastAnnouncePeerCount
        self.lastAnnounceTime = lastAnnounceTime
        self.nextAnnounceTime = nextAnnounceTime
        self.lastScrapeTime = lastAnnounceTime
    }
}

struct TorrentPeerItem: Identifiable, Hashable, Sendable {
    var id: String { "\(address):\(port)" }
    let address: String
    let port: UInt16
    let clientName: String
    let flagString: String
    let progress: Double
    let rateToClient: UInt64
    let rateToPeer: UInt64
    let isEncrypted: Bool
    let isUTP: Bool
    let isIncoming: Bool
    let isSeed: Bool

    init(snapshot s: TRPeerSnapshot) {
        address = s.address
        port = s.port
        clientName = s.clientName.isEmpty ? "Unknown Client" : s.clientName
        flagString = s.flagString
        progress = s.progress
        rateToClient = s.rateToClientBytesPerSec
        rateToPeer = s.rateToPeerBytesPerSec
        isEncrypted = s.isEncrypted
        isUTP = s.isUTP
        isIncoming = s.isIncoming
        isSeed = s.isSeed
    }

    init(
        address: String,
        port: UInt16,
        clientName: String,
        flagString: String,
        progress: Double,
        rateToClient: UInt64,
        rateToPeer: UInt64,
        isEncrypted: Bool,
        isUTP: Bool,
        isIncoming: Bool = false,
        isSeed: Bool = false
    ) {
        self.address = address
        self.port = port
        self.clientName = clientName
        self.flagString = flagString
        self.progress = progress
        self.rateToClient = rateToClient
        self.rateToPeer = rateToPeer
        self.isEncrypted = isEncrypted
        self.isUTP = isUTP
        self.isIncoming = isIncoming
        self.isSeed = isSeed
    }
}

struct TorrentWebSeedItem: Identifiable, Hashable, Sendable {
    var id: String { url }
    let url: String
    let isDownloading: Bool
    let downloadBytesPerSec: UInt64

    init(snapshot s: TRWebSeedSnapshot) {
        url = s.url
        isDownloading = s.isDownloading
        downloadBytesPerSec = s.downloadBytesPerSec
    }
}

// MARK: - Telemetry, Stats & Logs

struct SpeedSample: Identifiable, Hashable, Sendable {
    let id: UUID
    let timestamp: Date
    let downloadBytesPerSec: UInt64
    let uploadBytesPerSec: UInt64

    init(timestamp: Date = .now, downloadBytesPerSec: UInt64, uploadBytesPerSec: UInt64) {
        self.id = UUID()
        self.timestamp = timestamp
        self.downloadBytesPerSec = downloadBytesPerSec
        self.uploadBytesPerSec = uploadBytesPerSec
    }
}

struct SessionStatsModel: Hashable, Sendable {
    let ratio: Double
    let uploadedBytes: UInt64
    let downloadedBytes: UInt64
    let filesAdded: UInt64
    let sessionCount: UInt64
    let secondsActive: Int

    init(snapshot s: TRSessionStatsSnapshot) {
        ratio = s.ratio
        uploadedBytes = s.uploadedBytes
        downloadedBytes = s.downloadedBytes
        filesAdded = s.filesAdded
        sessionCount = s.sessionCount
        secondsActive = s.secondsActive
    }

    init(ratio: Double = -1, uploadedBytes: UInt64 = 0, downloadedBytes: UInt64 = 0, filesAdded: UInt64 = 0, sessionCount: UInt64 = 1, secondsActive: Int = 0) {
        self.ratio = ratio
        self.uploadedBytes = uploadedBytes
        self.downloadedBytes = downloadedBytes
        self.filesAdded = filesAdded
        self.sessionCount = sessionCount
        self.secondsActive = secondsActive
    }
}

enum LogSeverity: Int, CaseIterable, Identifiable, Sendable {
    case error = 2
    case warn = 3
    case info = 4
    case debug = 5

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .error: "Error"
        case .warn: "Warning"
        case .info: "Info"
        case .debug: "Debug"
        }
    }

    var color: Color {
        switch self {
        case .error: TransmissionTheme.errorRed
        case .warn: TransmissionTheme.checkingYellow
        case .info: TransmissionTheme.downloadingBlue
        case .debug: .secondary
        }
    }
}

struct LogEntryItem: Identifiable, Hashable, Sendable {
    let id: UUID
    let level: LogSeverity
    let timestamp: Date
    let name: String
    let message: String

    init(snapshot s: TRLogEntrySnapshot) {
        id = UUID()
        switch s.level {
        case .critical, .error: level = .error
        case .warn: level = .warn
        case .info: level = .info
        default: level = .debug
        }
        timestamp = s.timestamp
        name = s.name
        message = s.message
    }

    init(level: LogSeverity, timestamp: Date = .now, name: String, message: String) {
        self.id = UUID()
        self.level = level
        self.timestamp = timestamp
        self.name = name
        self.message = message
    }
}

struct SessionSettingsModel: Equatable, Sendable {
    var downloadDir: String = ""
    var incompleteDir: String = ""
    var incompleteDirEnabled: Bool = false
    var renamePartialFiles: Bool = true
    var startAddedTorrents: Bool = true
    var verifyOnCompletion: Bool = false
    var defaultTrackers: String = ""

    var downloadSpeedLimited: Bool = false
    var downloadSpeedLimitKBps: Int = 2000
    var uploadSpeedLimited: Bool = false
    var uploadSpeedLimitKBps: Int = 500

    var altSpeedEnabled: Bool = false
    var altSpeedDownKBps: Int = 50
    var altSpeedUpKBps: Int = 50
    var altSpeedTimeEnabled: Bool = false
    var altSpeedTimeBeginMinutes: Int = 540
    var altSpeedTimeEndMinutes: Int = 1020
    var altSpeedTimeDayMask: Int = 127

    var ratioLimited: Bool = false
    var ratioLimit: Double = 2.0
    var idleLimited: Bool = false
    var idleLimitMinutes: Int = 30

    var downloadQueueEnabled: Bool = true
    var downloadQueueSize: Int = 5
    var seedQueueEnabled: Bool = false
    var seedQueueSize: Int = 10
    var queueStalledEnabled: Bool = true
    var queueStalledMinutes: Int = 30

    var peerPort: Int = 51413
    var peerPortRandomOnStart: Bool = false
    var portForwardingEnabled: Bool = true
    var encryptionMode: Int = 1
    var peerLimitGlobal: Int = 200
    var peerLimitPerTorrent: Int = 50
    var dhtEnabled: Bool = true
    var pexEnabled: Bool = true
    var lpdEnabled: Bool = true
    var utpEnabled: Bool = true

    var blocklistEnabled: Bool = false
    var blocklistURL: String = ""
    var blocklistRuleCount: Int = 0

    var rpcEnabled: Bool = false
    var rpcPort: Int = 9091
    var rpcAuthEnabled: Bool = false
    var rpcUsername: String = ""
    var rpcPassword: String = ""
    var rpcWhitelistEnabled: Bool = true
    var rpcWhitelist: String = "127.0.0.1,::1,192.168.*.*,10.*.*.*"

    init() {}

    init(snapshot s: TRSessionSettingsSnapshot) {
        downloadDir = s.downloadDir
        incompleteDir = s.incompleteDir
        incompleteDirEnabled = s.incompleteDirEnabled
        renamePartialFiles = s.renamePartialFiles
        startAddedTorrents = s.startAddedTorrents
        verifyOnCompletion = s.verifyOnCompletion
        defaultTrackers = s.defaultTrackers
        downloadSpeedLimited = s.downloadSpeedLimited
        downloadSpeedLimitKBps = Int(s.downloadSpeedLimitKBps)
        uploadSpeedLimited = s.uploadSpeedLimited
        uploadSpeedLimitKBps = Int(s.uploadSpeedLimitKBps)
        altSpeedEnabled = s.altSpeedEnabled
        altSpeedDownKBps = Int(s.altSpeedDownKBps)
        altSpeedUpKBps = Int(s.altSpeedUpKBps)
        altSpeedTimeEnabled = s.altSpeedTimeEnabled
        altSpeedTimeBeginMinutes = Int(s.altSpeedTimeBeginMinutes)
        altSpeedTimeEndMinutes = Int(s.altSpeedTimeEndMinutes)
        altSpeedTimeDayMask = Int(s.altSpeedTimeDayMask)
        ratioLimited = s.ratioLimited
        ratioLimit = s.ratioLimit
        idleLimited = s.idleLimited
        idleLimitMinutes = Int(s.idleLimitMinutes)
        downloadQueueEnabled = s.downloadQueueEnabled
        downloadQueueSize = Int(s.downloadQueueSize)
        seedQueueEnabled = s.seedQueueEnabled
        seedQueueSize = Int(s.seedQueueSize)
        queueStalledEnabled = s.queueStalledEnabled
        queueStalledMinutes = Int(s.queueStalledMinutes)
        peerPort = Int(s.peerPort)
        peerPortRandomOnStart = s.peerPortRandomOnStart
        portForwardingEnabled = s.portForwardingEnabled
        encryptionMode = s.encryptionMode.rawValue
        peerLimitGlobal = Int(s.peerLimitGlobal)
        peerLimitPerTorrent = Int(s.peerLimitPerTorrent)
        dhtEnabled = s.dhtEnabled
        pexEnabled = s.pexEnabled
        lpdEnabled = s.lpdEnabled
        utpEnabled = s.utpEnabled
        blocklistEnabled = s.blocklistEnabled
        blocklistURL = s.blocklistURL
        blocklistRuleCount = Int(s.blocklistRuleCount)
        rpcEnabled = s.rpcEnabled
        rpcPort = Int(s.rpcPort)
        rpcAuthEnabled = s.rpcAuthEnabled
        rpcUsername = s.rpcUsername
        rpcPassword = s.rpcPassword
        rpcWhitelistEnabled = s.rpcWhitelistEnabled
        rpcWhitelist = s.rpcWhitelist
    }

    func toSnapshot() -> TRSessionSettingsSnapshot {
        let s = TRSessionSettingsSnapshot()
        s.downloadDir = downloadDir
        s.incompleteDir = incompleteDir
        s.incompleteDirEnabled = incompleteDirEnabled
        s.renamePartialFiles = renamePartialFiles
        s.startAddedTorrents = startAddedTorrents
        s.verifyOnCompletion = verifyOnCompletion
        s.defaultTrackers = defaultTrackers
        s.downloadSpeedLimited = downloadSpeedLimited
        s.downloadSpeedLimitKBps = UInt(max(0, downloadSpeedLimitKBps))
        s.uploadSpeedLimited = uploadSpeedLimited
        s.uploadSpeedLimitKBps = UInt(max(0, uploadSpeedLimitKBps))
        s.altSpeedEnabled = altSpeedEnabled
        s.altSpeedDownKBps = UInt(max(0, altSpeedDownKBps))
        s.altSpeedUpKBps = UInt(max(0, altSpeedUpKBps))
        s.altSpeedTimeEnabled = altSpeedTimeEnabled
        s.altSpeedTimeBeginMinutes = UInt(max(0, altSpeedTimeBeginMinutes))
        s.altSpeedTimeEndMinutes = UInt(max(0, altSpeedTimeEndMinutes))
        s.altSpeedTimeDayMask = UInt(max(0, altSpeedTimeDayMask))
        s.ratioLimited = ratioLimited
        s.ratioLimit = ratioLimit
        s.idleLimited = idleLimited
        s.idleLimitMinutes = UInt(max(0, idleLimitMinutes))
        s.downloadQueueEnabled = downloadQueueEnabled
        s.downloadQueueSize = UInt(max(1, downloadQueueSize))
        s.seedQueueEnabled = seedQueueEnabled
        s.seedQueueSize = UInt(max(1, seedQueueSize))
        s.queueStalledEnabled = queueStalledEnabled
        s.queueStalledMinutes = UInt(max(1, queueStalledMinutes))
        s.peerPort = UInt16(clamping: max(1, peerPort))
        s.peerPortRandomOnStart = peerPortRandomOnStart
        s.portForwardingEnabled = portForwardingEnabled
        s.encryptionMode = TREncryptionMode(rawValue: encryptionMode) ?? .preferred
        s.peerLimitGlobal = UInt(max(1, peerLimitGlobal))
        s.peerLimitPerTorrent = UInt(max(1, peerLimitPerTorrent))
        s.dhtEnabled = dhtEnabled
        s.pexEnabled = pexEnabled
        s.lpdEnabled = lpdEnabled
        s.utpEnabled = utpEnabled
        s.blocklistEnabled = blocklistEnabled
        s.blocklistURL = blocklistURL
        s.rpcEnabled = rpcEnabled
        s.rpcPort = UInt16(clamping: max(1, rpcPort))
        s.rpcAuthEnabled = rpcAuthEnabled
        s.rpcUsername = rpcUsername
        s.rpcPassword = rpcPassword
        s.rpcWhitelistEnabled = rpcWhitelistEnabled
        s.rpcWhitelist = rpcWhitelist
        return s
    }
}

struct PendingTorrentAdd: Identifiable, Sendable {
    let id = UUID()
    let data: Data?
    let magnetLink: String?
    let sourceFileURL: URL?
    let name: String
    let hashString: String
    let totalSize: UInt64
    let pieceCount: UInt32
    let pieceSize: UInt32
    let isPrivate: Bool
    let comment: String
    let creator: String
    let trackers: [String]
    let files: [PendingTorrentFile]

    struct PendingTorrentFile: Identifiable, Hashable, Sendable {
        let id: Int
        let path: String
        let length: UInt64
    }
}
