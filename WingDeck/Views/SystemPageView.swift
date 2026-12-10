//
//  SystemPageView.swift
//  WingDeck
//

import SwiftUI

/// System-Seite: Kennzahl-Kacheln, Volumes und Top-Prozesse. Passt Spalten an Hoch-/Querformat an.
struct SystemPageView: View {
    @Environment(SystemStatsProvider.self) private var stats
    let orientation: Orientation

    var body: some View {
        if let snapshot = stats.snapshot {
            content(snapshot)
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func content(_ snapshot: SystemSnapshot) -> some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: 16),
            count: orientation == .portrait ? 2 : 5
        )

        VStack(spacing: 16) {
            LazyVGrid(columns: columns, spacing: 16) {
                StatTile(
                    title: "CPU", systemImage: "cpu",
                    value: snapshot.cpuUsage.map { Self.percent($0) } ?? "–",
                    detail: nil,
                    fraction: snapshot.cpuUsage
                )
                StatTile(
                    title: "Memory", systemImage: "memorychip",
                    value: ByteFormat.memory(snapshot.memoryUsedBytes),
                    detail: "of \(ByteFormat.memory(snapshot.memoryTotalBytes))",
                    fraction: snapshot.memoryTotalBytes > 0
                        ? Double(snapshot.memoryUsedBytes) / Double(snapshot.memoryTotalBytes) : nil
                )
                if let battery = snapshot.battery {
                    StatTile(
                        title: "Battery",
                        systemImage: battery.isCharging ? "battery.100percent.bolt" : "battery.75percent",
                        value: Self.percent(battery.level),
                        detail: battery.isCharging ? "charging" : (battery.isOnPowerAdapter ? "on power" : "on battery"),
                        fraction: battery.level
                    )
                }
                StatTile(
                    title: "Network", systemImage: "arrow.up.arrow.down",
                    value: "↓ " + (snapshot.networkDown.map { ByteFormat.rate($0) } ?? "–"),
                    detail: "↑ " + (snapshot.networkUp.map { ByteFormat.rate($0) } ?? "–"),
                    fraction: nil
                )
                StatTile(
                    title: "Uptime", systemImage: "clock",
                    value: UptimeFormat.string(seconds: snapshot.uptime),
                    detail: nil,
                    fraction: nil
                )
            }

            if orientation == .portrait {
                VolumesCard(volumes: snapshot.volumes)
                ProcessesCard(processes: snapshot.topProcesses)
            } else {
                HStack(alignment: .top, spacing: 16) {
                    VolumesCard(volumes: snapshot.volumes)
                    ProcessesCard(processes: snapshot.topProcesses)
                }
            }
        }
    }

    private static func percent(_ value: Double) -> String {
        "\(Int((value * 100).rounded())) %"
    }
}

// MARK: - Bausteine

private struct Card<Content: View>: View {
    let title: String
    let systemImage: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
    }
}

private struct StatTile: View {
    let title: String
    let systemImage: String
    let value: String
    let detail: String?
    let fraction: Double?

    var body: some View {
        Card(title: title, systemImage: systemImage) {
            Text(value)
                .font(.system(size: 30, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let detail {
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            if let fraction {
                UsageBar(fraction: fraction)
            }
        }
    }
}

private struct UsageBar: View {
    let fraction: Double

    var body: some View {
        ProgressView(value: min(max(fraction, 0), 1))
            .tint(fraction > 0.9 ? .red : fraction > 0.75 ? .orange : .accentColor)
    }
}

private struct VolumesCard: View {
    let volumes: [VolumeStat]

    var body: some View {
        Card(title: "Disks", systemImage: "internaldrive") {
            if volumes.isEmpty {
                Text("No volumes").foregroundStyle(.secondary)
            }
            ForEach(volumes) { volume in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Image(systemName: volume.isInternal ? "internaldrive" : "externaldrive")
                        Text(volume.name).lineLimit(1)
                        Spacer()
                        Text("\(ByteFormat.file(volume.availableBytes)) free")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    UsageBar(fraction: volume.usedFraction)
                }
            }
        }
    }
}

private struct ProcessesCard: View {
    let processes: [ProcessUsage]

    var body: some View {
        Card(title: "Top Processes", systemImage: "list.number") {
            ForEach(processes) { process in
                HStack {
                    Text(process.name).lineLimit(1)
                    Spacer()
                    Text(String(format: "%.1f %%", process.cpuPercent))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        }
    }
}

/// Byte-Angaben für die Anzeige.
enum ByteFormat {
    static func memory(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .memory)
    }

    static func file(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    static func rate(_ bytesPerSecond: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytesPerSecond), countStyle: .file) + "/s"
    }
}
