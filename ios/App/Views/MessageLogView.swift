import SwiftUI

struct MessageLogView: View {
    @Environment(TransmissionStore.self) private var store
    @State private var searchText = ""
    @State private var filterSeverity: LogSeverity? = nil

    private var visibleEntries: [LogEntryItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return store.logEntries.reversed().filter { entry in
            if let filterSeverity, entry.level.rawValue > filterSeverity.rawValue {
                return false
            }
            if !query.isEmpty {
                return entry.message.lowercased().contains(query) || entry.name.lowercased().contains(query)
            }
            return true
        }
    }

    var body: some View {
        @Bindable var store = store

        List {
            if visibleEntries.isEmpty {
                ContentUnavailableView(
                    "No Log Messages",
                    systemImage: "text.alignleft",
                    description: Text("libtransmission messages at or above \(store.logLevel.label) severity appear here.")
                )
            } else {
                ForEach(visibleEntries) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(entry.level.label.uppercased())
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(entry.level.color)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(entry.level.color.opacity(0.14), in: Capsule())

                            if !entry.name.isEmpty {
                                Text(entry.name)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                            }

                            Spacer()

                            Text(entry.timestamp.formatted(date: .omitted, time: .standard))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }

                        Text(entry.message)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .navigationTitle("Message Log")
        .searchable(text: $searchText, prompt: "Filter messages")
        .searchToolbarBehavior(.minimize)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Menu {
                    Section("Engine Log Level") {
                        ForEach(LogSeverity.allCases) { level in
                            Button {
                                store.logLevel = level
                            } label: {
                                HStack {
                                    Text(level.label)
                                    if store.logLevel == level { Image(systemName: "checkmark") }
                                }
                            }
                        }
                    }

                    Section("Filter Display") {
                        Button {
                            filterSeverity = nil
                        } label: {
                            HStack {
                                Text("All Captured")
                                if filterSeverity == nil { Image(systemName: "checkmark") }
                            }
                        }
                        ForEach(LogSeverity.allCases) { level in
                            Button {
                                filterSeverity = level
                            } label: {
                                HStack {
                                    Text("\(level.label) & Above")
                                    if filterSeverity == level { Image(systemName: "checkmark") }
                                }
                            }
                        }
                    }
                } label: {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                }

                ShareLink(item: exportedLogText) {
                    Image(systemName: "square.and.arrow.up")
                }
                .disabled(store.logEntries.isEmpty)

                Button(role: .destructive) {
                    store.clearLogs()
                } label: {
                    Image(systemName: "trash")
                }
                .disabled(store.logEntries.isEmpty)
            }
        }
    }

    private var exportedLogText: String {
        store.logEntries.map { entry in
            "[\(entry.timestamp.ISO8601Format())] [\(entry.level.label)] \(entry.name): \(entry.message)"
        }.joined(separator: "\n")
    }
}
