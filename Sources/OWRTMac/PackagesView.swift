import SwiftUI

struct PackagesView: View {
    let client: RPCClient
    let token: String
    @State private var packages: [InstalledPackage] = []
    @State private var loading = false
    @State private var loaded = false
    @State private var error: String?
    @State private var query = ""

    private var filtered: [InstalledPackage] {
        let value = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return packages.filter { value.isEmpty || $0.name.localizedCaseInsensitiveContains(value) || $0.version.localizedCaseInsensitiveContains(value) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Software").font(.largeTitle.bold())
                    Text("Packages reported as installed by the router.").foregroundStyle(.secondary)
                }
                Spacer()
                if loading { ProgressView().controlSize(.small) }
                Button("Refresh") { Task { await load() } }.disabled(loading)
            }
            TextField("Search packages", text: $query).textFieldStyle(.roundedBorder)
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            if loaded {
                Text("\(filtered.count) of \(packages.count) packages").font(.caption).foregroundStyle(.secondary)
                if filtered.isEmpty {
                    Text(packages.isEmpty ? "No installed packages reported." : "No matching packages.")
                        .foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(24)
                }
            }
            LazyVStack(spacing: 0) {
                ForEach(filtered) { package in
                    HStack {
                        Text(package.name).textSelection(.enabled)
                        Spacer()
                        Text(package.version).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                    .padding(.vertical, 8)
                    Divider()
                }
            }
        }.task { await load() }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do { packages = try await client.installedPackages(token: token); loaded = true; error = nil }
        catch { self.error = error.localizedDescription }
    }
}
