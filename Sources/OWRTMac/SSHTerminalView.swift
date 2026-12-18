import AppKit
import SwiftUI
@preconcurrency import SwiftTerm

@MainActor
final class SSHSession: NSObject, ObservableObject, @preconcurrency LocalProcessTerminalViewDelegate {
    @Published private(set) var terminal: LocalProcessTerminalView?
    @Published private(set) var active = false
    @Published private(set) var status = "Disconnected"
    @Published var host = ""
    @Published var username = ""
    @Published var port = "22"

    func configure(routerAddress: String, defaultUsername: String, defaultPort: String = "22") {
        guard host.isEmpty else { return }
        host = URLComponents(string: routerAddress)?.host?.trimmingCharacters(in: CharacterSet(charactersIn: "[]")) ?? ""
        username = defaultUsername
        port = defaultPort.isEmpty ? "22" : defaultPort
    }

    func connect(host: String, username: String, port: String) throws {
        let hostCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.:-_%")
        let userCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        guard !host.isEmpty, !host.hasPrefix("-"), host.unicodeScalars.allSatisfy({ hostCharacters.contains($0) }),
              !username.isEmpty, !username.hasPrefix("-"), username.unicodeScalars.allSatisfy({ userCharacters.contains($0) }),
              let number = UInt16(port), number > 0 else {
            throw RPCError.server("Enter a valid SSH host, username, and port.")
        }
        guard !active else { return }
        let view = LocalProcessTerminalView(frame: .zero)
        view.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        view.processDelegate = self
        terminal = view
        status = "SSH session: \(host)"
        active = true
        let inherited = ProcessInfo.processInfo.environment
        var environment = ["TERM=xterm-256color", "LANG=en_US.UTF-8"]
        for key in ["HOME", "USER", "LOGNAME", "PATH", "SSH_AUTH_SOCK"] {
            if let value = inherited[key] { environment.append("\(key)=\(value)") }
        }
        view.startProcess(executable: "/usr/bin/ssh", args: ["-tt", "-l", username, "-p", String(number), host], environment: environment)
        if !view.process.running {
            active = false
            status = "Could not start SSH"
        }
    }

    func disconnect() {
        guard active else { return }
        terminal?.processDelegate = nil
        terminal?.terminate()
        active = false
        status = "Disconnected"
    }

    func reset() {
        disconnect()
        terminal = nil
        host = ""
        username = ""
        port = "22"
        status = "Disconnected"
    }

    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) { }
    func setTerminalTitle(source: LocalProcessTerminalView, title: String) { }
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) { }
    func processTerminated(source: TerminalView, exitCode: Int32?) {
        guard source === terminal else { return }
        active = false
        status = "Connection closed"
    }
}

struct SSHTerminalView: View {
    @ObservedObject var session: SSHSession
    let routerAddress: String
    let defaultUsername: String
    var defaultPort: String = "22"
    var onSaveSettings: ((String, String) -> Void)? = nil
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("SSH Terminal").font(.largeTitle.bold())
                    Text(session.status).foregroundStyle(.secondary)
                }
                Spacer()
                if session.active {
                    Button("Disconnect") { session.disconnect() }
                } else {
                    Button("Connect") { connect() }.keyboardShortcut(.defaultAction)
                }
            }
            HStack {
                TextField("Host", text: $session.host).frame(minWidth: 120)
                TextField("Username", text: $session.username).frame(width: 120)
                TextField("Port", text: $session.port).frame(width: 70)
            }.textFieldStyle(.roundedBorder).disabled(session.active)
            Text("SSH uses your Mac's keys and agent. Enter the SSH password and verify the host key in the terminal when prompted.")
                .font(.callout).foregroundStyle(.secondary)
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            if let terminal = session.terminal {
                TerminalContainer(terminal: terminal).frame(minHeight: 300)
            } else {
                ContentUnavailableViewFallback()
            }
        }
        .onAppear {
            session.configure(routerAddress: routerAddress, defaultUsername: defaultUsername, defaultPort: defaultPort)
        }
    }

    private func connect() {
        let user = session.username.trimmingCharacters(in: .whitespacesAndNewlines)
        let port = session.port.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try session.connect(host: session.host.trimmingCharacters(in: .whitespacesAndNewlines),
                                username: user, port: port)
            onSaveSettings?(user, port)
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}

private struct TerminalContainer: NSViewRepresentable {
    let terminal: LocalProcessTerminalView
    func makeNSView(context: Context) -> LocalProcessTerminalView { terminal }
    func updateNSView(_ view: LocalProcessTerminalView, context: Context) { }
}

private struct ContentUnavailableViewFallback: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "terminal").font(.largeTitle).foregroundStyle(.secondary)
            Text("Connect to open an SSH session.").foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, maxHeight: .infinity).frame(minHeight: 300)
    }
}
