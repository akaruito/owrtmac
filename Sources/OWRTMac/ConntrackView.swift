import SwiftUI

struct ConntrackView: View {
    let client: RPCClient
    let token: String

    @State private var entries: [ConntrackEntry] = []
    @State private var query = ""
    @State private var protocolFilter = "all"
    @State private var live = false
    @State private var loading = false
    @State private var error: String?

    private var filtered: [ConntrackEntry] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return entries.filter { entry in
            let matchesProto = protocolFilter == "all" || entry.proto.caseInsensitiveCompare(protocolFilter) == .orderedSame
            let matchesSearch = search.isEmpty ||
                entry.src.localizedCaseInsensitiveContains(search) ||
                entry.dst.localizedCaseInsensitiveContains(search) ||
                (entry.sport?.contains(search) ?? false) ||
                (entry.dport?.contains(search) ?? false) ||
                (entry.state?.localizedCaseInsensitiveContains(search) ?? false)
            return matchesProto && matchesSearch
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Active Connections").font(.largeTitle.bold())
                    Text("Active tracked flows from /proc/net/nf_conntrack.").foregroundStyle(.secondary)
                }
                Spacer()
                if loading { ProgressView().controlSize(.small) }
                Toggle("Live", isOn: $live).toggleStyle(.switch)
                Button("Refresh") { Task { await load() } }.disabled(loading)
            }
            HStack {
                TextField("Filter by IP, port, or state", text: $query).textFieldStyle(.roundedBorder)
                Picker("Protocol", selection: $protocolFilter) {
                    Text("All").tag("all")
                    Text("TCP").tag("tcp")
                    Text("UDP").tag("udp")
                    Text("ICMP").tag("icmp")
                }.frame(width: 120)
            }
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            Text("\(filtered.count) of \(entries.count) connections")
                .font(.caption).foregroundStyle(.secondary)
            if filtered.isEmpty && !loading {
                Text("No matching connections.").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(24)
            } else {
                LazyVStack(spacing: 6) {
                    ForEach(filtered) { entry in
                        HStack {
                            Text(entry.proto.uppercased())
                                .font(.caption.bold())
                                .frame(width: 48, alignment: .leading)
                            Text("\(entry.src)\(entry.sport.map { ":\($0)" } ?? "") → \(entry.dst)\(entry.dport.map { ":\($0)" } ?? "")")
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                            Spacer()
                            if let state = entry.state {
                                Text(state).font(.caption).foregroundStyle(.secondary)
                            }
                            if let bytes = entry.bytes {
                                Text(ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .file))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                        Divider()
                    }
                }
            }
        }
        .task { await load() }
        .task(id: live) {
            while live && !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                if !Task.isCancelled && live { await load() }
            }
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            entries = try await client.conntrackEntries(token: token)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}
