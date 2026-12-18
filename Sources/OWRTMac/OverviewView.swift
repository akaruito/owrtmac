import SwiftUI

struct OverviewView: View {
    let overview: RouterOverview
    let address: String
    let loading: Bool
    @Binding var section: RouterSection
    let onRefresh: () -> Void
    @Environment(\.locale) private var locale

    private var wanInterface: NetworkInterface? {
        overview.interfaces.first(where: { $0.name == "wan" })
            ?? overview.interfaces.first(where: { $0.name == "wan6" })
    }

    private var memoryRatio: Double {
        guard let memory = overview.memory, memory.total > 0 else { return 0 }
        return Double(memory.total - memory.free) / Double(memory.total)
    }

    private var memoryTint: Color {
        if memoryRatio > 0.90 { return .red }
        if memoryRatio > 0.70 { return .orange }
        return .green
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            heroHeader
            metricsGrid
            quickActionsSection
            detailsGrid
        }
    }

    private var heroHeader: some View {
        HStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color.accentColor.opacity(0.14))
                    .frame(width: 54, height: 54)
                Image(systemName: "wifi.router")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.tint)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(overview.hostname)
                        .font(.title.bold())
                        .textSelection(.enabled)
                    HStack(spacing: 5) {
                        Circle().fill(.green).frame(width: 7, height: 7)
                        Text("Connected").font(.caption.weight(.medium))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.green.opacity(0.14), in: Capsule())
                }
                Text("\(overview.model) · \(address)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .textSelection(.enabled)
                Text(overview.release)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.quaternary.opacity(0.8), in: RoundedRectangle(cornerRadius: 6))
                    .textSelection(.enabled)
            }

            Spacer()

            if loading { ProgressView().controlSize(.small) }
            Button {
                onRefresh()
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(loading)
        }
        .padding(18)
        .background(
            LinearGradient(
                colors: [Color.accentColor.opacity(0.08), Color.primary.opacity(0.03)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 14)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private var metricsGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 195), spacing: 14)], spacing: 14) {
            metricCard {
                HStack {
                    Label("WAN", systemImage: "globe").font(.subheadline.weight(.semibold))
                    Spacer()
                    if let wan = wanInterface {
                        statusBadge(up: wan.isUp)
                    }
                }
                if let wan = wanInterface {
                    Text(wan.addresses.first ?? (wan.isUp ? "Up" : "Down"))
                        .font(.title3.bold())
                        .lineLimit(1)
                        .textSelection(.enabled)
                    Text([wan.protocolName, wan.device].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("No WAN interface")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                    Text("Check Interfaces for details")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            metricCard {
                HStack {
                    Label("Memory", systemImage: "memorychip").font(.subheadline.weight(.semibold))
                    Spacer()
                    if overview.memory != nil {
                        Text("\(Int((memoryRatio * 100).rounded()))%")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(memoryTint)
                    }
                }
                if let memory = overview.memory, memory.total > 0 {
                    let used = memory.total - memory.free
                    ProgressView(value: Double(used), total: Double(memory.total))
                        .tint(memoryTint)
                    Text("\(formatMemory(used)) / \(formatMemory(memory.total))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let available = memory.available {
                        Text("Available: \(formatMemory(available))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("Memory data unavailable")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            metricCard {
                Label("Load average", systemImage: "cpu").font(.subheadline.weight(.semibold))
                if let first = overview.loadAverage.first {
                    Text(String(format: "%.2f", first))
                        .font(.title2.bold())
                    Text(overview.loadAverage.map { String(format: "%.2f", $0) }.joined(separator: " / "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("1 / 5 / 15 minutes")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Load data unavailable")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            metricCard {
                Label("Uptime", systemImage: "clock").font(.subheadline.weight(.semibold))
                Text(formattedUptime(overview.uptime))
                    .font(.title3.bold())
                if let kernel = overview.kernel {
                    Text("Kernel \(kernel)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let arch = overview.architecture {
                    Text(arch)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }

    private var quickActionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Quick Actions").font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 145), spacing: 10)], spacing: 10) {
                quickActionButton(.terminal, tint: .primary)
                quickActionButton(.wireless, tint: .blue)
                quickActionButton(.leases, tint: .indigo)
                quickActionButton(.traffic, tint: .green)
                quickActionButton(.firewall, tint: .orange)
                quickActionButton(.backup, tint: .teal)
            }
        }
    }

    private var detailsGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), alignment: .top)], spacing: 14) {
            detailCard {
                Text("System").font(.headline)
                VStack(spacing: 0) {
                    infoRow("Hostname", value: overview.hostname)
                    Divider()
                    infoRow("Model", value: overview.model)
                    Divider()
                    infoRow("Version", value: overview.release)
                    if let architecture = overview.architecture {
                        Divider()
                        infoRow("Architecture", value: architecture)
                    }
                    if let kernel = overview.kernel {
                        Divider()
                        infoRow("Kernel", value: kernel)
                    }
                    Divider()
                    infoRow("Uptime", value: formattedUptime(overview.uptime))
                }
            }

            detailCard {
                HStack {
                    Text("Interfaces").font(.headline)
                    Spacer()
                    Button("Manage…") { section = .interfaces }
                        .buttonStyle(.link)
                }
                if overview.interfaces.isEmpty {
                    Text("No interfaces found").foregroundStyle(.secondary)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(overview.interfaces.enumerated()), id: \.element.id) { index, interface in
                            if index > 0 { Divider() }
                            HStack(spacing: 8) {
                                Image(systemName: "circle.fill")
                                    .font(.system(size: 7))
                                    .foregroundStyle(interface.isUp ? .green : .secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(interface.name).font(.subheadline.weight(.medium))
                                    if let proto = interface.protocolName {
                                        Text(proto).font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Text(interface.addresses.first ?? (interface.isUp ? "Up" : "Down"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .textSelection(.enabled)
                            }
                            .padding(.vertical, 6)
                        }
                    }
                }
            }
        }
    }

    private func detailCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }

    private func infoRow(_ label: LocalizedStringKey, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
                .textSelection(.enabled)
        }
        .font(.subheadline)
        .padding(.vertical, 6)
    }

    private func metricCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            content()
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 110, alignment: .topLeading)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }

    private func quickActionButton(_ target: RouterSection, tint: Color) -> some View {
        Button {
            section = target
        } label: {
            HStack(spacing: 8) {
                Image(systemName: target.symbol)
                    .foregroundStyle(tint)
                Text(LocalizedStringKey(target.rawValue))
                    .lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }

    private func statusBadge(up: Bool) -> some View {
        Text(up ? "Up" : "Down")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(up ? .green : .orange)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background((up ? Color.green : Color.orange).opacity(0.14), in: Capsule())
    }

    private func formatMemory(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .memory)
    }

    private func formattedUptime(_ seconds: TimeInterval) -> String {
        Duration.seconds(Int(max(0, seconds)))
            .formatted(.units(allowed: [.days, .hours, .minutes], width: .abbreviated).locale(locale))
    }
}
