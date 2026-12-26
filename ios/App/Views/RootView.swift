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
        .alert("Transmission", item: $store.activeAlertMessage) { _ in
            Button("OK", role: .cancel) {}
        } message: { message in
            Text(message)
        }
    }
}

/// Adapts seamlessly between single-column NavigationStack (folded iPhone / compact)
/// and side-by-side NavigationSplitView (unfolded iPhone Duo / iPad / regular width).
private struct TransfersContainerView: View {
    @Environment(TransmissionStore.self) private var store
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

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
        } else {
            NavigationStack {
                TransfersView(usesSplitSelection: false)
                    .navigationDestination(for: Int.self) { torrentID in
                        TorrentInspectorView(torrentID: torrentID)
                    }
            }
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
                HStack(spacing: 10) {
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
                    } else {
                        Text("\(store.torrents.count) \(store.torrents.count == 1 ? "transfer" : "transfers")")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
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
                        Label("Turtle Mode (\(draft.altSpeedDownKBps)↓ / \(draft.altSpeedUpKBps)↑ KB/s)", systemImage: "tortoise.fill")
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
