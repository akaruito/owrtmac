import Charts
import SwiftUI

private struct TrafficSample: Identifiable {
    let id = UUID()
    let date: Date
    let rate: TrafficRate
}

struct TrafficView: View {
    let client: RPCClient
    let token: String
    @AppStorage("trafficRefreshInterval") private var refreshInterval = 2

    @State private var counters: [DeviceCounters] = []
    @State private var selected = ""
    @State private var previous: DeviceCounters?
    @State private var previousTime: Date?
    @State private var samples: [TrafficSample] = []
    @State private var error: String?
    @State private var loaded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Live Traffic").font(.largeTitle.bold())
            Text("Current transfer rates from router device counters. History is kept only while this screen is open.")
                .foregroundStyle(.secondary)
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            if !counters.isEmpty {
                Picker("Device", selection: $selected) {
                    ForEach(counters) { Text($0.name).tag($0.name) }
                }.frame(maxWidth: 260)
                if let latest = samples.last {
                    HStack(spacing: 24) {
                        Label("Received: \(rateText(latest.rate.received))", systemImage: "arrow.down")
                        Label("Sent: \(rateText(latest.rate.transmitted))", systemImage: "arrow.up")
                    }.font(.headline)
                }
                if samples.count >= 2 {
                    Chart(samples) { sample in
                        LineMark(x: .value("Time", sample.date), y: .value("Bytes per second", sample.rate.received))
                            .foregroundStyle(by: .value("Direction", "Received"))
                        LineMark(x: .value("Time", sample.date), y: .value("Bytes per second", sample.rate.transmitted))
                            .foregroundStyle(by: .value("Direction", "Sent"))
                    }
                    .chartForegroundStyleScale(["Received": .blue, "Sent": .green])
                    .frame(height: 240)
                    .accessibilityLabel("Network transfer rate in bytes per second")
                } else {
                    Text("Waiting for samples…").foregroundStyle(.secondary).frame(height: 120)
                }
            } else if loaded {
                Text("No device counters are available.").foregroundStyle(.secondary)
            } else if error == nil {
                ProgressView()
            }
        }
        .task { await poll() }
        .onChange(of: selected) { _ in
            previous = nil
            previousTime = nil
            samples.removeAll()
        }
    }

    private func poll() async {
        while !Task.isCancelled {
            do {
                let latest = try await client.deviceCounters(token: token)
                guard !Task.isCancelled else { return }
                let now = Date()
                counters = latest
                loaded = true
                error = nil
                if !latest.contains(where: { $0.name == selected }) { selected = latest.first?.name ?? "" }
                if let current = latest.first(where: { $0.name == selected }) {
                    if let previous, let previousTime,
                       let rate = TrafficRate.between(previous, current, elapsed: now.timeIntervalSince(previousTime)) {
                        samples.append(TrafficSample(date: now, rate: rate))
                        if samples.count > 60 { samples.removeFirst(samples.count - 60) }
                    } else {
                        samples.removeAll()
                    }
                    previous = current
                    previousTime = now
                }
            } catch {
                guard !Task.isCancelled else { return }
                previous = nil
                previousTime = nil
                self.error = error.localizedDescription
            }
            let interval = [2, 5].contains(refreshInterval) ? refreshInterval : 2
            try? await Task.sleep(nanoseconds: UInt64(interval) * 1_000_000_000)
        }
    }

    private func rateText(_ rate: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: UInt64(max(0, min(rate, Double(Int64.max))))), countStyle: .file) + "/s"
    }
}
