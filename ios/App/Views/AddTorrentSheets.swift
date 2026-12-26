import SwiftUI
import UniformTypeIdentifiers

// MARK: - Add Torrent / Magnet Options Sheet (Mac AddWindowController parity)

struct AddTorrentOptionsSheet: View {
    let pending: PendingTorrentAdd

    @Environment(TransmissionStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var unwantedIndexes: Set<Int> = []
    @State private var selectedGroupID: UUID? = nil
    @State private var priority: TorrentPriorityLevel = .normal
    @State private var startImmediately: Bool = true
    @State private var trashSource: Bool = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Transfer") {
                    LabeledContent("Name", value: pending.name)
                    if pending.totalSize > 0 {
                        LabeledContent("Total Size", value: TRFormat.bytes(pending.totalSize))
                    }
                    if pending.pieceCount > 0 {
                        LabeledContent("Pieces", value: "\(pending.pieceCount.formatted()) × \(TRFormat.bytes(UInt64(pending.pieceSize)))")
                    }
                    if pending.magnetLink != nil {
                        LabeledContent("Type", value: "Magnet Link")
                    }
                    if pending.isPrivate {
                        LabeledContent("Privacy", value: "Private Torrent")
                    }
                    if !pending.hashString.isEmpty {
                        Text(pending.hashString)
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Options") {
                    Toggle("Start when added", isOn: $startImmediately)

                    Picker("Priority", selection: $priority) {
                        ForEach(TorrentPriorityLevel.allCases) { p in
                            Text(p.label).tag(p)
                        }
                    }

                    if !store.groups.isEmpty {
                        Picker("Group", selection: $selectedGroupID) {
                            Text("None").tag(UUID?.none)
                            ForEach(store.groups) { group in
                                Text(group.name).tag(Optional(group.id))
                            }
                        }
                    }

                    LabeledContent("Destination") {
                        let path = store.downloadDirectory(forGroupID: selectedGroupID)
                        Text((path as NSString).lastPathComponent)
                            .foregroundStyle(.secondary)
                    }

                    if pending.sourceFileURL != nil {
                        Toggle("Move .torrent file to Trash", isOn: $trashSource)
                    }
                }

                if !pending.files.isEmpty {
                    Section {
                        HStack {
                            Text("\(pending.files.count - unwantedIndexes.count) of \(pending.files.count) files selected")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button(unwantedIndexes.isEmpty ? "Deselect All" : "Select All") {
                                if unwantedIndexes.isEmpty {
                                    unwantedIndexes = Set(pending.files.map(\.id))
                                } else {
                                    unwantedIndexes.removeAll()
                                }
                            }
                            .font(.caption.weight(.semibold))
                        }

                        ForEach(pending.files) { file in
                            let selected = !unwantedIndexes.contains(file.id)
                            Button {
                                if selected {
                                    unwantedIndexes.insert(file.id)
                                } else {
                                    unwantedIndexes.remove(file.id)
                                }
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(selected ? TransmissionTheme.accentRed : .secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(file.path)
                                            .font(.subheadline)
                                            .foregroundStyle(.primary)
                                            .lineLimit(2)
                                        Text(TRFormat.bytes(file.length))
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    } header: {
                        Text("Files")
                    }
                }
            }
            .navigationTitle(pending.magnetLink != nil ? "Add Magnet" : "Add Torrent")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        store.pendingAdd = nil
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        store.confirmAdd(
                            pending,
                            unwantedFileIndexes: unwantedIndexes,
                            groupID: selectedGroupID,
                            priority: priority,
                            startImmediately: startImmediately,
                            trashSourceFile: trashSource
                        )
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                startImmediately = store.settings.startAddedTorrents
                trashSource = store.trashSourceTorrentAfterAdd
                selectedGroupID = store.autoAssignedGroup(name: pending.name, trackers: pending.trackers)?.id
            }
        }
    }
}

// MARK: - Open Magnet Link Sheet

struct AddMagnetSheet: View {
    @Environment(TransmissionStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var magnetText = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("magnet:?xt=urn:btih:…", text: $magnetText, axis: .vertical)
                        .lineLimit(3...6)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.callout, design: .monospaced))
                } header: {
                    Text("Magnet URI")
                } footer: {
                    Text("Transmission also opens magnet: links directly when tapped in Safari, Mail, or Messages.")
                }

                if let clip = store.clipboardMagnetOrTorrentURL(),
                   clip.lowercased().hasPrefix("magnet:"),
                   magnetText.isEmpty {
                    Section {
                        Button {
                            magnetText = clip
                        } label: {
                            Label("Paste Magnet from Clipboard", systemImage: "doc.on.clipboard")
                        }
                    }
                }
            }
            .navigationTitle("Open Magnet Link")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Open") {
                        let link = magnetText
                        dismiss()
                        store.prepareAddMagnet(link)
                    }
                    .fontWeight(.semibold)
                    .disabled(magnetText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

// MARK: - Open Torrent URL Sheet (Mac URLSheetWindowController parity)

struct AddURLSheet: View {
    @Environment(TransmissionStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var urlText = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://example.com/file.torrent", text: $urlText)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Torrent Address")
                } footer: {
                    Text("Enter an HTTP, HTTPS, or magnet URL.")
                }

                if store.isFetchingTorrentURL {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Downloading torrent metadata…")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Open Torrent URL")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Open") {
                        let target = urlText
                        dismiss()
                        Task { await store.fetchAndPrepareTorrentURL(target) }
                    }
                    .fontWeight(.semibold)
                    .disabled(urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

// MARK: - Create .torrent Sheet (Mac CreatorWindowController parity)

struct CreateTorrentSheet: View {
    @Environment(TransmissionStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var sourceURL: URL? = nil
    @State private var isPickingSource = false
    @State private var trackersText = ""
    @State private var comment = ""
    @State private var sourceTag = ""
    @State private var isPrivate = false
    @State private var anonymize = false
    @State private var addAfterCreating = true
    @State private var pieceSizeBytes: UInt32 = 0 // 0 = Auto

    @State private var isCreating = false
    @State private var creationProgress: Double = 0
    @State private var creatorHandle: TRTorrentCreatorHandle? = nil
    @State private var createdTorrentURL: URL? = nil
    @State private var errorMessage: String? = nil

    private let pieceSizes: [(String, UInt32)] = [
        ("Automatic", 0),
        ("32 KB", 32_768),
        ("64 KB", 65_536),
        ("128 KB", 131_072),
        ("256 KB", 262_144),
        ("512 KB", 524_288),
        ("1 MB", 1_048_576),
        ("2 MB", 2_097_152),
        ("4 MB", 4_194_304),
        ("8 MB", 8_388_608),
        ("16 MB", 16_777_216)
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section("Source File or Folder") {
                    Button {
                        isPickingSource = true
                    } label: {
                        HStack {
                            Label(sourceURL?.lastPathComponent ?? "Choose File or Folder…", systemImage: "folder.badge.plus")
                            Spacer()
                            if sourceURL != nil {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                            }
                        }
                    }
                }

                Section {
                    TextField("https://tracker.example.com/announce", text: $trackersText, axis: .vertical)
                        .lineLimit(3...6)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.callout, design: .monospaced))
                } header: {
                    Text("Trackers")
                } footer: {
                    Text("One tracker URL per line. Leave a blank line between tracker tiers.")
                }

                Section("Metadata & Options") {
                    TextField("Comment (optional)", text: $comment)
                    TextField("Source tag (optional)", text: $sourceTag)

                    Picker("Piece Size", selection: $pieceSizeBytes) {
                        ForEach(pieceSizes, id: \.1) { item in
                            Text(item.0).tag(item.1)
                        }
                    }

                    Toggle("Private Torrent", isOn: $isPrivate)
                    Toggle("Anonymize (omit creator & date)", isOn: $anonymize)
                    Toggle("Open & seed immediately", isOn: $addAfterCreating)
                }

                if isCreating {
                    Section("Generating Piece Checksums") {
                        VStack(alignment: .leading, spacing: 8) {
                            ProgressView(value: creationProgress)
                            HStack {
                                Text(TRFormat.percent(creationProgress))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button("Cancel", role: .destructive) {
                                    creatorHandle?.cancel()
                                    isCreating = false
                                }
                                .font(.caption.weight(.semibold))
                            }
                        }
                    }
                }

                if let createdTorrentURL {
                    Section("Created Torrent") {
                        ShareLink(item: createdTorrentURL) {
                            Label("Share \(createdTorrentURL.lastPathComponent)", systemImage: "square.and.arrow.up")
                        }
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(TransmissionTheme.errorRed)
                    }
                }
            }
            .navigationTitle("Create Torrent")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        creatorHandle?.cancel()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        startCreation()
                    }
                    .fontWeight(.semibold)
                    .disabled(sourceURL == nil || isCreating)
                }
            }
            .fileImporter(
                isPresented: $isPickingSource,
                allowedContentTypes: [.item, .folder],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let picked = urls.first {
                    sourceURL = picked
                }
            }
        }
    }

    private func startCreation() {
        guard let sourceURL else { return }
        errorMessage = nil
        createdTorrentURL = nil
        isCreating = true
        creationProgress = 0

        let accessed = sourceURL.startAccessingSecurityScopedResource()

        // Copy into app Downloads folder if seeding immediately so libtransmission has persistent access
        let downloadsDir = store.defaultDownloadDirectoryURL
        try? FileManager.default.createDirectory(at: downloadsDir, withIntermediateDirectories: true)
        let workingSourceURL: URL
        if addAfterCreating {
            let dest = downloadsDir.appendingPathComponent(sourceURL.lastPathComponent)
            if dest.path != sourceURL.path {
                try? FileManager.default.removeItem(at: dest)
                try? FileManager.default.copyItem(at: sourceURL, to: dest)
            }
            workingSourceURL = FileManager.default.fileExists(atPath: dest.path) ? dest : sourceURL
        } else {
            workingSourceURL = sourceURL
        }

        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(workingSourceURL.lastPathComponent).torrent")
        try? FileManager.default.removeItem(at: outputURL)

        let tiers = parseTrackerTiers(trackersText)
        creatorHandle = TRSessionBridge.createTorrent(
            fromPath: workingSourceURL.path,
            outputPath: outputURL.path,
            trackers: tiers,
            comment: comment.isEmpty ? nil : comment,
            source: sourceTag.isEmpty ? nil : sourceTag,
            pieceSize: pieceSizeBytes,
            isPrivate: isPrivate,
            anonymize: anonymize
        ) { progress in
            creationProgress = progress
        } completion: { success, errorMsg in
            if accessed { sourceURL.stopAccessingSecurityScopedResource() }
            isCreating = false
            if success {
                createdTorrentURL = outputURL
                if addAfterCreating, let data = try? Data(contentsOf: outputURL) {
                    store.prepareAddTorrentData(data, sourceURL: nil)
                }
            } else {
                errorMessage = errorMsg ?? "Could not create torrent file."
            }
        }
    }

    private func parseTrackerTiers(_ text: String) -> [[String]] {
        var tiers: [[String]] = []
        var current: [String] = []
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty {
                if !current.isEmpty {
                    tiers.append(current)
                    current = []
                }
            } else {
                current.append(line)
            }
        }
        if !current.isEmpty { tiers.append(current) }
        return tiers
    }
}
