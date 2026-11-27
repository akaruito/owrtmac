import SwiftUI

struct SQMView: View {
    let client: RPCClient
    let token: String
    let readOnly: Bool
    @Binding var deadline: Date?
    @Environment(\.dismiss) private var dismiss
    @State private var queues: [SQMQueue] = []
    @State private var editing: SQMQueue?
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Smart Queue Management").font(.title2.bold())
                Spacer()
                if loading { ProgressView().controlSize(.small) }
                Button("Refresh") { Task { await load() } }.disabled(loading)
            }
            Text("Configured queues and bandwidth limits. Enabling a queue also requires the SQM startup service to be enabled.")
                .font(.callout).foregroundStyle(.secondary)
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            if queues.isEmpty && !loading { Text("No queues found.").foregroundStyle(.secondary) }
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(queues) { queue in
                        GroupBox {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(queue.interface.isEmpty ? queue.id : queue.interface).font(.headline)
                                    Spacer()
                                    Text(queue.enabled ? "Enabled" : "Disabled").foregroundStyle(.secondary)
                                    Button("Edit…") { editing = queue }.disabled(readOnly || loading || deadline != nil)
                                }
                                LabeledContent("Download", value: "\(queue.download) kbit/s")
                                LabeledContent("Upload", value: "\(queue.upload) kbit/s")
                            }.padding(4)
                        }
                    }
                }
            }
            HStack { Spacer(); Button("Close") { dismiss() } }
        }.padding(24).frame(minWidth: 500, minHeight: 350)
            .task { await load() }
            .sheet(item: $editing) { queue in
                SQMEditView(client: client, token: token, queue: queue, deadline: $deadline, onApplied: { dismiss() })
            }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do { queues = try await client.sqmQueues(token: token); error = nil }
        catch { self.error = error.localizedDescription }
    }
}

private struct SQMEditView: View {
    let client: RPCClient
    let token: String
    let queue: SQMQueue
    @Binding var deadline: Date?
    let onApplied: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var enabled = false
    @State private var download = ""
    @State private var upload = ""
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Edit SQM Queue").font(.title2.bold())
            Toggle("Enable queue", isOn: $enabled)
            TextField("Download (kbit/s)", text: $download)
            TextField("Upload (kbit/s)", text: $upload)
            Text("Use 0 to disable shaping in a direction. Confirm the change within 90 seconds or the router will roll it back. Enabling the queue does not change the startup service.")
                .font(.callout).foregroundStyle(.secondary)
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            HStack {
                if loading { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }.disabled(loading)
                Button("Apply") { Task { await apply() } }.keyboardShortcut(.defaultAction).disabled(loading || deadline != nil)
            }
        }.padding(24).frame(width: 460)
            .onAppear { enabled = queue.enabled; download = queue.download; upload = queue.upload }
    }

    private func apply() async {
        guard enabled != queue.enabled || download != queue.download || upload != queue.upload else { dismiss(); return }
        loading = true
        defer { loading = false }
        do {
            try await client.stageSQMQueue(token: token, original: queue, enabled: enabled, download: download, upload: upload)
            let limit = Date().addingTimeInterval(90)
            do {
                try await client.applyWithRollback(token: token, timeout: 90)
                deadline = limit
                dismiss()
                onApplied()
            } catch {
                self.error = "Could not verify whether the change was applied: \(error.localizedDescription). It may be staged or pending rollback. Check the router before trying again."
            }
        } catch { self.error = error.localizedDescription }
    }
}
