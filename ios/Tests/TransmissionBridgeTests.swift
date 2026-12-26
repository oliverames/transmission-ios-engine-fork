import Foundation
import XCTest
@testable import Transmission

final class TransmissionBridgeTests: XCTestCase {
    private var tempRoot: URL!
    private var bridge: TRSessionBridge!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("tr-ios-tests-\(UUID().uuidString)", isDirectory: true)
        let configDir = tempRoot.appendingPathComponent("config", isDirectory: true)
        let downloadDir = tempRoot.appendingPathComponent("downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: configDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: downloadDir, withIntermediateDirectories: true)

        bridge = TRSessionBridge(configDir: configDir.path, downloadDir: downloadDir.path)
        XCTAssertTrue(bridge.start(), "libtransmission session must start cleanly on iOS 27")
    }

    override func tearDownWithError() throws {
        bridge?.stop(withTimeout: 1.0)
        bridge = nil
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
        try super.tearDownWithError()
    }

    func testSessionStartsAndAppliesSettings() {
        XCTAssertTrue(bridge.isRunning)
        XCTAssertFalse(TRSessionBridge.shortVersionString.isEmpty)

        let settings = bridge.sessionSettings()
        settings.altSpeedEnabled = true
        settings.altSpeedDownKBps = 128
        settings.altSpeedUpKBps = 64
        settings.downloadQueueSize = 7
        settings.utpEnabled = true
        settings.dhtEnabled = true
        settings.verifyOnCompletion = true
        settings.defaultTrackers = "https://tracker.opentrackr.org/announce"
        bridge.applySessionSettings(settings)

        let reloaded = bridge.sessionSettings()
        XCTAssertTrue(reloaded.altSpeedEnabled)
        XCTAssertEqual(reloaded.altSpeedDownKBps, 128)
        XCTAssertEqual(reloaded.altSpeedUpKBps, 64)
        XCTAssertEqual(reloaded.downloadQueueSize, 7)
        XCTAssertTrue(reloaded.utpEnabled)
        XCTAssertTrue(reloaded.dhtEnabled)
        XCTAssertTrue(reloaded.verifyOnCompletion)
        XCTAssertEqual(reloaded.defaultTrackers, "https://tracker.opentrackr.org/announce")

        // Verify settings.json actually persisted across a full session restart
        let configDir = bridge.configDir
        let downloadDir = bridge.defaultDownloadDir
        bridge.stop(withTimeout: 1.0)
        bridge = TRSessionBridge(configDir: configDir, downloadDir: downloadDir)
        XCTAssertTrue(bridge.start())
        let afterRestart = bridge.sessionSettings()
        XCTAssertTrue(afterRestart.altSpeedEnabled)
        XCTAssertEqual(afterRestart.altSpeedDownKBps, 128)
        XCTAssertEqual(afterRestart.downloadQueueSize, 7)
        XCTAssertTrue(afterRestart.verifyOnCompletion)
        XCTAssertEqual(afterRestart.defaultTrackers, "https://tracker.opentrackr.org/announce")

        // Verify upstream Transmission Web UI is bundled for Remote Access
        let webIndex = Bundle.main.resourceURL?.appendingPathComponent("public_html/index.html")
        XCTAssertNotNil(webIndex)
        if let webIndex {
            XCTAssertTrue(FileManager.default.fileExists(atPath: webIndex.path))
        }
    }

    func testMagnetLinkInspectAddDuplicateAndControls() throws {
        let magnet = "magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567&dn=Ubuntu%20Test%20Image&tr=https%3A%2F%2Ftorrent.ubuntu.com%2Fannounce"

        let preview = try TRSessionBridge.inspectMagnetLink(magnet)
        XCTAssertEqual(preview.name, "Ubuntu Test Image")
        XCTAssertEqual(preview.hashString.lowercased(), "0123456789abcdef0123456789abcdef01234567")
        XCTAssertEqual(preview.trackers.first, "https://torrent.ubuntu.com/announce")
        XCTAssertEqual(preview.isMagnet, true)

        var error: NSError?
        var dupName: NSString?
        let torrentID = bridge.addMagnetLink(
            magnet,
            downloadDir: nil,
            paused: true,
            priority: .high,
            duplicateName: &dupName,
            error: &error
        )
        XCTAssertGreaterThan(torrentID, 0)
        XCTAssertNil(dupName)
        XCTAssertNil(error)

        let snap = bridge.torrent(withId: torrentID)
        XCTAssertNotNil(snap)
        XCTAssertEqual(snap?.priority, .high)
        XCTAssertEqual(snap?.activity, .stopped)

        // Duplicate detection
        let dupID = bridge.addMagnetLink(
            magnet,
            downloadDir: nil,
            paused: true,
            priority: .normal,
            duplicateName: &dupName,
            error: &error
        )
        XCTAssertEqual(dupID, -1)
        XCTAssertNotNil(dupName)

        // Per-torrent options round-trip
        bridge.setSequentialDownload(true, forTorrent: torrentID)
        bridge.setDownloadLimitKBps(250, enabled: true, forTorrent: torrentID)
        bridge.setRatioMode(.single, limit: 1.5, forTorrent: torrentID)

        let updated = bridge.torrent(withId: torrentID)
        XCTAssertEqual(updated?.isSequentialDownload, true)
        XCTAssertEqual(updated?.usesDownloadLimit, true)
        XCTAssertEqual(updated?.downloadLimitKBps, 250)
        XCTAssertEqual(updated?.ratioMode, .single)
        XCTAssertEqual(updated?.ratioLimit ?? 0, 1.5, accuracy: 0.01)

        bridge.removeTorrent(torrentID, deleteLocalData: false)
        // tr_torrentRemove completes asynchronously on libtransmission's session thread
        let deadline = Date().addingTimeInterval(2.0)
        while bridge.torrent(withId: torrentID) != nil && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
        XCTAssertNil(bridge.torrent(withId: torrentID))
    }

    func testCreateInspectAndAddRealTorrentFile() throws {
        // Create a sample folder with nested files
        let sourceFolder = tempRoot.appendingPathComponent("SampleRelease", isDirectory: true)
        let subFolder = sourceFolder.appendingPathComponent("Docs", isDirectory: true)
        try FileManager.default.createDirectory(at: subFolder, withIntermediateDirectories: true)

        let payloadA = Data(repeating: 0x41, count: 65_536)
        let payloadB = Data("Transmission iOS 27 test readme".utf8)
        try payloadA.write(to: sourceFolder.appendingPathComponent("archive.bin"))
        try payloadB.write(to: subFolder.appendingPathComponent("README.txt"))

        let torrentOut = tempRoot.appendingPathComponent("SampleRelease.torrent")
        let exp = expectation(description: "Create .torrent via upstream tr_metainfo_builder")

        var createdOK = false
        var createError: String?
        _ = TRSessionBridge.createTorrent(
            fromPath: sourceFolder.path,
            outputPath: torrentOut.path,
            trackers: [["https://tracker.example.org/announce"]],
            comment: "Created by Transmission iOS 27 test",
            source: "unit-test",
            pieceSize: 32_768,
            isPrivate: true,
            anonymize: false
        ) { _ in
        } completion: { ok, err in
            createdOK = ok
            createError = err
            exp.fulfill()
        }

        wait(for: [exp], timeout: 10.0)
        XCTAssertTrue(createdOK, "Torrent creation failed: \(createError ?? "unknown")")

        let data = try Data(contentsOf: torrentOut)
        let preview = try TRSessionBridge.inspectTorrentData(data)
        XCTAssertEqual(preview.name, "SampleRelease")
        XCTAssertEqual(preview.isPrivate, true)
        XCTAssertEqual(preview.comment, "Created by Transmission iOS 27 test")
        XCTAssertEqual(preview.files.count, 2)

        var nsError: NSError?
        var dup: NSString?
        let id = bridge.addTorrentData(
            data,
            downloadDir: tempRoot.path,
            paused: true,
            priority: .normal,
            unwantedFileIndexes: nil,
            duplicateName: &dup,
            error: &nsError
        )
        XCTAssertGreaterThan(id, 0)

        let files = bridge.files(forTorrentId: id).map { TorrentFileItem(snapshot: $0) }
        XCTAssertEqual(files.count, 2)

        let tree = FileTreeNode.buildTree(from: files)
        XCTAssertEqual(tree.count, 2)
        XCTAssertTrue(tree.contains { $0.isFolder && $0.name == "Docs" })
        XCTAssertTrue(tree.contains { !$0.isFolder && $0.name == "archive.bin" })

        // Verify piece completeness query
        let completeness = bridge.pieceCompleteness(forTorrentId: id, cellCount: 32)
        XCTAssertGreaterThan(completeness.count, 0)

        // Verify tracker list edit
        XCTAssertTrue(bridge.setTrackerList("https://tracker.example.org/announce\n\nhttps://backup.example.org/announce", forTorrent: id))
        XCTAssertEqual(bridge.trackers(forTorrentId: id).count, 2)

        bridge.removeTorrent(id, deleteLocalData: false)
    }

    func testTransferGroupAutoAssignRules() {
        let group = TransferGroup(
            name: "Ubuntu",
            colorPreset: .orange,
            usesCustomSubfolder: true,
            customSubfolder: "Linux",
            usesAutoAssignRules: true,
            matchAllRules: false,
            rules: [
                GroupAutoAssignRule(field: .name, op: .contains, value: "ubuntu"),
                GroupAutoAssignRule(field: .tracker, op: .contains, value: "ubuntu.com")
            ]
        )

        XCTAssertTrue(group.matchesAutoAssign(name: "Ubuntu 26.04 LTS", trackers: []))
        XCTAssertTrue(group.matchesAutoAssign(name: "Release ISO", trackers: ["torrent.ubuntu.com:443"]))
        XCTAssertFalse(group.matchesAutoAssign(name: "Fedora 44", trackers: ["fedoraproject.org"]))
    }
}
