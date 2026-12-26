import SwiftUI

enum AppTab: String, Hashable, CaseIterable, Identifiable {
    case transfers
    case activity
    case log
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .transfers: "Transfers"
        case .activity: "Activity"
        case .log: "Log"
        case .settings: "Settings"
        }
    }

    var symbolName: String {
        switch self {
        case .transfers: "arrow.up.arrow.down.circle"
        case .activity: "chart.xyaxis.line"
        case .log: "text.alignleft"
        case .settings: "gearshape"
        }
    }
}

struct RootView: View {
    @Environment(TransmissionStore.self) private var store
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var selectedTab: AppTab = .transfers
    #if DEBUG
    @State private var debugPresentedSheet: DebugReviewSheet? = nil
    #endif

    var body: some View {
        @Bindable var store = store

        TabView(selection: $selectedTab) {
            Tab(AppTab.transfers.title, systemImage: AppTab.transfers.symbolName, value: AppTab.transfers) {
                TransfersContainerView()
            }
            .badge(store.activeTorrentCount)

            Tab(AppTab.activity.title, systemImage: AppTab.activity.symbolName, value: AppTab.activity) {
                NavigationStack {
                    ActivityView()
                }
            }

            Tab(AppTab.log.title, systemImage: AppTab.log.symbolName, value: AppTab.log) {
                NavigationStack {
                    MessageLogView()
                }
            }

            Tab(AppTab.settings.title, systemImage: AppTab.settings.symbolName, value: AppTab.settings) {
                NavigationStack {
                    SettingsView()
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory {
            GlobalSpeedAccessoryBar()
        }
        .sheet(item: $store.pendingAdd) { pending in
            AddTorrentOptionsSheet(pending: pending)
        }
        #if DEBUG
        .sheet(item: $debugPresentedSheet) { screen in
            switch screen {
            case .quickLimits:
                GlobalQuickOptionsSheet()
                    .presentationDetents([.medium])
            case .addMagnet:
                AddMagnetSheet()
            case .createTorrent:
                CreateTorrentSheet()
            case .groups:
                NavigationStack {
                    TransferGroupsSettingsView()
                }
            }
        }
        #endif
        .alert("Transmission", item: $store.activeAlertMessage) { _ in
            Button("OK", role: .cancel) {}
        } message: { message in
            Text(message)
        }
        #if DEBUG
        .task {
            applyDebugReviewLaunchArgument()
        }
        #endif
    }

    #if DEBUG
    private func applyDebugReviewLaunchArgument() {
        guard let arg = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--review-screen=") }) else {
            return
        }
        let target = String(arg.dropFirst("--review-screen=".count))
        switch target {
        case "transfers":
            selectedTab = .transfers
        case "activity":
            selectedTab = .activity
        case "log":
            selectedTab = .log
        case "settings":
            selectedTab = .settings
        case "quick-limits":
            selectedTab = .transfers
            debugPresentedSheet = .quickLimits
        case "add-magnet":
            selectedTab = .transfers
            debugPresentedSheet = .addMagnet
        case "create-torrent":
            selectedTab = .transfers
            debugPresentedSheet = .createTorrent
        case "groups":
            selectedTab = .settings
            debugPresentedSheet = .groups
        case "add-options":
            selectedTab = .transfers
            store.pendingAdd = PendingTorrentAdd(
                data: nil,
                magnetLink: nil,
                sourceFileURL: nil,
                name: "Ubuntu 26.04.1 LTS Desktop (ARM64)",
                hashString: "a8e19d44f60c321b5c9f11a084e19b31c4f0d921",
                totalSize: 5_242_880_000,
                pieceCount: 10_000,
                pieceSize: 524_288,
                isPrivate: false,
                comment: "Official Ubuntu 26.04 LTS ARM64 ISO image",
                creator: "mktorrent 1.1",
                trackers: ["https://torrent.ubuntu.com/announce"],
                files: [
                    .init(id: 0, path: "ubuntu-26.04.1-desktop-arm64.iso", length: 5_242_000_000),
                    .init(id: 1, path: "SHA256SUMS", length: 1_024),
                    .init(id: 2, path: "SHA256SUMS.gpg", length: 833)
                ]
            )
        default:
            break
        }
    }
    #endif
}

#if DEBUG
private enum DebugReviewSheet: String, Identifiable {
    case quickLimits = "quick-limits"
    case addMagnet = "add-magnet"
    case createTorrent = "create-torrent"
    case groups = "groups"

    var id: String { rawValue }
}
#endif

/// Adapts seamlessly between single-column NavigationStack (folded iPhone / compact)
/// and side-by-side NavigationSplitView (unfolded iPhone Duo / iPad / regular width).
private struct TransfersContainerView: View {
    @Environment(TransmissionStore.self) private var store
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var compactPath: [Int] = []

    var body: some View {
        @Bindable var store = store

        if horizontalSizeClass == .regular {
            NavigationSplitView(columnVisibility: $columnVisibility) {
                TransfersView(usesSplitSelection: true)
                    .navigationSplitViewColumnWidth(min: 340, ideal: 410, max: 520)
            } detail: {
                if let id = store.selectedTorrentID,
                   let item = store.torrents.first(where: { $0.id == id }) {
                    NavigationStack {
                        TorrentInspectorView(torrentID: item.id)
                    }
                } else {
                    ContentUnavailableView {
                        Label("Select a Transfer", systemImage: "arrow.up.arrow.down.circle")
                    } description: {
                        Text("Choose a torrent from the list to inspect its pieces, files, peers, trackers, and options.")
                    }
                }
            }
            .navigationSplitViewStyle(.balanced)
            #if DEBUG
            .task {
                if let arg = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--review-screen=inspector-") }),
                   store.selectedTorrentID == nil {
                    store.selectedTorrentID = arg.contains("files") ? 2 : 1
                }
            }
            #endif
        } else {
            NavigationStack(path: $compactPath) {
                TransfersView(usesSplitSelection: false)
                    .navigationDestination(for: Int.self) { torrentID in
                        TorrentInspectorView(torrentID: torrentID)
                    }
            }
            #if DEBUG
            .task {
                if let arg = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--review-screen=inspector-") }),
                   !arg.isEmpty,
                   compactPath.isEmpty {
                    let targetID = arg.contains("files") ? 2 : 1
                    compactPath = [targetID]
                }
            }
            #endif
        }
    }
}

/// Floating Liquid Glass bottom accessory bar displaying aggregate ↓ / ↑ speeds and Turtle Mode toggle.
/// Tapping the speed summary opens the Quick Bandwidth & Limits sheet (Mac GlobalOptionsPopover parity).
private struct GlobalSpeedAccessoryBar: View {
    @Environment(TransmissionStore.self) private var store
    @State private var isShowingQuickLimits = false

    var body: some View {
        HStack(spacing: 10) {
            Button {
                withAnimation(.snappy) {
                    store.toggleTurtleMode()
                }
            } label: {
                Image(systemName: store.settings.altSpeedEnabled ? "tortoise.fill" : "tortoise")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(store.settings.altSpeedEnabled ? TransmissionTheme.turtleTeal : .secondary)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(store.settings.altSpeedEnabled ? "Disable Speed Limit Mode" : "Enable Speed Limit Mode")

            Button {
                isShowingQuickLimits = true
            } label: {
                ViewThatFits(in: .horizontal) {
                    speedAccessoryRow(compactCount: false)
                    speedAccessoryRow(compactCount: true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Global Speed and Seeding Limits")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .sheet(isPresented: $isShowingQuickLimits) {
            GlobalQuickOptionsSheet()
                .presentationDetents([.medium])
        }
    }

    @ViewBuilder
    private func speedAccessoryRow(compactCount: Bool) -> some View {
        HStack(spacing: compactCount ? 8 : 10) {
            HStack(spacing: 3) {
                Image(systemName: "arrow.down")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(TransmissionTheme.downloadingBlue)
                Text(TRFormat.compactSpeed(store.totalDownloadSpeed))
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)

            HStack(spacing: 3) {
                Image(systemName: "arrow.up")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(TransmissionTheme.seedingGreen)
                Text(TRFormat.compactSpeed(store.totalUploadSpeed))
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)

            Spacer(minLength: 4)

            if store.settings.altSpeedEnabled {
                Text("Turtle")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(TransmissionTheme.turtleTeal)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(TransmissionTheme.turtleTeal.opacity(0.14), in: Capsule())
            } else if !compactCount {
                Text("\(store.torrents.count) \(store.torrents.count == 1 ? "transfer" : "transfers")")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
    }
}

private struct GlobalQuickOptionsSheet: View {
    @Environment(TransmissionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft = SessionSettingsModel()
    @State private var didLoad = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Bandwidth Limits") {
                    Toggle(isOn: $draft.altSpeedEnabled) {
                        HStack(spacing: 10) {
                            Image(systemName: "tortoise.fill")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(TransmissionTheme.turtleTeal)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Turtle Mode")
                                Text("\(draft.altSpeedDownKBps)↓ / \(draft.altSpeedUpKBps)↑ KB/s")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    Toggle("Limit Download", isOn: $draft.downloadSpeedLimited)
                    if draft.downloadSpeedLimited {
                        Stepper("\(draft.downloadSpeedLimitKBps) KB/s", value: $draft.downloadSpeedLimitKBps, in: 10...500_000, step: 100)
                    }

                    Toggle("Limit Upload", isOn: $draft.uploadSpeedLimited)
                    if draft.uploadSpeedLimited {
                        Stepper("\(draft.uploadSpeedLimitKBps) KB/s", value: $draft.uploadSpeedLimitKBps, in: 10...500_000, step: 50)
                    }
                }

                Section("Default Seeding Limits") {
                    Toggle("Stop Seeding at Ratio", isOn: $draft.ratioLimited)
                    if draft.ratioLimited {
                        Stepper(String(format: "Ratio: %.2f", draft.ratioLimit), value: $draft.ratioLimit, in: 0.1...50.0, step: 0.25)
                    }

                    Toggle("Stop Seeding if Idle", isOn: $draft.idleLimited)
                    if draft.idleLimited {
                        Stepper("\(draft.idleLimitMinutes) min", value: $draft.idleLimitMinutes, in: 1...10_080, step: 5)
                    }
                }
            }
            .navigationTitle("Quick Limits")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .onAppear {
                if !didLoad {
                    draft = store.settings
                    didLoad = true
                }
            }
            .onChange(of: draft) { _, newValue in
                guard didLoad else { return }
                store.applySettings(newValue)
            }
        }
    }
}
