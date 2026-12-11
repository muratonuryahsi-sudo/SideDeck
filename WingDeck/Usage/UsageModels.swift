//
//  UsageModels.swift
//  WingDeck
//
//  Verbrauchte Limits der AI-Tools und Parser für ihre Quellen (Spike 2026-12-11, G-008).
//

import Foundation

/// Ein Limit-Fenster, z. B. „5 Std“ mit 23 % verbraucht.
nonisolated struct UsageMeter: Equatable, Sendable {
    let title: String
    /// 0…1
    let usedFraction: Double
    let resetsAt: Date?

    init(title: String, usedFraction: Double, resetsAt: Date?) {
        self.title = title
        self.usedFraction = min(max(usedFraction, 0), 1)
        self.resetsAt = resetsAt
    }

    /// Nach dem Reset ist das Fenster wieder leer, auch wenn die Quelle noch den alten Wert meldet
    /// (z. B. Claude, wenn Claude Code seitdem nicht lief).
    func effectiveUsed(at now: Date) -> Double {
        if let resetsAt, resetsAt <= now { return 0 }
        return usedFraction
    }

    static func countdown(to date: Date, from now: Date) -> String {
        let seconds = Int(date.timeIntervalSince(now))
        guard seconds > 0 else { return "jetzt" }
        let minutes = seconds / 60
        let hours = minutes / 60
        let days = hours / 24
        if days > 0 { return "\(days) T \(hours % 24) h" }
        if hours > 0 { return "\(hours) h \(minutes % 60) min" }
        return "\(max(minutes, 1)) min"
    }

    /// Fenstertitel aus der Länge in Minuten.
    static func windowTitle(minutes: Int) -> String {
        switch minutes {
        case 300: "5 Std"
        case 10080: "Woche"
        case 43200: "30 Tage"
        case let m where m % 1440 == 0: "\(m / 1440) Tage"
        case let m where m % 60 == 0: "\(m / 60) Std"
        default: "\(minutes) min"
        }
    }
}

/// Stand eines Tools (oder einer Modellgruppe).
nonisolated struct ProviderUsage: Equatable, Sendable, Identifiable {
    let name: String
    var meters: [UsageMeter]
    /// Zusatzinfo, z. B. Guthaben.
    var detail: String? = nil
    /// Wann die Quelle die Werte zuletzt gemeldet hat.
    var updatedAt: Date? = nil

    var id: String { name }
}

nonisolated struct UsageError: LocalizedError, Sendable {
    let message: String
    var errorDescription: String? { message }
}

// MARK: - Codex (~/.codex/sessions/**/rollout-*.jsonl)

nonisolated enum CodexUsage {
    private struct Line: Decodable {
        struct Payload: Decodable { let rate_limits: Limits? }
        let timestamp: String?
        let payload: Payload?
    }

    private struct Limits: Decodable {
        struct Window: Decodable { let used_percent: Double; let window_minutes: Int?; let resets_at: Double? }
        struct Credits: Decodable { let has_credits: Bool?; let unlimited: Bool?; let balance: String? }
        let primary: Window?
        let secondary: Window?
        let credits: Credits?
        let plan_type: String?
    }

    static func parse(line: Data) -> ProviderUsage? {
        guard let decoded = try? JSONDecoder().decode(Line.self, from: line),
              let limits = decoded.payload?.rate_limits else { return nil }
        let meters = [limits.primary, limits.secondary].compactMap { window -> UsageMeter? in
            guard let window else { return nil }
            return UsageMeter(title: UsageMeter.windowTitle(minutes: window.window_minutes ?? 0),
                              usedFraction: window.used_percent / 100,
                              resetsAt: window.resets_at.map(Date.init(timeIntervalSince1970:)))
        }
        var details: [String] = []
        if let credits = limits.credits {
            if credits.unlimited == true {
                details.append("Credits unbegrenzt")
            } else if let balance = credits.balance.flatMap(Double.init) {
                details.append("\(Int(balance)) Credits")
            }
        }
        if let plan = limits.plan_type { details.append(plan) }
        let updated = decoded.timestamp.flatMap { try? Date($0, strategy: .iso8601) }
        return ProviderUsage(name: "Codex", meters: meters,
                             detail: details.isEmpty ? nil : details.joined(separator: " · "),
                             updatedAt: updated)
    }

    /// Letzte Zeile mit `rate_limits` in einem Sitzungsprotokoll.
    static func parse(log: Data) -> ProviderUsage? {
        let marker = Data("rate_limits".utf8)
        for line in log.split(separator: UInt8(ascii: "\n")).reversed() where line.range(of: marker) != nil {
            if let usage = parse(line: Data(line)) { return usage }
        }
        return nil
    }
}

// MARK: - GitHub Copilot (gh api /copilot_internal/user, inoffiziell)

nonisolated enum CopilotUsage {
    private struct Response: Decodable {
        struct Snapshot: Decodable { let entitlement: Int?; let remaining: Int?; let percent_remaining: Double?; let unlimited: Bool? }
        let quota_reset_date_utc: String?
        let quota_snapshots: [String: Snapshot]?
    }

    static func parse(_ data: Data) throws -> ProviderUsage {
        let response = try JSONDecoder().decode(Response.self, from: data)
        let reset = response.quota_reset_date_utc.flatMap { try? Date($0, strategy: .iso8601) }
        guard let premium = response.quota_snapshots?["premium_interactions"] else {
            throw UsageError(message: "Copilot: kein Premium-Kontingent in der Antwort")
        }
        if premium.unlimited == true {
            return ProviderUsage(name: "Copilot", meters: [], detail: "Premium unbegrenzt")
        }
        let percentRemaining = premium.percent_remaining
            ?? premium.remaining.flatMap { remaining in premium.entitlement.map { Double(remaining) / Double(max($0, 1)) * 100 } }
            ?? 100
        var detail: String?
        if let remaining = premium.remaining, let entitlement = premium.entitlement {
            detail = "\(remaining) von \(entitlement) übrig"
        }
        return ProviderUsage(name: "Copilot",
                             meters: [UsageMeter(title: "Premium", usedFraction: 1 - percentRemaining / 100, resetsAt: reset)],
                             detail: detail)
    }
}

// MARK: - Antigravity / Gemini (agy usage --json)

nonisolated enum AntigravityUsage {
    private struct Response: Decodable {
        struct Bucket: Decodable { let window: String?; let remaining_fraction: Double?; let reset_time: String? }
        struct Group: Decodable { let name: String; let buckets: [Bucket]? }
        struct Payload: Decodable { let groups: [Group]? }
        struct Command: Decodable { let data: Payload? }
        let status: String?
        let command: Command?
    }

    static func parse(_ data: Data) throws -> [ProviderUsage] {
        let response = try JSONDecoder().decode(Response.self, from: data)
        guard response.status == "SUCCESS", let groups = response.command?.data?.groups else {
            throw UsageError(message: "Antigravity: agy usage meldet \(response.status ?? "keinen Status")")
        }
        return groups.map { group in
            let meters = (group.buckets ?? []).map { bucket in
                UsageMeter(title: title(for: bucket.window),
                           usedFraction: 1 - (bucket.remaining_fraction ?? 1),
                           resetsAt: bucket.reset_time.flatMap { $0.isEmpty ? nil : try? Date($0, strategy: .iso8601) })
            }
            return ProviderUsage(name: group.name, meters: meters)
        }
    }

    private static func title(for window: String?) -> String {
        switch window {
        case "weekly": "Woche"
        case "5h": "5 Std"
        case let other?: other
        case nil: "Limit"
        }
    }
}

// MARK: - Claude (Statusline-Bridge, siehe scripts/claude-statusline-bridge.sh)

nonisolated enum ClaudeUsage {
    private struct File: Decodable {
        struct Window: Decodable { let used_percentage: Double?; let resets_at: Double? }
        struct Limits: Decodable { let five_hour: Window?; let seven_day: Window? }
        let updated_at: Double?
        let rate_limits: Limits?
    }

    static func parse(_ data: Data) throws -> ProviderUsage {
        let file = try JSONDecoder().decode(File.self, from: data)
        let windows: [(String, File.Window?)] = [("5 Std", file.rate_limits?.five_hour), ("Woche", file.rate_limits?.seven_day)]
        let meters = windows.compactMap { title, window -> UsageMeter? in
            guard let window, let used = window.used_percentage else { return nil }
            return UsageMeter(title: title, usedFraction: used / 100,
                              resetsAt: window.resets_at.map(Date.init(timeIntervalSince1970:)))
        }
        return ProviderUsage(name: "Claude", meters: meters,
                             updatedAt: file.updated_at.map(Date.init(timeIntervalSince1970:)))
    }

    // MARK: Direktabfrage (inoffiziell)

    /// Antwort von https://api.anthropic.com/api/oauth/usage, wie sie Claude Code selbst nutzt.
    static func parseOAuth(_ data: Data, at now: Date) throws -> ProviderUsage {
        struct Window: Decodable { let utilization: Double?; let utilization_precise: Double?; let resets_at: String? }
        struct Response: Decodable { let five_hour: Window?; let seven_day: Window? }
        let response = try JSONDecoder().decode(Response.self, from: data)
        let windows: [(String, Window?)] = [("5 Std", response.five_hour), ("Woche", response.seven_day)]
        let meters = windows.compactMap { title, window -> UsageMeter? in
            guard let window, let used = window.utilization_precise ?? window.utilization else { return nil }
            return UsageMeter(title: title, usedFraction: used / 100, resetsAt: window.resets_at.flatMap(parseDate))
        }
        guard !meters.isEmpty else { throw UsageError(message: "Claude: Antwort ohne Limits") }
        return ProviderUsage(name: "Claude", meters: meters, updatedAt: now)
    }

    struct OAuthToken: Equatable, Sendable {
        let accessToken: String
        let expiresAt: Date?
    }

    /// Inhalt des Keychain-Eintrags „Claude Code-credentials“.
    static func token(fromCredentials data: Data) throws -> OAuthToken {
        struct Credentials: Decodable {
            struct OAuth: Decodable { let accessToken: String; let expiresAt: Double? }
            let claudeAiOauth: OAuth?
        }
        guard let oauth = try JSONDecoder().decode(Credentials.self, from: data).claudeAiOauth else {
            throw UsageError(message: "Claude: kein OAuth-Token im Schlüsselbund")
        }
        return OAuthToken(accessToken: oauth.accessToken,
                          expiresAt: oauth.expiresAt.map { Date(timeIntervalSince1970: $0 / 1000) })
    }

    /// ISO 8601 mit Mikrosekunden („2026-12-11T03:00:00.820722+00:00“).
    private static func parseDate(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        // ISO8601DateFormatter versteht nur Millisekunden: Nachkommastellen kürzen.
        if let dot = text.firstIndex(of: "."),
           let zone = text[dot...].firstIndex(where: { $0 == "+" || $0 == "-" || $0 == "Z" }) {
            let fraction = text[text.index(after: dot)..<zone].prefix(3)
            if let date = formatter.date(from: String(text[..<dot]) + "." + fraction + String(text[zone...])) { return date }
        }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }
}
