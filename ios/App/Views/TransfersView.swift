import SwiftUI
import UniformTypeIdentifiers

struct TransfersView: View {
    let usesSplitSelection: Bool

    @Environment(TransmissionStore.self) private var store
    @State private var isShowingFileImporter = false
    @State private var isShowingMagnetSheet = false
    @State private var isShowingURLSheet = false
    @State private var isShowingCreatorSheet = false
    @State private var isSelecting = false
    @State private var selectedIDs: Set<Int> = []
    @State private var torrentPendingRemoval: TorrentItem? = nil
    @State private var isConfirmingBulkRemoval = false
    @State private var torrentPendingRename: TorrentItem? = nil
    @State private var renameText: String = ""
    @State private var torrentPendingMove: TorrentItem? = nil
    @State private var moveSubfolderText: String = ""

    var body: some View {
        @Bindable var store = store

        ZStack(alignment: .bottom) {
            Group {
                if store.torrents.isEmpty {
                    emptyStateView
                } else {
                    transfersScrollView
                }
            }

            if isSelecting && !selectedIDs.isEmpty {
                multiSelectActionBar
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .navigationTitle("Transmission")
        .navigationSubtitle(subtitleText)
        .searchable(text: $store.searchText, prompt: "Search transfers, hashes, trackers")
        .searchToolbarBehavior(.minimize)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(isSelecting ? "Done" : "Select") {
                    withAnimation(.snappy) {
                        isSelecting.toggle()
                        if !isSelecting { selectedIDs.removeAll() }
                    }
                }
            }

            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    withAnimation(.snappy) {
                        store.toggleTurtleMode()
                    }
                } label: {
                    Image(systemName: store.settings.altSpeedEnabled ? "tortoise.fill" : "tortoise")
                        .foregroundStyle(store.settings.altSpeedEnabled ? TransmissionTheme.turtleTeal : .primary)
                }
                .accessibilityLabel("Speed Limit Mode")

                Menu {
                    Section("Sort By") {
                        ForEach(TransferSort.allCases) { option in
                            Button {
                                if store.sortOption == option {
                                    store.sortAscending.toggle()
                                } else {
                                    store.sortOption = option
                                    store.sortAscending = true
                                }
                            } label: {
                                HStack {
                                    Text(option.rawValue)
                                    if store.sortOption == option {
                                        Image(systemName: store.sortAscending ? "chevron.up" : "chevron.down")
                                    }
                                }
                            }
                        }
                    }

                    if !store.groups.isEmpty {
                        Section("Group Filter") {
                            Button {
                                store.selectedGroupFilter = nil
                            } label: {
                                HStack {
                                    Text("All Groups")
                                    if store.selectedGroupFilter == nil {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                            ForEach(store.groups) { group in
                                Button {
                                    store.selectedGroupFilter = group.id
                                } label: {
                                    HStack {
                                        Label(group.name, systemImage: "circle.fill")
                                            .tint(group.colorPreset.color)
                                        if store.selectedGroupFilter == group.id {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
                .accessibilityLabel("Sort and Filter")
            }
            .visibilityPriority(.high)

            ToolbarItem(placement: .topBarPinnedTrailing) {
                Menu {
                    Button {
                        isShowingMagnetSheet = true
                    } label: {
                        Label("Open Magnet Link…", systemImage: "link")
                    }

                    Button {
                        isShowingFileImporter = true
                    } label: {
                        Label("Open .torrent File…", systemImage: "doc.badge.plus")
                    }

                    Button {
                        isShowingURLSheet = true
                    } label: {
                        Label("Open Torrent URL…", systemImage: "globe")
                    }

                    if let clip = store.clipboardMagnetOrTorrentURL() {
                        Button {
                            if clip.lowercased().hasPrefix("magnet:") {
                                store.prepareAddMagnet(clip)
                            } else {
                                Task { await store.fetchAndPrepareTorrentURL(clip) }
                            }
                        } label: {
                            Label("Paste from Clipboard", systemImage: "doc.on.clipboard")
                        }
                    }

                    Divider()

                    Button {
                        isShowingCreatorSheet = true
                    } label: {
                        Label("Create .torrent File…", systemImage: "plus.square.on.square")
                    }
                } label: {
                    Image(systemName: "plus")
                        .fontWeight(.semibold)
                }
                .accessibilityLabel("Add Transfer")
            }

            ToolbarOverflowMenu {
                Button {
                    store.startAll()
                } label: {
                    Label("Start All Transfers", systemImage: "play.fill")
                }

                Button {
                    store.pauseAll()
                } label: {
                    Label("Pause All Transfers", systemImage: "pause.fill")
                }

                Button {
                    store.resumeWaiting()
                } label: {
                    Label("Resume Waiting", systemImage: "forward.end.fill")
                }

                Button {
                    store.clearCompleted()
                } label: {
                    Label("Clear Completed", systemImage: "checkmark.circle.badge.xmark")
                }

                Divider()

                Button {
                    store.rowStyle = store.rowStyle == .detailed ? .compact : .detailed
                } label: {
                    Label(
                        store.rowStyle == .detailed ? "Use Compact View" : "Use Detailed View",
                        systemImage: store.rowStyle == .detailed ? "rectangle.compress.vertical" : "rectangle.expand.vertical"
                    )
                }

                Button {
                    store.showPiecesBarInList.toggle()
                } label: {
                    Label(
                        store.showPiecesBarInList ? "Show Standard Progress Bar" : "Show Pieces Bar",
                        systemImage: "square.grid.3x1.below.line.grid.1x2"
                    )
                }
            }
        }
        .fileImporter(
            isPresented: $isShowingFileImporter,
            allowedContentTypes: [.torrent, .data],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                for url in urls {
                    store.handleIncomingURL(url)
                }
            case .failure(let error):
                store.activeAlertMessage = error.localizedDescription
            }
        }
        .sheet(isPresented: $isShowingMagnetSheet) {
            AddMagnetSheet()
        }
        .sheet(isPresented: $isShowingURLSheet) {
            AddURLSheet()
        }
        .sheet(isPresented: $isShowingCreatorSheet) {
            CreateTorrentSheet()
        }
        .confirmationDialog("Remove Transfer?", item: $torrentPendingRemoval, titleVisibility: .visible) { item in
            Button("Remove from List", role: .destructive) {
                store.removeTorrent(item.id, deleteLocalData: false)
            }
            Button("Remove & Delete Data", role: .destructive) {
                store.removeTorrent(item.id, deleteLocalData: true)
            }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            Text("\"\(item.name)\" will be removed from Transmission.")
        }
        .confirmationDialog("Remove \(selectedIDs.count) Transfers?", isPresented: $isConfirmingBulkRemoval, titleVisibility: .visible) {
            Button("Remove from List", role: .destructive) {
                for id in selectedIDs { store.removeTorrent(id, deleteLocalData: false) }
                selectedIDs.removeAll()
                isSelecting = false
            }
            Button("Remove & Delete Data", role: .destructive) {
                for id in selectedIDs { store.removeTorrent(id, deleteLocalData: true) }
                selectedIDs.removeAll()
                isSelecting = false
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Rename Transfer", item: $torrentPendingRename) { item in
            TextField("New name", text: $renameText)
            Button("Rename") {
                let target = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !target.isEmpty else { return }
                Task {
                    if let err = await store.renameTorrent(item.id, oldPath: item.name, newName: target) {
                        store.activeAlertMessage = err
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            Text("Rename \"\(item.name)\" and its top-level data path.")
        }
        .alert("Move Data Folder", item: $torrentPendingMove) { item in
            TextField("Subfolder inside Downloads (blank for root)", text: $moveSubfolderText)
            Button("Move") {
                store.moveTorrent(item.id, toSubfolder: moveSubfolderText, moveData: true)
            }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            Text("Move local data for \"\(item.name)\" to a subfolder inside Transmission's Downloads folder.")
        }
        .onDrop(of: [.torrent, .fileURL, .url, .plainText], isTargeted: nil) { providers in
            handleDroppedProviders(providers)
        }
    }

    private func handleDroppedProviders(_ providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.torrent.identifier) {
                accepted = true
                provider.loadDataRepresentation(forTypeIdentifier: UTType.torrent.identifier) { data, _ in
                    guard let data else { return }
                    Task { @MainActor in store.prepareAddTorrentData(data) }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                accepted = true
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in store.handleIncomingURL(url) }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                accepted = true
                _ = provider.loadObject(ofClass: String.self) { text, _ in
                    guard let text, text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("magnet:") else { return }
                    Task { @MainActor in store.prepareAddMagnet(text) }
                }
            }
        }
        return accepted
    }

    private var subtitleText: String {
        if store.torrents.isEmpty {
            return "Ready"
        }
        var parts: [String] = []
        if store.downloadingTorrentCount > 0 { parts.append("\(store.downloadingTorrentCount) downloading") }
        if store.seedingTorrentCount > 0 { parts.append("\(store.seedingTorrentCount) seeding") }
        if parts.isEmpty {
            return "\(store.torrents.count) \(store.torrents.count == 1 ? "transfer" : "transfers")"
        }
        return parts.joined(separator: " • ")
    }

    private var filterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(TransferFilter.allCases) { filter in
                        let isSelected = store.selectedFilter == filter
                        let count = filterCount(for: filter)
                        Button {
                            withAnimation(.snappy) {
                                store.selectedFilter = filter
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Text(filter.rawValue)
                                    .font(.subheadline.weight(isSelected ? .semibold : .medium))
                                if count > 0 || filter == .all {
                                    Text("\(count)")
                                        .font(.caption2.monospacedDigit().weight(.semibold))
                                        .foregroundStyle(isSelected ? .white.opacity(0.9) : .secondary)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .foregroundStyle(isSelected ? .white : .primary)
                            .glassEffect(
                                isSelected
                                    ? .regular.tint(TransmissionTheme.accentRed).interactive()
                                    : .regular.interactive(),
                                in: .capsule
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }
        }
    }

    private func filterCount(for filter: TransferFilter) -> Int {
        switch filter {
        case .all: store.torrents.count
        case .active: store.torrents.filter { $0.isTransmitting || $0.status == .checking }.count
        case .downloading: store.downloadingTorrentCount
        case .seeding: store.seedingTorrentCount
        case .paused: store.pausedTorrentCount
        case .completed: store.completedTorrentCount
        case .errors: store.errorTorrentCount
        }
    }

    private var transfersScrollView: some View {
        let items = store.filteredTorrents
        let canReorder = store.sortOption == .queueOrder && store.selectedFilter == .all && store.searchText.isEmpty && store.selectedGroupFilter == nil && !isSelecting

        return ScrollView {
            VStack(spacing: 10) {
                filterStrip

                if let groupID = store.selectedGroupFilter,
                   let group = store.groups.first(where: { $0.id == groupID }) {
                    HStack {
                        Label("Group: \(group.name)", systemImage: "circle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(group.colorPreset.color)
                        Spacer()
                        Button("Clear") {
                            store.selectedGroupFilter = nil
                        }
                        .font(.caption.weight(.semibold))
                    }
                    .padding(.horizontal, 18)
                }

                if items.isEmpty {
                    ContentUnavailableView.search(text: store.searchText.isEmpty ? store.selectedFilter.rawValue : store.searchText)
                        .padding(.top, 48)
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(items) { item in
                            rowContainer(for: item)
                                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                    Button {
                                        store.togglePlayPause(item)
                                    } label: {
                                        Label(
                                            item.status.isActive ? "Pause" : "Resume",
                                            systemImage: item.status.isActive ? "pause.fill" : "play.fill"
                                        )
                                    }
                                    .tint(item.status.isActive ? .orange : TransmissionTheme.downloadingBlue)

                                    Button {
                                        store.verifyTorrent(item.id)
                                    } label: {
                                        Label("Verify", systemImage: "checkmark.shield")
                                    }
                                    .tint(TransmissionTheme.checkingYellow)
                                }
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button(role: .destructive) {
                                        torrentPendingRemoval = item
                                    } label: {
                                        Label("Remove", systemImage: "trash")
                                    }

                                    if item.canManualAnnounce {
                                        Button {
                                            store.reannounceTorrent(item.id)
                                        } label: {
                                            Label("Reannounce", systemImage: "antenna.radiowaves.left.and.right")
                                        }
                                        .tint(.indigo)
                                    }
                                }
                                .contextMenu {
                                    torrentContextMenu(for: item)
                                }
                        }
                        .reorderable()
                    }
                    .reorderContainer(for: TorrentItem.self) { difference in
                        guard canReorder else { return }
                        var ordered = items
                        applyReorder(difference, to: &ordered)
                        store.reorderQueue(orderedIDs: ordered.map(\.id))
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, isSelecting ? 84 : 24)
                }
            }
        }
        .background(Color(.systemGroupedBackground))
        .swipeActionsContainer()
    }

    @ViewBuilder
    private func rowContainer(for item: TorrentItem) -> some View {
        let isSelectedInSplit = usesSplitSelection && store.selectedTorrentID == item.id
        let isMultiSelected = selectedIDs.contains(item.id)

        if isSelecting {
            Button {
                if isMultiSelected {
                    selectedIDs.remove(item.id)
                } else {
                    selectedIDs.insert(item.id)
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: isMultiSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isMultiSelected ? TransmissionTheme.accentRed : .secondary)
                    TransferRowView(item: item, isSelected: isMultiSelected)
                }
            }
            .buttonStyle(.plain)
        } else if usesSplitSelection {
            Button {
                store.selectedTorrentID = item.id
            } label: {
                TransferRowView(item: item, isSelected: isSelectedInSplit)
            }
            .buttonStyle(.plain)
        } else {
            NavigationLink(value: item.id) {
                TransferRowView(item: item, isSelected: false)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func torrentContextMenu(for item: TorrentItem) -> some View {
        Button {
            store.togglePlayPause(item)
        } label: {
            Label(item.status.isActive ? "Pause" : "Resume", systemImage: item.status.isActive ? "pause.fill" : "play.fill")
        }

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

        Menu("Priority") {
            ForEach(TorrentPriorityLevel.allCases) { level in
                Button {
                    store.setPriority(level, for: item.id)
                } label: {
                    HStack {
                        Text(level.label)
                        if item.priority == level { Image(systemName: "checkmark") }
                    }
                }
            }
        }

        if !store.groups.isEmpty {
            Menu("Group") {
                Button("None") { store.setGroup(nil, for: item) }
                ForEach(store.groups) { group in
                    Button {
                        store.setGroup(group.id, for: item)
                    } label: {
                        Label(group.name, systemImage: "circle.fill")
                    }
                }
            }
        }

        Button {
            UIPasteboard.general.string = store.magnetLink(for: item.id)
        } label: {
            Label("Copy Magnet Link", systemImage: "link")
        }

        Button {
            renameText = item.name
            torrentPendingRename = item
        } label: {
            Label("Rename…", systemImage: "pencil")
        }

        Button {
            moveSubfolderText = ""
            torrentPendingMove = item
        } label: {
            Label("Move Data File…", systemImage: "folder")
        }

        Divider()

        Button(role: .destructive) {
            torrentPendingRemoval = item
        } label: {
            Label("Remove…", systemImage: "trash")
        }
    }

    private var multiSelectActionBar: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 14) {
                Button {
                    for id in selectedIDs { store.startTorrent(id) }
                } label: {
                    Image(systemName: "play.fill")
                        .frame(width: 36, height: 36)
                }
                .accessibilityLabel("Resume Selected")

                Button {
                    for id in selectedIDs { store.stopTorrent(id) }
                } label: {
                    Image(systemName: "pause.fill")
                        .frame(width: 36, height: 36)
                }
                .accessibilityLabel("Pause Selected")

                Button {
                    for id in selectedIDs { store.verifyTorrent(id) }
                } label: {
                    Image(systemName: "checkmark.shield")
                        .frame(width: 36, height: 36)
                }
                .accessibilityLabel("Verify Selected")

                Spacer()

                Text("\(selectedIDs.count) selected")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                Button(role: .destructive) {
                    isConfirmingBulkRemoval = true
                } label: {
                    Image(systemName: "trash")
                        .frame(width: 36, height: 36)
                }
                .accessibilityLabel("Remove Selected")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
    }

    private var emptyStateView: some View {
        ContentUnavailableView {
            VStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(TransmissionTheme.accentRed.gradient)
                        .frame(width: 76, height: 76)
                        .shadow(color: TransmissionTheme.accentRed.opacity(0.32), radius: 14, y: 6)
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(.white)
                }
                Text("No Transfers")
                    .font(.title2.bold())
            }
        } description: {
            Text("Add a magnet link, open a .torrent file from Files or Safari, or create a new torrent to start transferring with Transmission.")
        } actions: {
            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 12) {
                    Button {
                        isShowingMagnetSheet = true
                    } label: {
                        Label("Magnet Link", systemImage: "link")
                            .fontWeight(.semibold)
                    }
                    .buttonStyle(.glassProminent)

                    Button {
                        isShowingFileImporter = true
                    } label: {
                        Label("Open File", systemImage: "doc.badge.plus")
                    }
                    .buttonStyle(.glass)
                }
            }
        }
        .padding()
    }

    private func applyReorder(
        _ difference: ReorderDifference<TorrentItem.ID, ReorderableSingleCollectionIdentifier>,
        to collection: inout [TorrentItem]
    ) {
        let moving = Set(difference.sources)
        guard !moving.isEmpty else { return }
        var moved: [TorrentItem] = []
        moved.reserveCapacity(moving.count)
        collection.removeAll { element in
            guard moving.contains(element.id) else { return false }
            moved.append(element)
            return true
        }
        switch difference.destination.position {
        case .before(let id):
            let index = collection.firstIndex { $0.id == id } ?? collection.endIndex
            collection.insert(contentsOf: moved, at: index)
        case .end:
            collection.append(contentsOf: moved)
        }
    }
}
