import SwiftUI

struct AppSettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsView()
                .tabItem { Label("General", systemImage: "gearshape") }
            CertificateSettingsView()
                .tabItem { Label("Security", systemImage: "lock.shield") }
            AboutSettingsView()
                .tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: 520, height: 340)
    }
}

private struct GeneralSettingsView: View {
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage("trafficRefreshInterval") private var refreshInterval = 2
    @AppStorage("appLanguage") private var language = "en"
    @AppStorage("notifyOnWANDown") private var notifyOnWANDown = false
    @AppStorage("notifyOnHighMemory") private var notifyOnHighMemory = false
    @AppStorage("notifyOnNewDevice") private var notifyOnNewDevice = false

    var body: some View {
        Form {
            Picker("Language", selection: $language) {
                Text("English").tag("en")
                Text("Russian").tag("ru")
            }
            Picker("Appearance", selection: $appearance) {
                Text("System").tag("system")
                Text("Light").tag("light")
                Text("Dark").tag("dark")
            }
            Picker("Live traffic refresh", selection: $refreshInterval) {
                Text("Every 2 seconds").tag(2)
                Text("Every 5 seconds").tag(5)
            }
            Section("Notifications") {
                Toggle("Notify if WAN goes down", isOn: $notifyOnWANDown)
                Toggle("Notify on high memory usage (> 90%)", isOn: $notifyOnHighMemory)
                Toggle("Notify on new DHCP device", isOn: $notifyOnNewDevice)
            }
        }.formStyle(.grouped)
        .onChange(of: notifyOnWANDown) { enabled in if enabled { NotificationManager.requestAuthorizationIfNeeded() } }
        .onChange(of: notifyOnHighMemory) { enabled in if enabled { NotificationManager.requestAuthorizationIfNeeded() } }
        .onChange(of: notifyOnNewDevice) { enabled in if enabled { NotificationManager.requestAuthorizationIfNeeded() } }
    }
}

private struct CertificateSettingsView: View {
    @AppStorage("blockHTTPConnections") private var blockHTTPConnections = false
    @State private var certificates: [String: String] = [:]
    @State private var removing: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Block HTTP connections", isOn: $blockHTTPConnections)
            Text("Applies to new connections. Existing connections remain open until disconnected.")
                .font(.caption).foregroundStyle(.secondary)
            Divider()
            Text("Trusted Router Certificates").font(.headline)
            Text("Certificates trusted permanently for a specific host and port.")
                .font(.callout).foregroundStyle(.secondary)
            if certificates.isEmpty {
                Text("No saved certificate decisions.").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(certificates.keys.sorted(), id: \.self) { host in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(host).font(.headline).textSelection(.enabled)
                            Text(certificates[host] ?? "").font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary).textSelection(.enabled)
                        }
                        Spacer()
                        Button("Remove…") { removing = host }
                    }.padding(.vertical, 4)
                }
            }
            Text("Removing trust affects future connections. Disconnect and reconnect to review the certificate again.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(20)
        .onAppear { reload() }
        .alert("Remove certificate trust?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            Button("Cancel", role: .cancel) { removing = nil }
            Button("Remove", role: .destructive) {
                if let host = removing {
                    var saved = UserDefaults.standard.dictionary(forKey: "trustedRouterCertificates") as? [String: String] ?? [:]
                    saved.removeValue(forKey: host)
                    UserDefaults.standard.set(saved, forKey: "trustedRouterCertificates")
                    reload()
                }
                removing = nil
            }
        } message: { Text("Remove the saved certificate for \(removing ?? "")?") }
    }

    private func reload() {
        certificates = UserDefaults.standard.dictionary(forKey: "trustedRouterCertificates") as? [String: String] ?? [:]
    }
}

private struct AboutSettingsView: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable().interpolation(.high).frame(width: 80, height: 80)
            Text("OWRTMac").font(.title.bold())
            if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
               let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String {
                Text("Version \(version) (Build \(build))").foregroundStyle(.secondary)
            } else {
                Text("Development build").foregroundStyle(.secondary)
            }
            Text("A native OpenWrt client for macOS.").foregroundStyle(.secondary)
            Link("View on GitHub", destination: URL(string: "https://github.com/akaruito/owrtmac")!)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
