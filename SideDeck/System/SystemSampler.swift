//
//  SystemSampler.swift
//  SideDeck
//
//  Liest die Systemwerte über Mach, sysctl, getifaddrs, IOKit und `ps` aus.
//  Läuft als eigener Actor, damit der Main-Thread nie auf Systemaufrufe wartet.
//

import Foundation
import Darwin
import IOKit.ps

nonisolated struct VolumeStat: Equatable, Sendable, Identifiable {
    let name: String
    let totalBytes: Int64
    let availableBytes: Int64
    let isInternal: Bool

    var id: String { name }

    /// Freier Platz für die Anzeige. Der APFS-Wert "für wichtige Nutzung" ist am genauesten,
    /// aber Nicht-APFS-Volumes (z. B. ExFAT) liefern dort 0 statt nil: dann zählt der einfache Wert.
    static func availableBytes(importantUsage: Int64?, plain: Int?) -> Int64 {
        if let importantUsage, importantUsage > 0 { return importantUsage }
        return Int64(plain ?? 0)
    }

    var usedFraction: Double {
        totalBytes > 0 ? Double(totalBytes - availableBytes) / Double(totalBytes) : 0
    }
}

nonisolated struct BatteryStat: Equatable, Sendable {
    /// Ladestand 0…1.
    let level: Double
    let isCharging: Bool
    let isOnPowerAdapter: Bool
}

/// Eine Messung aller Werte der System-Seite.
nonisolated struct SystemSnapshot: Equatable, Sendable {
    /// Auslastung 0…1, `nil` bei der ersten Messung (braucht eine Differenz).
    var cpuUsage: Double?
    var memoryUsedBytes: UInt64
    var memoryTotalBytes: UInt64
    var volumes: [VolumeStat]
    var battery: BatteryStat?
    /// Bytes pro Sekunde, `nil` bei der ersten Messung.
    var networkDown: Double?
    var networkUp: Double?
    var uptime: TimeInterval
    var topProcesses: [ProcessUsage]
}

actor SystemSampler {
    private let host = mach_host_self()
    private var lastTicks: CPUTicks?
    private var lastNetwork: (counters: NetworkCounters, date: Date)?
    private var cachedVolumes: [VolumeStat] = []
    private var samplesSinceVolumeRefresh = Int.max

    /// Volumes ändern sich selten und die Abfrage ist vergleichsweise teuer: nur jede n-te Messung.
    private let volumeRefreshEvery = 15

    func sample() -> SystemSnapshot {
        let cpu = sampleCPU()
        let network = sampleNetwork()

        if samplesSinceVolumeRefresh >= volumeRefreshEvery {
            cachedVolumes = Self.readVolumes()
            samplesSinceVolumeRefresh = 0
        }
        samplesSinceVolumeRefresh += 1

        return SystemSnapshot(
            cpuUsage: cpu,
            memoryUsedBytes: readMemoryUsed(),
            memoryTotalBytes: ProcessInfo.processInfo.physicalMemory,
            volumes: cachedVolumes,
            battery: Self.readBattery(),
            networkDown: network?.down,
            networkUp: network?.up,
            uptime: Self.readUptime(),
            topProcesses: Self.readTopProcesses(limit: 5)
        )
    }

    /// Erzwingt beim nächsten `sample()` ein Neueinlesen der Volumes (z. B. nach dem Anstecken einer Platte).
    func invalidateVolumes() {
        samplesSinceVolumeRefresh = Int.max
    }

    // MARK: - CPU

    private func sampleCPU() -> Double? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        let ticks = CPUTicks(
            user: UInt64(info.cpu_ticks.0),
            system: UInt64(info.cpu_ticks.1),
            idle: UInt64(info.cpu_ticks.2),
            nice: UInt64(info.cpu_ticks.3)
        )
        defer { lastTicks = ticks }
        guard let lastTicks else { return nil }
        return CPUTicks.usage(from: lastTicks, to: ticks)
    }

    // MARK: - Speicher

    /// Entspricht ungefähr "Belegter Speicher" in der Aktivitätsanzeige: App-Speicher + gebunden + komprimiert.
    private func readMemoryUsed() -> UInt64 {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }

        let pageSize = UInt64(getpagesize())
        let appPages = UInt64(stats.internal_page_count) - min(UInt64(stats.internal_page_count), UInt64(stats.purgeable_count))
        let pages = appPages + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)
        return pages * pageSize
    }

    // MARK: - Netzwerk

    private func sampleNetwork() -> (down: Double, up: Double)? {
        guard let counters = Self.readNetworkCounters() else { return nil }
        let now = Date()
        defer { lastNetwork = (counters, now) }
        guard let lastNetwork else { return nil }
        return NetworkCounters.rate(from: lastNetwork.counters, to: counters, interval: now.timeIntervalSince(lastNetwork.date))
    }

    /// Summiert nur physische Schnittstellen (`en*`), damit VPN-Tunnel den Verkehr nicht doppelt zählen.
    private static func readNetworkCounters() -> NetworkCounters? {
        var addresses: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addresses) == 0, let first = addresses else { return nil }
        defer { freeifaddrs(addresses) }

        var counters = NetworkCounters(received: 0, sent: 0)
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let entry = pointer.pointee
            guard let address = entry.ifa_addr,
                  address.pointee.sa_family == UInt8(AF_LINK),
                  entry.ifa_flags & UInt32(IFF_UP) != 0,
                  let data = entry.ifa_data,
                  String(cString: entry.ifa_name).hasPrefix("en")
            else { continue }
            let stats = data.assumingMemoryBound(to: if_data.self).pointee
            counters.received += UInt64(stats.ifi_ibytes)
            counters.sent += UInt64(stats.ifi_obytes)
        }
        return counters
    }

    // MARK: - Volumes

    private static func readVolumes() -> [VolumeStat] {
        let keys: [URLResourceKey] = [
            .volumeLocalizedNameKey, .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey,
            .volumeIsInternalKey, .volumeIsBrowsableKey,
        ]
        let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys,
            options: [.skipHiddenVolumes]
        ) ?? []

        return urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.volumeIsBrowsable == true,
                  let total = values.volumeTotalCapacity, total > 0
            else { return nil }
            let available = VolumeStat.availableBytes(
                importantUsage: values.volumeAvailableCapacityForImportantUsage,
                plain: values.volumeAvailableCapacity
            )
            return VolumeStat(
                name: values.volumeLocalizedName ?? url.lastPathComponent,
                totalBytes: Int64(total),
                availableBytes: available,
                isInternal: values.volumeIsInternal ?? false
            )
        }
        // Interne zuerst, danach alphabetisch.
        .sorted { ($0.isInternal ? 0 : 1, $0.name) < ($1.isInternal ? 0 : 1, $1.name) }
    }

    // MARK: - Akku

    private static func readBattery() -> BatteryStat? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }

        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = description[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = description[kIOPSMaxCapacityKey] as? Int, maximum > 0
            else { continue }
            return BatteryStat(
                level: Double(current) / Double(maximum),
                isCharging: description[kIOPSIsChargingKey] as? Bool ?? false,
                isOnPowerAdapter: description[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            )
        }
        return nil
    }

    // MARK: - Uptime

    /// Zeit seit dem Booten inklusive Ruhezustand (anders als `ProcessInfo.systemUptime`).
    private static func readUptime() -> TimeInterval {
        var bootTime = timeval()
        var size = MemoryLayout<timeval>.stride
        var mib: [Int32] = [CTL_KERN, KERN_BOOTTIME]
        guard sysctl(&mib, 2, &bootTime, &size, nil, 0) == 0 else {
            return ProcessInfo.processInfo.systemUptime
        }
        return Date().timeIntervalSince1970 - TimeInterval(bootTime.tv_sec)
    }

    // MARK: - Prozesse

    private static func readTopProcesses(limit: Int) -> [ProcessUsage] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-Aceo", "pcpu=,comm=", "-r"]
        // Punkt als Dezimaltrennzeichen erzwingen, unabhängig von der Systemsprache.
        process.environment = ["LC_ALL": "C"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return []
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return ProcessListParser.parse(String(decoding: data, as: UTF8.self), limit: limit)
    }
}
