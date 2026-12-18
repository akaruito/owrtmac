import SwiftUI

struct ProcessesView: View {
    let client: RPCClient
    let token: String
    @State private var processes: [RouterProcess] = []
    @State private var loading = false
    @State private var loaded = false
    @State private var error: String?
    @State private var query = ""
    @State private var pending: PendingSignal?

    private struct PendingSignal: Identifiable {
        let process: RouterProcess
        let signal: ProcessSignal
        var id: Int { process.pid }
    }

    private var filtered: [RouterProcess] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return processes.filter { query.isEmpty || $0.command.localizedCaseInsensitiveContains(query) ||
            $0.user.localizedCaseInsensitiveContains(query) || String($0.pid).contains(query) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Processes").font(.largeTitle.bold())
                    Text("Running processes on the router.").foregroundStyle(.secondary)
                }
                Spacer()
                if loading { ProgressView().controlSize(.small) }
                Button("Refresh") { Task { await load() } }.disabled(loading)
            }
            TextField("Search by command, user or PID", text: $query).textFieldStyle(.roundedBorder)
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            if loaded && filtered.isEmpty {
                Text(processes.isEmpty ? "No processes found." : "No matching processes.").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).padding(24)
            }
            LazyVStack(spacing: 8) {
                ForEach(filtered) { process in
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(process.command).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                            Text("PID \(process.pid) · \(process.user) · CPU \(process.cpu)% · Memory \(process.memory)%")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Menu("Actions") {
                            ForEach(ProcessSignal.allCases, id: \.self) { signal in
                                Button(LocalizedStringKey(signal.title)) { pending = PendingSignal(process: process, signal: signal) }
                            }
                        }.disabled(loading || process.pid <= 1)
                    }.padding(12).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
        .task { await load() }
        .alert(item: $pending) { item in
            Alert(title: Text("\(item.signal.title) process \(item.process.pid)?"),
                  message: Text("Signalling a process may interrupt services or disconnect the router. Process IDs can be reused."),
                  primaryButton: .destructive(Text(item.signal.title)) { Task { await send(item) } },
                  secondaryButton: .cancel())
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do { processes = try await client.processes(token: token); loaded = true; error = nil }
        catch { self.error = error.localizedDescription }
    }

    private func send(_ item: PendingSignal) async {
        loading = true
        defer { loading = false }
        do {
            try await client.signalProcess(token: token, process: item.process, signal: item.signal)
            processes = try await client.processes(token: token)
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}
