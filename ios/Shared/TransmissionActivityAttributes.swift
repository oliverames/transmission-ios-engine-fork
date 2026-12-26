import ActivityKit
import Foundation

/// Shared ActivityKit attributes for Transmission Live Activities (Lock Screen + Dynamic Island).
public struct TransmissionActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable, Sendable {
        public var activeCount: Int
        public var downloadingCount: Int
        public var seedingCount: Int
        public var downloadSpeedBytesPerSec: UInt64
        public var uploadSpeedBytesPerSec: UInt64
        public var overallProgress: Double
        public var leadTorrentName: String
        public var leadTorrentProgress: Double
        public var leadTorrentETA: Int
        public var isTurtleMode: Bool
        public var isPaused: Bool

        public init(
            activeCount: Int,
            downloadingCount: Int,
            seedingCount: Int,
            downloadSpeedBytesPerSec: UInt64,
            uploadSpeedBytesPerSec: UInt64,
            overallProgress: Double,
            leadTorrentName: String,
            leadTorrentProgress: Double,
            leadTorrentETA: Int,
            isTurtleMode: Bool,
            isPaused: Bool
        ) {
            self.activeCount = activeCount
            self.downloadingCount = downloadingCount
            self.seedingCount = seedingCount
            self.downloadSpeedBytesPerSec = downloadSpeedBytesPerSec
            self.uploadSpeedBytesPerSec = uploadSpeedBytesPerSec
            self.overallProgress = overallProgress
            self.leadTorrentName = leadTorrentName
            self.leadTorrentProgress = leadTorrentProgress
            self.leadTorrentETA = leadTorrentETA
            self.isTurtleMode = isTurtleMode
            self.isPaused = isPaused
        }
    }

    public var sessionStartedAt: Date

    public init(sessionStartedAt: Date = .now) {
        self.sessionStartedAt = sessionStartedAt
    }
}
