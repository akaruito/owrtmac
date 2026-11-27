import SwiftUI

struct LogsView: View {
    let client: RPCClient
    let token: String

    @State private var kind: RPCClient.LogKind = .system
    @State private var log = ""
    @State private var query = ""
    @State private var loading = false
    @State private var loaded = false
    @State private var error: String?

    private var visibleLog: String {
        guard !query.isEmpty else { return log }
        return log.components(separatedBy: "\n")
            .filter { $0.localizedCaseInsensitiveContains(query) }
            .joined(separator: "\n")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Logs").font(.largeTitle.bold())
                Spacer()
                if loading { ProgressView().controlSize(.small) }
                Button("Refresh") { Task { await load() } }.disabled(loading)
            }
            Picker("Log", selection: $kind) {
                ForEach(RPCClient.LogKind.allCases, id: \.self) { value in
                    Text(value.rawValue).tag(value)
                }
            }.pickerStyle(.segmented).labelsHidden().disabled(loading)
            TextField("Filter log lines", text: $query).textFieldStyle(.roundedBorder)
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            if loaded {
                if visibleLog.isEmpty {
                    Text(log.isEmpty ? "The log is empty." : "No matching lines.")
                        .foregroundStyle(.secondary).padding(.vertical, 24)
                } else {
                    Text(visibleLog)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
                }
            }
        }
        .task(id: kind) { await load() }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            log = try await client.log(token: token, kind: kind)
            loaded = true
            error = nil
        } catch {
            log = ""
            loaded = false
            self.error = error.localizedDescription
        }
    }
}
