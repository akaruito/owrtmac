import AppKit
import SwiftUI

struct BackupAndSnapshotsView: View {
    let client: RPCClient
    let token: String
    let deviceID: UUID?
    let deviceName: String
    let hostname: String

    private let snapshotStore = UCISnapshotStore()

    @State private var volumes: [StorageVolume] = []
    @State private var snapshots: [UCISnapshot] = []
    @State private var snapshotLabel = ""
    @State private var diffResult: DiffPresentation?
    @State private var loading = false
    @State private var error: String?
    @State private var notice: String?

    private struct DiffPresentation: Identifiable {
        let id = UUID()
        let title: String
        let lines: [SnapshotDiffLine]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Backup & Snapshots").font(.largeTitle.bold())
                    Text("Download router configuration archives, inspect storage, and compare UCI snapshots.").foregroundStyle(.secondary)
                }
                Spacer()
                if loading { ProgressView().controlSize(.small) }
                Button("Refresh") { Task { await loadStorage() } }.disabled(loading)
            }

            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            if let notice { Text(notice).foregroundStyle(.secondary) }

            GroupBox("Router Backup Archive") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Download a standard sysupgrade-compatible .tar.gz archive from the router.")
                        .font(.callout).foregroundStyle(.secondary)
                    Button("Download Backup (.tar.gz)…") { Task { await downloadBackup() } }
                        .disabled(loading)
                }.padding(4)
            }

            GroupBox("Storage Usage") {
                if volumes.isEmpty {
                    Text("Storage information unavailable.").foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(volumes) { volume in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(volume.mountPoint).font(.headline)
                                    Text(volume.filesystem).font(.caption).foregroundStyle(.secondary)
                                    Spacer()
                                    Text("\(formatBytes(volume.usedBytes)) / \(formatBytes(volume.totalBytes))")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                ProgressView(value: Double(volume.usedBytes), total: Double(max(volume.totalBytes, 1)))
                            }
                        }
                    }.padding(4)
                }
            }

            GroupBox("Local UCI Snapshots & Diff") {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        TextField("Snapshot label (optional)", text: $snapshotLabel).textFieldStyle(.roundedBorder)
                        Button("Capture Snapshot") { Task { await captureSnapshot() } }.disabled(loading)
                    }
                    if snapshots.isEmpty {
                        Text("No local UCI snapshots saved yet.").foregroundStyle(.secondary)
                    } else {
                        ForEach(snapshots) { snapshot in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(snapshot.label).font(.headline)
                                    Text("\(snapshot.deviceName) · \(snapshot.createdAt.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Compare with Live") { Task { await compareWithLive(snapshot) } }
                                    .disabled(loading)
                                Button("Export…") { exportSnapshot(snapshot) }
                                Button("Delete", role: .destructive) { deleteSnapshot(snapshot) }
                            }.padding(.vertical, 3)
                            Divider()
                        }
                    }
                }.padding(4)
            }
        }
        .task {
            snapshots = snapshotStore.load()
            await loadStorage()
        }
        .sheet(item: $diffResult) { diff in
            VStack(alignment: .leading, spacing: 14) {
                Text(diff.title).font(.title2.bold())
                let changed = diff.lines.filter { $0.kind != .context }
                if changed.isEmpty {
                    Text("No differences found between the snapshot and the live router configuration.")
                        .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(diff.lines) { line in
                                Text(line.text)
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(line.kind == .added ? Color.green : line.kind == .removed ? Color.red : Color.secondary)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .padding(10)
                    .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
                }
                HStack { Spacer(); Button("Close") { diffResult = nil } }
            }.padding(24).frame(minWidth: 640, minHeight: 460)
        }
    }

    private func loadStorage() async {
        loading = true
        defer { loading = false }
        do {
            volumes = try await client.storageVolumes(token: token)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func downloadBackup() async {
        loading = true
        defer { loading = false }
        error = nil
        notice = nil
        do {
            let data = try await client.downloadBackupArchive(token: token)
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd"
            let panel = NSSavePanel()
            panel.nameFieldStringValue = "backup-\(hostname)-\(formatter.string(from: Date())).tar.gz"
            if panel.runModal() == .OK, let url = panel.url {
                try data.write(to: url)
                notice = "Backup saved to \(url.lastPathComponent)."
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func captureSnapshot() async {
        loading = true
        defer { loading = false }
        error = nil
        notice = nil
        do {
            let text = try await client.exportUCIConfigurationText(token: token)
            let label = snapshotLabel.trimmingCharacters(in: .whitespacesAndNewlines)
            let entry = UCISnapshot(
                id: UUID(),
                deviceID: deviceID,
                deviceName: deviceName.isEmpty ? hostname : deviceName,
                label: label.isEmpty ? "Snapshot \(Date().formatted(date: .omitted, time: .shortened))" : label,
                createdAt: Date(),
                content: text
            )
            var updated = snapshotStore.load()
            updated.insert(entry, at: 0)
            try snapshotStore.save(updated)
            snapshots = updated
            snapshotLabel = ""
            notice = "Captured local UCI snapshot."
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func compareWithLive(_ snapshot: UCISnapshot) async {
        loading = true
        defer { loading = false }
        error = nil
        do {
            let live = try await client.exportUCIConfigurationText(token: token)
            let lines = UCISnapshotStore.diff(old: snapshot.content, new: live)
            diffResult = DiffPresentation(title: "Diff: \(snapshot.label) vs Live", lines: lines)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func exportSnapshot(_ snapshot: UCISnapshot) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(snapshot.deviceName)-uci.txt"
        if panel.runModal() == .OK, let url = panel.url {
            try? snapshot.content.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    private func deleteSnapshot(_ snapshot: UCISnapshot) {
        let updated = snapshots.filter { $0.id != snapshot.id }
        try? snapshotStore.save(updated)
        snapshots = updated
    }

    private func formatBytes(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .file)
    }
}
