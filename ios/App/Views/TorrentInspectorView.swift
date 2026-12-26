import Charts
import QuickLook
import SwiftUI

enum InspectorTab: String, CaseIterable, Identifiable {
    case activity = "Activity"
    case general = "General"
    case files = "Files"
    case peers = "Peers"
    case trackers = "Trackers"
    case options = "Options"

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .activity: "gauge.with.dots.needle.67percent"
        case .general: "info.circle"
        case .files: "folder"
        case .peers: "person.2"
        case .trackers: "antenna.radiowaves.left.and.right"
        case .options: "slider.horizontal.3"
        }
    }
}

struct TorrentInspectorView: View {
    let torrentID: Int

    @Environment(TransmissionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Namespace private var inspectorTabNamespace

    @State private var activeTab: InspectorTab = .activity
    @State private var piecesMode: PiecesDisplayMode = .progress
    @State private var copiedHash = false
    @State private var isConfirmingRemove = false
    @State private var isShowingAddTracker = false
    @State private var newTrackerURL = ""
    @State private var isShowingEditTrackers = false
    @State private var editableTrackerText = ""
    @State private var isShowingRenameAlert = false
    @State private var renameTargetPath = ""
    @State private var renameNewValue = ""
    @State private var isShowingMoveAlert = false
    @State private var moveSubfolder = ""
    @State private var quickLookURL: URL? = nil

    private var item: TorrentItem? {
        store.torrents.first { $0.id == torrentID }
    }

    var body: some View {
        if let item {
            ScrollView {
                VStack(spacing: 14) {
                    heroHeaderCard(item)
                        .padding(.horizontal, 16)

                    inspectorTabPicker

                    Group {
                        switch activeTab {
                        case .activity:
                            activitySection(item)
                        case .general:
                            generalSection(item)
                        case .files:
                            filesSection(item)
                        case .peers:
                            peersSection(item)
                        case .trackers:
                            trackersSection(item)
                        case .options:
                            InspectorOptionsSection(item: item)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.vertical, 12)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Inspector")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        withAnimation(.snappy) {
                            store.togglePlayPause(item)
                        }
                    } label: {
                        Image(systemName: item.status.isActive ? "pause.fill" : "play.fill")
                    }
                    .accessibilityLabel(item.status.isActive ? "Pause" : "Resume")

                    Menu {
                        if item.status == .downloadWait || item.status == .seedWait || item.status == .stopped {
                            Button {
                                store.startTorrentNow(item.id)
                            } label: {
                                Label("Resume Now (Bypass Queue)", systemImage: "bolt.fill")
                            }
                        }

                        Button {
                            store.verifyTorrent(item.id)
                        } label: {
                            Label("Verify Local Data", systemImage: "checkmark.shield")
                        }

                        if item.canManualAnnounce {
                            Button {
                                store.reannounceTorrent(item.id)
                            } label: {
                                Label("Ask Tracker for More Peers", systemImage: "antenna.radiowaves.left.and.right")
                            }
                        }

                        Divider()

                        Button {
                            UIPasteboard.general.string = store.magnetLink(for: item.id)
                        } label: {
                            Label("Copy Magnet Link", systemImage: "link")
                        }

                        if let torrentURL = store.torrentFileURL(for: item.id) {
                            ShareLink(item: torrentURL) {
                                Label("Export .torrent File", systemImage: "square.and.arrow.up")
                            }
                        }

                        Button {
                            renameTargetPath = item.name
                            renameNewValue = item.name
                            isShowingRenameAlert = true
                        } label: {
                            Label("Rename…", systemImage: "pencil")
                        }

                        Button {
                            moveSubfolder = ""
                            isShowingMoveAlert = true
                        } label: {
                            Label("Move Data Folder…", systemImage: "folder")
                        }

                        Divider()

                        Button(role: .destructive) {
                            isConfirmingRemove = true
                        } label: {
                            Label("Remove Transfer…", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .confirmationDialog("Remove Transfer?", isPresented: $isConfirmingRemove, titleVisibility: .visible) {
                Button("Remove from List", role: .destructive) {
                    store.removeTorrent(item.id, deleteLocalData: false)
                    dismiss()
                }
                Button("Remove & Delete Data", role: .destructive) {
                    store.removeTorrent(item.id, deleteLocalData: true)
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("\"\(item.name)\" will be removed from Transmission.")
            }
            .alert("Add Tracker", isPresented: $isShowingAddTracker) {
                TextField("https://tracker.example.com/announce", text: $newTrackerURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Add") {
                    _ = store.addTracker(newTrackerURL, for: item.id)
                    newTrackerURL = ""
                }
                Button("Cancel", role: .cancel) { newTrackerURL = "" }
            } message: {
                Text("Enter an HTTP, HTTPS, or UDP tracker announce URL.")
            }
            .sheet(isPresented: $isShowingEditTrackers) {
                NavigationStack {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("One tracker URL per line. Separate tiers with a blank line.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal)
                        TextEditor(text: $editableTrackerText)
                            .font(.system(.callout, design: .monospaced))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(8)
                    }
                    .navigationTitle("Edit Trackers")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { isShowingEditTrackers = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Save") {
                                _ = store.setTrackerList(editableTrackerText, for: item.id)
                                isShowingEditTrackers = false
                            }
                            .fontWeight(.semibold)
                        }
                    }
                }
            }
            .alert("Rename", isPresented: $isShowingRenameAlert) {
                TextField("New name", text: $renameNewValue)
                Button("Rename") {
                    let target = renameNewValue.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !target.isEmpty else { return }
                    Task {
                        if let err = await store.renameTorrent(item.id, oldPath: renameTargetPath, newName: target) {
                            store.activeAlertMessage = err
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Rename \"\(renameTargetPath)\".")
            }
            .alert("Move Data Folder", isPresented: $isShowingMoveAlert) {
                TextField("Subfolder inside Downloads", text: $moveSubfolder)
                Button("Move") {
                    store.moveTorrent(item.id, toSubfolder: moveSubfolder, moveData: true)
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Enter a subfolder inside Transmission's Downloads folder (leave blank for root Downloads).")
            }
            .quickLookPreview($quickLookURL)
            #if DEBUG
            .task {
                if let arg = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--review-screen=inspector-") }) {
                    let tabName = String(arg.dropFirst("--review-screen=inspector-".count))
                    switch tabName {
                    case "activity": activeTab = .activity
                    case "general": activeTab = .general
                    case "files": activeTab = .files
                    case "peers": activeTab = .peers
                    case "trackers": activeTab = .trackers
                    case "options": activeTab = .options
                    default: break
                    }
                }
            }
            #endif
        } else {
            ContentUnavailableView("Transfer Removed", systemImage: "tray")
        }
    }

    // MARK: - Hero Header

    private func heroHeaderCard(_ item: TorrentItem) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.name)
                        .font(.title3.weight(.bold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(item.statusLine)
                        .font(.subheadline)
                        .foregroundStyle(item.hasError ? TransmissionTheme.errorRed : .secondary)
                }
                Spacer(minLength: 8)
                Text(TRFormat.percent(item.displayProgress))
                    .font(.title2.monospacedDigit().weight(.bold))
                    .foregroundStyle(item.barColor)
            }

            TransmissionProgressBar(progress: item.displayProgress, color: item.barColor)

            HStack(spacing: 8) {
                metricPill(
                    title: "Download",
                    value: TRFormat.compactSpeed(item.downloadSpeed),
                    color: TransmissionTheme.downloadingBlue,
                    symbol: "arrow.down"
                )
                metricPill(
                    title: "Upload",
                    value: TRFormat.compactSpeed(item.uploadSpeed),
                    color: TransmissionTheme.seedingGreen,
                    symbol: "arrow.up"
                )
                metricPill(
                    title: "Ratio",
                    value: TRFormat.ratio(item.uploadRatio),
                    color: .primary,
                    symbol: "arrow.2.squarepath"
                )
                metricPill(
                    title: "Peers",
                    value: "\(item.peersConnected)",
                    color: .primary,
                    symbol: "person.2"
                )
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func metricPill(title: String, value: String, color: Color, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 3) {
                Image(systemName: symbol)
                Text(title)
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)

            Text(value)
                .font(.subheadline.monospacedDigit().weight(.semibold))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var inspectorTabPicker: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        ForEach(InspectorTab.allCases) { tab in
                            let selected = activeTab == tab
                            Button {
                                withAnimation(.snappy) {
                                    activeTab = tab
                                }
                            } label: {
                                Label(tab.rawValue, systemImage: tab.symbolName)
                                    .font(.subheadline.weight(selected ? .semibold : .medium))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .foregroundStyle(selected ? .white : .primary)
                                    .glassEffect(
                                        selected
                                            ? .regular.tint(TransmissionTheme.accentRed).interactive()
                                            : .regular.interactive(),
                                        in: .capsule
                                    )
                                    .glassEffectID(tab.id, in: inspectorTabNamespace)
                            }
                            .buttonStyle(.plain)
                            .id(tab)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .onAppear {
                proxy.scrollTo(activeTab, anchor: .center)
            }
            .onChange(of: activeTab) { _, target in
                withAnimation(.snappy) {
                    proxy.scrollTo(target, anchor: .center)
                }
            }
        }
    }

    // MARK: - 1. Activity Tab

    private func activitySection(_ item: TorrentItem) -> some View {
        VStack(spacing: 14) {
            if item.hasMetadata {
                VStack(alignment: .leading, spacing: 10) {
                    PiecesMapView(
                        torrentID: item.id,
                        pieceCount: Int(item.pieceCount),
                        completeness: store.pieceCompleteness(for: item.id, cellCount: 324),
                        availability: store.pieceAvailability(for: item.id, cellCount: 324),
                        mode: $piecesMode
                    )
                }
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }

            let samples = store.torrentSpeedHistory[item.id] ?? []
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Transfer Speed")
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

                if samples.count >= 2 {
                    Chart {
                        ForEach(samples) { s in
                            AreaMark(
                                x: .value("Time", s.timestamp),
                                y: .value("Download", Double(s.downloadBytesPerSec) / 1_000_000.0),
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
                                x: .value("Time", s.timestamp),
                                y: .value("Download", Double(s.downloadBytesPerSec) / 1_000_000.0),
                                series: .value("Series", "Download")
                            )
                            .foregroundStyle(TransmissionTheme.downloadingBlue)
                            .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
                            .interpolationMethod(.catmullRom)

                            AreaMark(
                                x: .value("Time", s.timestamp),
                                y: .value("Upload", Double(s.uploadBytesPerSec) / 1_000_000.0),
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
                                x: .value("Time", s.timestamp),
                                y: .value("Upload", Double(s.uploadBytesPerSec) / 1_000_000.0),
                                series: .value("Series", "Upload")
                            )
                            .foregroundStyle(TransmissionTheme.seedingGreen)
                            .lineStyle(StrokeStyle(lineWidth: 2.0, lineCap: .round))
                            .interpolationMethod(.catmullRom)
                        }
                    }
                    .chartYAxisLabel("MB/s")
                    .chartXAxis(.hidden)
                    .frame(height: 150)
                } else {
                    Text("Collecting live speed telemetry…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 80)
                }
            }
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))

            infoCard(title: "Progress & Integrity") {
                infoRow("State", item.status.label)
                Divider()
                infoRow("Progress", TRFormat.percent(item.percentDone))
                Divider()
                infoRow("Have", "\(TRFormat.bytes(item.haveValid)) verified")
                Divider()
                infoRow("Remaining", TRFormat.bytes(item.leftUntilDone))
                Divider()
                infoRow("Downloaded", TRFormat.bytes(item.downloadedEver))
                Divider()
                infoRow("Uploaded", TRFormat.bytes(item.uploadedEver))
                Divider()
                infoRow("Failed Hash", TRFormat.bytes(item.corruptEver))
                Divider()
                infoRow("ETA", TRFormat.eta(item.eta))
            }

            infoCard(title: "Dates & Duration") {
                infoRow("Added", item.addedDate?.formatted(date: .abbreviated, time: .shortened) ?? "-")
                Divider()
                infoRow("Completed", item.doneDate?.formatted(date: .abbreviated, time: .shortened) ?? "-")
                Divider()
                infoRow("Last Activity", item.activityDate?.formatted(date: .abbreviated, time: .shortened) ?? "-")
                Divider()
                infoRow("Downloading Time", TRFormat.duration(item.secondsDownloading))
                Divider()
                infoRow("Seeding Time", TRFormat.duration(item.secondsSeeding))
            }
        }
    }

    // MARK: - 2. General Tab

    private func generalSection(_ item: TorrentItem) -> some View {
        VStack(spacing: 14) {
            infoCard(title: "Torrent Info") {
                infoRow("Pieces", item.hasMetadata ? "\(item.pieceCount.formatted()) × \(TRFormat.bytes(UInt64(item.pieceSize)))" : "Pending metadata")
                Divider()
                infoRow("Total Size", TRFormat.bytes(item.totalSize))
                Divider()
                infoRow("Selected Size", TRFormat.bytes(item.sizeWhenDone))
                Divider()
                infoRow("Privacy", item.isPrivate ? "Private (DHT/PEX disabled)" : "Public torrent")
                if !item.creator.isEmpty {
                    Divider()
                    infoRow("Creator", item.creator)
                }
                if let created = item.dateCreated {
                    Divider()
                    infoRow("Created On", created.formatted(date: .abbreviated, time: .shortened))
                }
                if !item.source.isEmpty {
                    Divider()
                    infoRow("Source", item.source)
                }
                Divider()
                infoRow("Location", (item.downloadDir as NSString).lastPathComponent)
            }

            infoCard(title: "Info Hash") {
                HStack(spacing: 10) {
                    Text(verbatim: item.hashString)
                        .font(.system(.caption2, design: .monospaced))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .textSelection(.enabled)
                    Spacer(minLength: 4)
                    Button {
                        UIPasteboard.general.string = item.hashString
                        withAnimation(.snappy) { copiedHash = true }
                        Task {
                            try? await Task.sleep(for: .seconds(1.5))
                            withAnimation(.snappy) { copiedHash = false }
                        }
                    } label: {
                        Image(systemName: copiedHash ? "checkmark" : "doc.on.doc")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.glass)
                    .accessibilityLabel("Copy Info Hash")
                }
            }

            if !item.comment.isEmpty {
                infoCard(title: "Comment") {
                    Text(item.comment)
                        .font(.callout)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Button {
                        UIPasteboard.general.string = store.magnetLink(for: item.id)
                    } label: {
                        Label("Copy Magnet", systemImage: "link")
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)

                    Button {
                        store.verifyTorrent(item.id)
                    } label: {
                        Label("Verify Data", systemImage: "checkmark.shield")
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                }
            }
        }
    }

    // MARK: - 3. Files Tab (Hierarchical Tree + QuickLook + Priorities)

    private func filesSection(_ item: TorrentItem) -> some View {
        let files = store.files(for: item.id)
        let nodes = FileTreeNode.buildTree(from: files)

        return VStack(spacing: 12) {
            if files.isEmpty {
                ContentUnavailableView(
                    item.hasMetadata ? "No Files" : "Waiting for Metadata",
                    systemImage: "doc.questionmark",
                    description: Text(item.hasMetadata ? "This torrent has no files." : "File list will appear as soon as magnet metadata downloads.")
                )
            } else {
                HStack(spacing: 12) {
                    Text("\(files.count) \(files.count == 1 ? "file" : "files") · \(TRFormat.bytes(item.totalSize))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    HStack(spacing: 14) {
                        Button("Select All") {
                            store.setFilesWanted(files.map(\.id), wanted: true, for: item.id)
                        }
                        Button("Deselect All") {
                            store.setFilesWanted(files.map(\.id), wanted: false, for: item.id)
                        }
                    }
                    .font(.caption.weight(.semibold))
                }
                .padding(.horizontal, 4)

                VStack(spacing: 8) {
                    ForEach(nodes) { node in
                        FileNodeRow(
                            torrentID: item.id,
                            node: node,
                            depth: 0,
                            onPreview: { fileIndex in
                                if let url = store.fileURL(for: item.id, fileIndex: fileIndex) {
                                    quickLookURL = url
                                } else {
                                    store.activeAlertMessage = "File has not been written to disk yet."
                                }
                            },
                            onRename: { path, currentName in
                                renameTargetPath = path
                                renameNewValue = currentName
                                isShowingRenameAlert = true
                            }
                        )
                    }
                }
            }
        }
    }

    // MARK: - 4. Peers Tab

    private func peersSection(_ item: TorrentItem) -> some View {
        let peers = store.peers(for: item.id)
        let webSeeds = store.webSeeds(for: item.id)

        return VStack(spacing: 14) {
            infoCard(title: "Peer Discovery Sources") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 8)], spacing: 8) {
                    peerSourceChip("Tracker", count: item.peersFromTracker)
                    peerSourceChip("PEX", count: item.peersFromPEX)
                    peerSourceChip("DHT", count: item.peersFromDHT)
                    peerSourceChip("Incoming", count: item.peersFromIncoming)
                    peerSourceChip("Local (LPD)", count: item.peersFromLPD)
                    peerSourceChip("Cache", count: item.peersFromResume)
                }
            }

            if !webSeeds.isEmpty {
                infoCard(title: "Web Seeds (\(webSeeds.count))") {
                    ForEach(webSeeds) { ws in
                        HStack {
                            Text(ws.url)
                                .font(.caption)
                                .lineLimit(1)
                            Spacer()
                            if ws.downloadBytesPerSec > 0 {
                                Text(TRFormat.compactSpeed(ws.downloadBytesPerSec))
                                    .font(.caption.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(TransmissionTheme.downloadingBlue)
                            }
                        }
                    }
                }
            }

            infoCard(title: "Connected Peers (\(peers.count))") {
                if peers.isEmpty {
                    Text("No connected peers right now.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ForEach(peers) { peer in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Text(verbatim: "\(peer.address):\(peer.port)")
                                    .font(.system(.caption, design: .monospaced).weight(.semibold))
                                if peer.isEncrypted {
                                    Image(systemName: "lock.fill")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                if peer.isUTP {
                                    Text("µTP")
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color.primary.opacity(0.08), in: Capsule())
                                }
                                Spacer()
                                Text(TRFormat.percent(peer.progress))
                                    .font(.caption.monospacedDigit().weight(.semibold))
                            }

                            HStack {
                                Text(peer.clientName)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                if !peer.flagString.isEmpty {
                                    Text(peer.flagString)
                                        .font(.system(.caption2, design: .monospaced))
                                        .foregroundStyle(.tertiary)
                                }
                                Spacer()
                                if peer.rateToClient > 0 {
                                    Text("↓ \(TRFormat.compactSpeed(peer.rateToClient))")
                                        .font(.caption2.monospacedDigit().weight(.semibold))
                                        .foregroundStyle(TransmissionTheme.downloadingBlue)
                                }
                                if peer.rateToPeer > 0 {
                                    Text("↑ \(TRFormat.compactSpeed(peer.rateToPeer))")
                                        .font(.caption2.monospacedDigit().weight(.semibold))
                                        .foregroundStyle(TransmissionTheme.seedingGreen)
                                }
                            }

                            TransmissionProgressBar(
                                progress: peer.progress,
                                color: peer.isSeed ? TransmissionTheme.seedingGreen : TransmissionTheme.downloadingBlue,
                                isCompact: true
                            )
                        }
                        .padding(.vertical, 4)
                        if peer.id != peers.last?.id {
                            Divider()
                        }
                    }
                }
            }
        }
    }

    private func peerSourceChip(_ title: String, count: Int) -> some View {
        VStack(spacing: 2) {
            Text("\(count)")
                .font(.headline.monospacedDigit())
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - 5. Trackers Tab

    private func trackersSection(_ item: TorrentItem) -> some View {
        let trackers = store.trackers(for: item.id)
        let grouped = Dictionary(grouping: trackers, by: \.tier)
        let sortedTiers = grouped.keys.sorted()

        return VStack(spacing: 12) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        isShowingAddTracker = true
                    } label: {
                        Label("Add", systemImage: "plus")
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)

                    Button {
                        editableTrackerText = store.trackerListString(for: item.id)
                        isShowingEditTrackers = true
                    } label: {
                        Label("Edit", systemImage: "pencil")
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)

                    if item.canManualAnnounce {
                        Button {
                            store.reannounceTorrent(item.id)
                        } label: {
                            Label("Update", systemImage: "arrow.clockwise")
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent)
                    }
                }
            }

            if trackers.isEmpty {
                ContentUnavailableView("No Trackers", systemImage: "antenna.radiowaves.left.and.right.slash")
            } else {
                ForEach(sortedTiers, id: \.self) { tier in
                    infoCard(title: "Tier \(tier + 1)") {
                        ForEach(grouped[tier] ?? []) { tracker in
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(tracker.announceURL)
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)
                                    Spacer()
                                    if tracker.isBackup {
                                        Text("Backup")
                                            .font(.caption2)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.primary.opacity(0.08), in: Capsule())
                                    }
                                }

                                Text(tracker.statusText)
                                    .font(.caption)
                                    .foregroundStyle(tracker.hasAnnounced && !tracker.lastAnnounceSucceeded ? TransmissionTheme.errorRed : .secondary)

                                HStack(spacing: 14) {
                                    if tracker.seederCount >= 0 {
                                        Text("Seeders: \(tracker.seederCount)")
                                    }
                                    if tracker.leecherCount >= 0 {
                                        Text("Leechers: \(tracker.leecherCount)")
                                    }
                                    if tracker.downloadCount >= 0 {
                                        Text("Downloads: \(tracker.downloadCount)")
                                    }
                                }
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)

                                if let next = tracker.nextAnnounceTime, next > .now {
                                    Text("Next announce \(next, style: .relative)")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .padding(.vertical, 4)
                            if tracker.id != grouped[tier]?.last?.id {
                                Divider()
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private func infoCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.semibold))
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value)
                .font(.subheadline.monospacedDigit())
                .multilineTextAlignment(.trailing)
        }
    }
}

// MARK: - Recursive File Tree Row

private struct FileNodeRow: View {
    let torrentID: Int
    let node: FileTreeNode
    let depth: Int
    let onPreview: (Int) -> Void
    let onRename: (String, String) -> Void

    @Environment(TransmissionStore.self) private var store
    @State private var isExpanded = true

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                if depth > 0 {
                    Spacer().frame(width: CGFloat(depth) * 14)
                }

                Button {
                    let targetWanted = !node.allWanted
                    store.setFilesWanted(node.fileIndexes, wanted: targetWanted, for: torrentID)
                } label: {
                    Image(systemName: checkSymbol)
                        .font(.title3)
                        .foregroundStyle(node.noneWanted ? Color.secondary : TransmissionTheme.accentRed)
                }
                .buttonStyle(.plain)

                if node.isFolder {
                    Button {
                        withAnimation(.snappy) { isExpanded.toggle() }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tertiary)
                                .frame(width: 10)
                            Image(systemName: isExpanded ? "folder.fill" : "folder")
                                .foregroundStyle(.blue)
                        }
                    }
                    .buttonStyle(.plain)
                } else {
                    Image(systemName: "doc.fill")
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(node.name)
                        .font(.subheadline.weight(node.isFolder ? .semibold : .regular))
                        .lineLimit(1)
                    HStack(spacing: 8) {
                        Text(TRFormat.bytes(node.totalSize))
                        Text("•")
                        Text(TRFormat.percent(node.progress))
                    }
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    TransmissionProgressBar(
                        progress: node.progress,
                        color: node.progress >= 1.0 ? TransmissionTheme.seedingGreen : TransmissionTheme.downloadingBlue,
                        isCompact: true
                    )
                }

                Spacer(minLength: 4)

                Menu {
                    Section("Priority") {
                        ForEach(TorrentPriorityLevel.allCases) { level in
                            Button {
                                store.setFilesPriority(node.fileIndexes, priority: level, for: torrentID)
                            } label: {
                                HStack {
                                    Text(level.label)
                                    if node.priority == level { Image(systemName: "checkmark") }
                                }
                            }
                        }
                    }

                    if let fileIndex = node.fileIndex {
                        Button {
                            onPreview(fileIndex)
                        } label: {
                            Label("Quick Look", systemImage: "eye")
                        }
                    }

                    Button {
                        onRename(node.fullPath, node.name)
                    } label: {
                        Label("Rename…", systemImage: "pencil")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .foregroundStyle(.secondary)
                }
            }
            .padding(12)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            if node.isFolder && isExpanded {
                ForEach(node.children) { child in
                    FileNodeRow(
                        torrentID: torrentID,
                        node: child,
                        depth: depth + 1,
                        onPreview: onPreview,
                        onRename: onRename
                    )
                }
            }
        }
    }

    private var checkSymbol: String {
        if node.allWanted { return "checkmark.circle.fill" }
        if node.noneWanted { return "circle" }
        return "minus.circle.fill"
    }
}

// MARK: - 6. Per-Torrent Options Section (Mac InfoOptionsViewController parity)

private struct InspectorOptionsSection: View {
    let item: TorrentItem
    @Environment(TransmissionStore.self) private var store

    @State private var usesDownloadLimit: Bool
    @State private var downloadLimitKBps: Int
    @State private var usesUploadLimit: Bool
    @State private var uploadLimitKBps: Int
    @State private var usesSessionLimits: Bool
    @State private var ratioMode: Int
    @State private var ratioLimit: Double
    @State private var idleMode: Int
    @State private var idleMinutes: Int
    @State private var priority: TorrentPriorityLevel
    @State private var sequentialDownload: Bool
    @State private var peerLimit: Int

    init(item: TorrentItem) {
        self.item = item
        _usesDownloadLimit = State(initialValue: item.usesDownloadLimit)
        _downloadLimitKBps = State(initialValue: max(1, item.downloadLimitKBps))
        _usesUploadLimit = State(initialValue: item.usesUploadLimit)
        _uploadLimitKBps = State(initialValue: max(1, item.uploadLimitKBps))
        _usesSessionLimits = State(initialValue: item.usesSessionLimits)
        _ratioMode = State(initialValue: item.ratioMode)
        _ratioLimit = State(initialValue: item.ratioLimit)
        _idleMode = State(initialValue: item.idleMode)
        _idleMinutes = State(initialValue: max(1, item.idleLimitMinutes))
        _priority = State(initialValue: item.priority)
        _sequentialDownload = State(initialValue: item.isSequentialDownload)
        _peerLimit = State(initialValue: max(1, item.peerLimit))
    }

    var body: some View {
        VStack(spacing: 14) {
            optionCard("Transfer Bandwidth") {
                Toggle("Stay within global bandwidth limits", isOn: $usesSessionLimits)
                    .onChange(of: usesSessionLimits) { _, val in
                        store.setUsesSessionLimits(val, for: item.id)
                    }

                Divider()

                Toggle("Limit Download", isOn: $usesDownloadLimit)
                    .onChange(of: usesDownloadLimit) { _, val in
                        store.setDownloadLimit(kbps: downloadLimitKBps, enabled: val, for: item.id)
                    }
                if usesDownloadLimit {
                    Stepper("\(downloadLimitKBps) KB/s", value: $downloadLimitKBps, in: 10...500_000, step: 100)
                        .onChange(of: downloadLimitKBps) { _, val in
                            store.setDownloadLimit(kbps: val, enabled: usesDownloadLimit, for: item.id)
                        }
                }

                Divider()

                Toggle("Limit Upload", isOn: $usesUploadLimit)
                    .onChange(of: usesUploadLimit) { _, val in
                        store.setUploadLimit(kbps: uploadLimitKBps, enabled: val, for: item.id)
                    }
                if usesUploadLimit {
                    Stepper("\(uploadLimitKBps) KB/s", value: $uploadLimitKBps, in: 10...500_000, step: 50)
                        .onChange(of: uploadLimitKBps) { _, val in
                            store.setUploadLimit(kbps: val, enabled: usesUploadLimit, for: item.id)
                        }
                }
            }

            optionCard("Seeding Limits") {
                LabeledContent("Seed Ratio Limit") {
                    Picker("Seed Ratio Limit", selection: $ratioMode) {
                        Text("Global Setting").tag(0)
                        Text("Stop at Ratio").tag(1)
                        Text("Unlimited").tag(2)
                    }
                    .labelsHidden()
                    .onChange(of: ratioMode) { _, val in
                        store.setRatioLimit(mode: val, limit: ratioLimit, for: item.id)
                    }
                }

                if ratioMode == 1 {
                    Stepper(String(format: "Ratio: %.2f", ratioLimit), value: $ratioLimit, in: 0.1...50.0, step: 0.25)
                        .onChange(of: ratioLimit) { _, val in
                            store.setRatioLimit(mode: ratioMode, limit: val, for: item.id)
                        }
                }

                Divider()

                LabeledContent("Inactivity Limit") {
                    Picker("Inactivity Limit", selection: $idleMode) {
                        Text("Global Setting").tag(0)
                        Text("Stop if Idle").tag(1)
                        Text("Unlimited").tag(2)
                    }
                    .labelsHidden()
                    .onChange(of: idleMode) { _, val in
                        store.setIdleLimit(mode: val, minutes: idleMinutes, for: item.id)
                    }
                }

                if idleMode == 1 {
                    Stepper("\(idleMinutes) minutes", value: $idleMinutes, in: 1...10_080, step: 5)
                        .onChange(of: idleMinutes) { _, val in
                            store.setIdleLimit(mode: idleMode, minutes: val, for: item.id)
                        }
                }

                Divider()

                Toggle("Remove when finished seeding", isOn: Binding(
                    get: { store.shouldRemoveWhenFinishedSeeding(for: item) },
                    set: { store.setRemoveWhenFinishedSeeding($0, for: item) }
                ))
            }

            optionCard("Priority, Queue & Peers") {
                Picker("Transfer Priority", selection: $priority) {
                    ForEach(TorrentPriorityLevel.allCases) { p in
                        Text(p.label).tag(p)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: priority) { _, val in
                    store.setPriority(val, for: item.id)
                }

                Divider()

                Toggle("Download Pieces Sequentially", isOn: $sequentialDownload)
                    .onChange(of: sequentialDownload) { _, val in
                        store.setSequentialDownload(val, for: item.id)
                    }

                Divider()

                Stepper("Max Peers: \(peerLimit)", value: $peerLimit, in: 1...500, step: 5)
                    .onChange(of: peerLimit) { _, val in
                        store.setPeerLimit(val, for: item.id)
                    }

                Divider()

                HStack {
                    Text("Queue Position")
                    Spacer()
                    Text("#\(item.queuePosition + 1)")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Button {
                        store.setQueuePosition(max(0, item.queuePosition - 1), for: item.id)
                    } label: {
                        Image(systemName: "arrow.up")
                    }
                    .buttonStyle(.bordered)
                    Button {
                        store.setQueuePosition(item.queuePosition + 1, for: item.id)
                    } label: {
                        Image(systemName: "arrow.down")
                    }
                    .buttonStyle(.bordered)
                }

                if !store.groups.isEmpty {
                    Divider()
                    LabeledContent("Transfer Group") {
                        Picker("Transfer Group", selection: Binding(
                            get: { store.torrentGroupAssignments[item.hashString] },
                            set: { store.setGroup($0, for: item) }
                        )) {
                            Text("None").tag(UUID?.none)
                            ForEach(store.groups) { group in
                                Text(group.name).tag(Optional(group.id))
                            }
                        }
                        .labelsHidden()
                    }
                }
            }
        }
    }

    private func optionCard<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.semibold))
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
