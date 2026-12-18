import AppKit
import SwiftUI

struct LogsView: View {
    let client: RPCClient
    let token: String

    private enum LevelFilter: String, CaseIterable {
        case all = "All"
        case errors = "Errors"
        case warnings = "Warnings"
    }

    @State private var kind: RPCClient.LogKind = .system
    @State private var levelFilter: LevelFilter = .all
    @State private var log = ""
    @State private var query = ""
    @State private var liveTail = false
    @State private var loading = false
    @State private var loaded = false
    @State private var error: String?

    private var visibleLog: String {
        let lines = log.components(separatedBy: "\n")
        return lines.filter { line in
            let matchesLevel: Bool
            switch levelFilter {
            case .all: matchesLevel = true
            case .errors:
                matchesLevel = line.localizedCaseInsensitiveContains("err") ||
                    line.localizedCaseInsensitiveContains("crit") ||
                    line.localizedCaseInsensitiveContains("fail")
            case .warnings:
                matchesLevel = line.localizedCaseInsensitiveContains("warn") ||
                    line.localizedCaseInsensitiveContains("err") ||
                    line.localizedCaseInsensitiveContains("crit")
            }
            let matchesQuery = query.isEmpty || line.localizedCaseInsensitiveContains(query)
            return matchesLevel && matchesQuery
        }.joined(separator: "\n")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Logs").font(.largeTitle.bold())
                Spacer()
                if loading { ProgressView().controlSize(.small) }
                Toggle("Live", isOn: $liveTail).toggleStyle(.switch)
                Button("Export…") { exportLog() }.disabled(visibleLog.isEmpty)
                Button("Refresh") { Task { await load() } }.disabled(loading)
            }
            HStack {
                Picker("Log", selection: $kind) {
                    ForEach(RPCClient.LogKind.allCases, id: \.self) { value in
                        Text(LocalizedStringKey(value.rawValue)).tag(value)
                    }
                }.pickerStyle(.segmented).labelsHidden().disabled(loading)
                Picker("Level", selection: $levelFilter) {
                    ForEach(LevelFilter.allCases, id: \.self) { value in
                        Text(LocalizedStringKey(value.rawValue)).tag(value)
                    }
                }.frame(width: 130)
            }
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
        .task(id: liveTail) {
            while liveTail && !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                if !Task.isCancelled && liveTail { await load() }
            }
        }
    }

    private func exportLog() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(kind == .system ? "system" : "kernel")-log.txt"
        if panel.runModal() == .OK, let url = panel.url {
            try? visibleLog.write(to: url, atomically: true, encoding: .utf8)
        }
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
