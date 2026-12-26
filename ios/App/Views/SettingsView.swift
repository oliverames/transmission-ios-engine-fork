import SwiftUI

struct SettingsView: View {
    @Environment(TransmissionStore.self) private var store
    @State private var draft = SessionSettingsModel()
    @State private var didLoad = false

    var body: some View {
        @Bindable var store = store

        Form {
            Section {
                Toggle("Show Add Options Sheet", isOn: $store.showAddOptionsSheet)
                Toggle("Start Added Transfers Automatically", isOn: $draft.startAddedTorrents)
                Toggle("Move .torrent to Trash After Adding", isOn: $store.trashSourceTorrentAfterAdd)
                Toggle("Verify Data on Completion", isOn: $draft.verifyOnCompletion)
                Toggle("Append .part to Incomplete Files", isOn: $draft.renamePartialFiles)
                Toggle("Use Incomplete Folder", isOn: $draft.incompleteDirEnabled)

                LabeledContent("Files Location") {
                    Text("On My iPhone / Transmission / Downloads")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }

                NavigationLink {
                    TransferGroupsSettingsView()
                } label: {
                    LabeledContent("Transfer Groups", value: "\(store.groups.count)")
                }
            } header: {
                Text("Transfers")
            } footer: {
                Text("Downloaded files are exposed directly in Apple's Files app under Transmission → Downloads.")
            }

            Section("Queues & Seeding") {
                Toggle("Download Queue Limit", isOn: $draft.downloadQueueEnabled)
                if draft.downloadQueueEnabled {
                    Stepper("Max Active Downloads: \(draft.downloadQueueSize)", value: $draft.downloadQueueSize, in: 1...50)
                }

                Toggle("Seed Queue Limit", isOn: $draft.seedQueueEnabled)
                if draft.seedQueueEnabled {
                    Stepper("Max Active Seeds: \(draft.seedQueueSize)", value: $draft.seedQueueSize, in: 1...50)
                }

                Toggle("Ignore Stalled Transfers in Queue", isOn: $draft.queueStalledEnabled)
                if draft.queueStalledEnabled {
                    Stepper("Stalled After: \(draft.queueStalledMinutes) min", value: $draft.queueStalledMinutes, in: 1...240, step: 5)
                }

                Toggle("Stop Seeding at Ratio", isOn: $draft.ratioLimited)
                if draft.ratioLimited {
                    Stepper(String(format: "Default Ratio: %.2f", draft.ratioLimit), value: $draft.ratioLimit, in: 0.1...50.0, step: 0.25)
                }

                Toggle("Stop Seeding if Idle", isOn: $draft.idleLimited)
                if draft.idleLimited {
                    Stepper("Idle Limit: \(draft.idleLimitMinutes) min", value: $draft.idleLimitMinutes, in: 1...10_080, step: 5)
                }

                Toggle("Remove Transfer When Finished Seeding", isOn: $store.removeWhenFinishedSeedingDefault)
            }

            Section {
                TextField("One tracker URL per line", text: $draft.defaultTrackers, axis: .vertical)
                    .lineLimit(2...5)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(.callout, design: .monospaced))
            } header: {
                Text("Default Public Trackers")
            } footer: {
                Text("Automatically appended to all newly added public torrents.")
            }

            Section("Bandwidth & Turtle Mode") {
                Toggle("Global Download Limit", isOn: $draft.downloadSpeedLimited)
                if draft.downloadSpeedLimited {
                    Stepper("\(draft.downloadSpeedLimitKBps) KB/s", value: $draft.downloadSpeedLimitKBps, in: 10...500_000, step: 100)
                }

                Toggle("Global Upload Limit", isOn: $draft.uploadSpeedLimited)
                if draft.uploadSpeedLimited {
                    Stepper("\(draft.uploadSpeedLimitKBps) KB/s", value: $draft.uploadSpeedLimitKBps, in: 10...500_000, step: 50)
                }

                Toggle(isOn: $draft.altSpeedEnabled) {
                    Label("Turtle Mode (Speed Limit)", systemImage: "tortoise.fill")
                }
                Stepper("Turtle Download: \(draft.altSpeedDownKBps) KB/s", value: $draft.altSpeedDownKBps, in: 5...100_000, step: 25)
                Stepper("Turtle Upload: \(draft.altSpeedUpKBps) KB/s", value: $draft.altSpeedUpKBps, in: 5...100_000, step: 25)

                Toggle("Scheduled Turtle Mode", isOn: $draft.altSpeedTimeEnabled)
                if draft.altSpeedTimeEnabled {
                    NavigationLink {
                        AltSpeedScheduleView(draft: $draft)
                    } label: {
                        LabeledContent("Schedule") {
                            Text("\(TRFormat.minutesOfDay(draft.altSpeedTimeBeginMinutes)) – \(TRFormat.minutesOfDay(draft.altSpeedTimeEndMinutes))")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section("Peers & Network") {
                HStack {
                    Text("Listening Port")
                    Spacer()
                    TextField("51413", value: $draft.peerPort, format: .number.grouping(.never))
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 80)
                }

                HStack {
                    Button("Randomize Port") {
                        store.randomizePeerPort()
                        draft.peerPort = store.settings.peerPort
                    }
                    Spacer()
                    Button {
                        store.applySettings(draft)
                        Task { await store.checkPeerPortOpen() }
                    } label: {
                        switch store.portCheckStatus {
                        case .checking:
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.small)
                                Text("Checking…")
                            }
                        case .open:
                            Label("Port Open", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(TransmissionTheme.seedingGreen)
                        case .closed:
                            Label("Port Closed", systemImage: "xmark.circle.fill")
                                .foregroundStyle(TransmissionTheme.errorRed)
                        case .error:
                            Label("Check Failed", systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(TransmissionTheme.checkingYellow)
                        case .unknown:
                            Text("Test Port")
                        }
                    }
                }

                Toggle("Randomize Port on Launch", isOn: $draft.peerPortRandomOnStart)
                Toggle("Automatic Port Mapping (UPnP / NAT-PMP)", isOn: $draft.portForwardingEnabled)

                Picker("Encryption", selection: $draft.encryptionMode) {
                    Text("Allow Unencrypted").tag(0)
                    Text("Prefer Encrypted").tag(1)
                    Text("Require Encrypted").tag(2)
                }

                Stepper("Global Peer Limit: \(draft.peerLimitGlobal)", value: $draft.peerLimitGlobal, in: 10...2000, step: 10)
                Stepper("Per-Torrent Peer Limit: \(draft.peerLimitPerTorrent)", value: $draft.peerLimitPerTorrent, in: 5...500, step: 5)

                Toggle("DHT (Distributed Hash Table)", isOn: $draft.dhtEnabled)
                Toggle("PEX (Peer Exchange)", isOn: $draft.pexEnabled)
                Toggle("LPD (Local Peer Discovery)", isOn: $draft.lpdEnabled)
                Toggle("µTP (Micro Transport Protocol)", isOn: $draft.utpEnabled)
            }

            Section {
                Toggle("Enable IP Blocklist", isOn: $draft.blocklistEnabled)
                TextField("Blocklist URL (.gz or .txt)", text: $draft.blocklistURL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                HStack {
                    Button {
                        store.applySettings(draft)
                        Task { await store.updateBlocklist() }
                    } label: {
                        if store.isUpdatingBlocklist {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.small)
                                Text("Updating Blocklist…")
                            }
                        } else {
                            Text("Update Blocklist")
                        }
                    }
                    .disabled(store.isUpdatingBlocklist || draft.blocklistURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    Spacer()

                    Text("\(store.settings.blocklistRuleCount.formatted()) rules")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                if let status = store.blocklistUpdateStatus {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Blocklist")
            }

            Section {
                Toggle("Enable Remote Web / RPC Access", isOn: $draft.rpcEnabled)
                if draft.rpcEnabled {
                    HStack {
                        Text("Listening Port")
                        Spacer()
                        TextField("9091", value: $draft.rpcPort, format: .number.grouping(.never))
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 80)
                    }

                    Toggle("Require Authentication", isOn: $draft.rpcAuthEnabled)
                    if draft.rpcAuthEnabled {
                        TextField("Username", text: $draft.rpcUsername)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField("New Password (leave blank to keep)", text: $draft.rpcPassword)
                    }

                    Toggle("Only Allow Whitelisted IPs", isOn: $draft.rpcWhitelistEnabled)
                    if draft.rpcWhitelistEnabled {
                        TextField("127.0.0.1,192.168.*.*", text: $draft.rpcWhitelist)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }

                    if let ip = store.localLANAddress() {
                        let urlStr = "http://\(ip):\(draft.rpcPort)/transmission/web/"
                        HStack {
                            Text(urlStr)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button {
                                UIPasteboard.general.string = urlStr
                            } label: {
                                Image(systemName: "doc.on.doc")
                            }
                        }
                    }
                }
            } header: {
                Text("Remote Access")
            } footer: {
                Text("Allows controlling Transmission on this device from a web browser or Transmission Remote on your local network.")
            }

            Section("iOS Features & Appearance") {
                Toggle("Background Downloads", isOn: $store.backgroundDownloadsEnabled)
                Toggle("Live Activities (Dynamic Island & Lock Screen)", isOn: $store.liveActivitiesEnabled)
                Toggle("Download Complete Notifications", isOn: $store.completionNotificationsEnabled)
                Toggle("Badge App Icon with Active Downloads", isOn: $store.badgeIconWithActiveCount)
                Toggle("Keep Screen Awake While Active", isOn: $store.keepScreenAwakeWhileActive)

                Picker("Transfer Row Style", selection: $store.rowStyle) {
                    ForEach(TransferRowStyle.allCases) { style in
                        Text(style.rawValue).tag(style)
                    }
                }

                Toggle("Show Pieces Bar in Transfer List", isOn: $store.showPiecesBarInList)
            }

            Section("About Transmission") {
                LabeledContent("Version", value: store.transmissionVersion)
                LabeledContent("Engine", value: "libtransmission \(store.transmissionLongVersion)")
                LabeledContent("License", value: "GPLv2 / GPLv3 / MIT")
            }
        }
        .navigationTitle("Settings")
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

// MARK: - Alt-Speed Schedule Editor

private struct AltSpeedScheduleView: View {
    @Binding var draft: SessionSettingsModel

    private let days: [(String, Int)] = [
        ("Sunday", 1 << 0),
        ("Monday", 1 << 1),
        ("Tuesday", 1 << 2),
        ("Wednesday", 1 << 3),
        ("Thursday", 1 << 4),
        ("Friday", 1 << 5),
        ("Saturday", 1 << 6)
    ]

    var body: some View {
        Form {
            Section("Time Window") {
                DatePicker("From", selection: minutesBinding(for: \.altSpeedTimeBeginMinutes), displayedComponents: .hourAndMinute)
                DatePicker("To", selection: minutesBinding(for: \.altSpeedTimeEndMinutes), displayedComponents: .hourAndMinute)
            }

            Section("Active Days") {
                ForEach(days, id: \.1) { day in
                    let isOn = (draft.altSpeedTimeDayMask & day.1) != 0
                    Toggle(day.0, isOn: Binding(
                        get: { isOn },
                        set: { enabled in
                            if enabled {
                                draft.altSpeedTimeDayMask |= day.1
                            } else {
                                draft.altSpeedTimeDayMask &= ~day.1
                            }
                        }
                    ))
                }
            }
        }
        .navigationTitle("Turtle Schedule")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func minutesBinding(for keyPath: WritableKeyPath<SessionSettingsModel, Int>) -> Binding<Date> {
        Binding(
            get: {
                let mins = draft[keyPath: keyPath]
                var comps = DateComponents()
                comps.hour = mins / 60
                comps.minute = mins % 60
                return Calendar.current.date(from: comps) ?? Date()
            },
            set: { date in
                let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
                draft[keyPath: keyPath] = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
            }
        )
    }
}

// MARK: - Transfer Groups Manager (Mac GroupsPrefsController parity)

private struct TransferGroupsSettingsView: View {
    @Environment(TransmissionStore.self) private var store
    @State private var editingGroup: TransferGroup? = nil

    var body: some View {
        List {
            ForEach(store.groups) { group in
                Button {
                    editingGroup = group
                } label: {
                    HStack(spacing: 12) {
                        Circle()
                            .fill(group.colorPreset.color)
                            .frame(width: 14, height: 14)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(group.name)
                                .foregroundStyle(.primary)
                                .fontWeight(.medium)
                            let details = groupSubtitle(group)
                            if !details.isEmpty {
                                Text(details)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(.plain)
            }
            .onDelete { offsets in
                store.groups.remove(atOffsets: offsets)
            }
            .onMove { from, to in
                store.groups.move(fromOffsets: from, toOffset: to)
            }
        }
        .navigationTitle("Transfer Groups")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                EditButton()
                Button {
                    editingGroup = TransferGroup(name: "New Group", colorPreset: .blue)
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(item: $editingGroup) { group in
            GroupEditorSheet(group: group) { saved in
                if let idx = store.groups.firstIndex(where: { $0.id == saved.id }) {
                    store.groups[idx] = saved
                } else {
                    store.groups.append(saved)
                }
            }
        }
    }

    private func groupSubtitle(_ group: TransferGroup) -> String {
        var parts: [String] = []
        if group.usesCustomSubfolder, !group.customSubfolder.isEmpty {
            parts.append("Folder: \(group.customSubfolder)")
        }
        if group.usesAutoAssignRules, !group.rules.isEmpty {
            parts.append("\(group.rules.count) auto-assign \(group.rules.count == 1 ? "rule" : "rules")")
        }
        return parts.joined(separator: " • ")
    }
}

private struct GroupEditorSheet: View {
    @State var group: TransferGroup
    let onSave: (TransferGroup) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Group") {
                    TextField("Group Name", text: $group.name)
                    Picker("Color", selection: $group.colorPreset) {
                        ForEach(GroupColorPreset.allCases) { preset in
                            Label(preset.title, systemImage: "circle.fill")
                                .foregroundStyle(preset.color)
                                .tag(preset)
                        }
                    }
                }

                Section("Download Location") {
                    Toggle("Use Custom Subfolder", isOn: $group.usesCustomSubfolder)
                    if group.usesCustomSubfolder {
                        TextField("Subfolder name", text: $group.customSubfolder)
                            .autocorrectionDisabled()
                    }
                }

                Section {
                    Toggle("Auto-Assign Matching Transfers", isOn: $group.usesAutoAssignRules)
                    if group.usesAutoAssignRules {
                        Picker("Match", selection: $group.matchAllRules) {
                            Text("Any Rule").tag(false)
                            Text("All Rules").tag(true)
                        }

                        ForEach($group.rules) { $rule in
                            VStack(spacing: 8) {
                                HStack {
                                    Picker("Field", selection: $rule.field) {
                                        ForEach(GroupRuleField.allCases) { f in Text(f.rawValue).tag(f) }
                                    }
                                    .labelsHidden()
                                    Picker("Operator", selection: $rule.op) {
                                        ForEach(GroupRuleOperator.allCases) { o in Text(o.rawValue).tag(o) }
                                    }
                                    .labelsHidden()
                                }
                                TextField("Match text (e.g. ubuntu or .iso)", text: $rule.value)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                            }
                        }
                        .onDelete { offsets in
                            group.rules.remove(atOffsets: offsets)
                        }

                        Button {
                            group.rules.append(GroupAutoAssignRule())
                        } label: {
                            Label("Add Rule", systemImage: "plus.circle")
                        }
                    }
                } header: {
                    Text("Auto-Assign Rules")
                }
            }
            .navigationTitle("Edit Group")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(group)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(group.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
