import SwiftUI

struct DiagnosticsView: View {
    let client: RPCClient
    let token: String

    @State private var host = "openwrt.org"
    @State private var tool: DiagnosticTool = .ping
    @State private var running = false
    @State private var result: DiagnosticResult?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Diagnostics").font(.largeTitle.bold())
                Text("Test connectivity and DNS from the router.").foregroundStyle(.secondary)
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    TextField("Hostname or IP address", text: $host)
                        .textFieldStyle(.roundedBorder)
                        .disabled(running)
                    HStack {
                        Picker("Tool", selection: $tool) {
                            ForEach(DiagnosticTool.allCases) { item in Text(LocalizedStringKey(item.rawValue)).tag(item) }
                        }.frame(maxWidth: 240).disabled(running)
                        Spacer()
                        if running { ProgressView().controlSize(.small) }
                        Button("Run") { Task { await run() } }
                            .keyboardShortcut(.defaultAction)
                            .disabled(running || host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    Text("IPv6 tools require ping6 or traceroute6 on the router.")
                        .font(.caption).foregroundStyle(.secondary)
                }.padding(4)
            }

            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            if let result {
                GroupBox("Result") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(result.exitCode == 0 ? "Completed" : "Exited with code \(result.exitCode)")
                            .font(.caption).foregroundStyle(.secondary)
                        Text(result.output.isEmpty ? "No output." : result.output)
                            .font(.system(.body, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }.padding(4)
                }
            }
        }
    }

    private func run() async {
        running = true
        result = nil
        error = nil
        defer { running = false }
        do {
            result = try await client.runDiagnostic(token: token, tool: tool, host: host.trimmingCharacters(in: .whitespacesAndNewlines))
        } catch {
            self.error = error.localizedDescription
        }
    }
}
