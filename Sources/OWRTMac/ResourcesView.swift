import Charts
import SwiftUI

struct ResourcesView: View {
    let client: RPCClient
    let token: String
    @AppStorage("trafficRefreshInterval") private var refreshInterval = 2

    @State private var samples: [ResourceSnapshot] = []
    @State private var paused = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Live Resources").font(.largeTitle.bold())
                    Text("Live memory, CPU load, and connection tracking history while this screen is open.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(paused ? "Resume" : "Pause") { paused.toggle() }
            }

            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }

            if let latest = samples.last {
                GroupBox("Memory") {
                    VStack(alignment: .leading, spacing: 10) {
                        LabeledContent(
                            "Used",
                            value: "\(formatBytes(latest.memoryUsed)) / \(formatBytes(latest.memoryTotal)) (\(Int((latest.memoryUsageFraction * 100).rounded()))%)"
                        )
                        ProgressView(value: Double(latest.memoryUsed), total: Double(max(latest.memoryTotal, 1)))
                        if let available = latest.memoryAvailable {
                            LabeledContent("Available", value: formatBytes(available))
                        }
                        if samples.count >= 2 {
                            Chart(samples) { sample in
                                LineMark(
                                    x: .value("Time", sample.timestamp),
                                    y: .value("Memory %", sample.memoryUsageFraction * 100)
                                )
                                .foregroundStyle(.blue)
                            }
                            .chartYScale(domain: 0...100)
                            .frame(height: 140)
                        }
                    }.padding(4)
                }

                GroupBox("Load Average") {
                    VStack(alignment: .leading, spacing: 10) {
                        LabeledContent(
                            "1 / 5 / 15 minutes",
                            value: String(format: "%.2f / %.2f / %.2f", latest.load1, latest.load5, latest.load15)
                        )
                        if samples.count >= 2 {
                            Chart(samples) { sample in
                                LineMark(x: .value("Time", sample.timestamp), y: .value("Load value", sample.load1))
                                    .foregroundStyle(by: .value("Window", "1m"))
                                LineMark(x: .value("Time", sample.timestamp), y: .value("Load value", sample.load5))
                                    .foregroundStyle(by: .value("Window", "5m"))
                                LineMark(x: .value("Time", sample.timestamp), y: .value("Load value", sample.load15))
                                    .foregroundStyle(by: .value("Window", "15m"))
                            }
                            .frame(height: 160)
                        }
                    }.padding(4)
                }

                if latest.conntrackCount != nil || latest.temperatureCelsius != nil {
                    GroupBox("Kernel Counters") {
                        VStack(alignment: .leading, spacing: 8) {
                            if let count = latest.conntrackCount {
                                if let max = latest.conntrackMax, max > 0 {
                                    LabeledContent("Conntrack entries", value: "\(count) / \(max)")
                                    ProgressView(value: Double(count), total: Double(max))
                                } else {
                                    LabeledContent("Conntrack entries", value: "\(count)")
                                }
                            }
                            if let temp = latest.temperatureCelsius {
                                LabeledContent("Temperature", value: String(format: "%.1f °C", temp))
                            }
                        }.padding(4)
                    }
                }
            } else if error == nil {
                ProgressView()
            }
        }
        .task { await poll() }
    }

    private func poll() async {
        while !Task.isCancelled {
            if !paused {
                do {
                    let snapshot = try await client.resourceSnapshot(token: token)
                    guard !Task.isCancelled else { return }
                    samples.append(snapshot)
                    if samples.count > 60 { samples.removeFirst(samples.count - 60) }
                    error = nil
                } catch {
                    guard !Task.isCancelled else { return }
                    self.error = error.localizedDescription
                }
            }
            let interval = [2, 5].contains(refreshInterval) ? refreshInterval : 2
            try? await Task.sleep(nanoseconds: UInt64(interval) * 1_000_000_000)
        }
    }

    private func formatBytes(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .memory)
    }
}
