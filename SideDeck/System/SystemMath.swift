//
//  SystemMath.swift
//  SideDeck
//
//  Reine Rechenlogik für die System-Seite, ohne Systemaufrufe, damit sie testbar bleibt.
//

import Foundation

/// Kumulierte CPU-Ticks aller Kerne (aus `HOST_CPU_LOAD_INFO`).
nonisolated struct CPUTicks: Equatable, Sendable {
    var user: UInt64
    var system: UInt64
    var idle: UInt64
    var nice: UInt64

    /// Auslastung 0…1 zwischen zwei Messungen. Bei Rücksprung der Zähler oder ohne Differenz: 0.
    static func usage(from old: CPUTicks, to new: CPUTicks) -> Double {
        guard new.user >= old.user, new.system >= old.system,
              new.idle >= old.idle, new.nice >= old.nice else { return 0 }
        let busy = (new.user - old.user) + (new.system - old.system) + (new.nice - old.nice)
        let total = busy + (new.idle - old.idle)
        guard total > 0 else { return 0 }
        return Double(busy) / Double(total)
    }
}

/// Kumulierte Bytes über alle Netzwerkschnittstellen.
nonisolated struct NetworkCounters: Equatable, Sendable {
    var received: UInt64
    var sent: UInt64

    /// Bytes pro Sekunde. Die Kernel-Zähler sind 32 Bit und laufen über; ein Rücksprung zählt als 0.
    static func rate(from old: NetworkCounters, to new: NetworkCounters, interval: TimeInterval) -> (down: Double, up: Double) {
        guard interval > 0 else { return (0, 0) }
        let down = new.received >= old.received ? Double(new.received - old.received) / interval : 0
        let up = new.sent >= old.sent ? Double(new.sent - old.sent) / interval : 0
        return (down, up)
    }
}

/// Ein Prozess mit seinem CPU-Anteil (100 % = ein voller Kern).
nonisolated struct ProcessUsage: Equatable, Sendable, Identifiable {
    let name: String
    let cpuPercent: Double

    var id: String { name }
}

/// Parst die Ausgabe von `ps -Aceo pcpu=,comm= -r`: je Zeile CPU-Prozent, dann der Name (darf Leerzeichen enthalten).
nonisolated enum ProcessListParser {
    static func parse(_ output: String, limit: Int) -> [ProcessUsage] {
        var result: [ProcessUsage] = []
        for line in output.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard let space = trimmed.firstIndex(of: " "),
                  let cpu = Double(trimmed[..<space]) else { continue }
            let name = trimmed[space...].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { continue }
            result.append(ProcessUsage(name: name, cpuPercent: cpu))
            if result.count == limit { break }
        }
        return result
    }
}

/// Kompakte Uptime: "12m", "4h 12m", "3d 4h".
nonisolated enum UptimeFormat {
    static func string(seconds: TimeInterval) -> String {
        let total = Int(seconds) / 60
        let days = total / 1440
        let hours = (total % 1440) / 60
        let minutes = total % 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(minutes)m" }
        return "\(minutes)m"
    }
}
