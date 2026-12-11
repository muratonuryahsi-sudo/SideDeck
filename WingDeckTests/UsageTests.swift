//
//  UsageTests.swift
//  WingDeckTests
//

import Foundation
import Testing
@testable import WingDeck

struct CodexUsageTests {
    // Echte Zeile aus ~/.codex/sessions (gekürzt).
    private let line = #"{"timestamp":"2026-12-10T23:35:33.476Z","type":"event_msg","payload":{"type":"token_count","info":null,"rate_limits":{"limit_id":"codex","primary":{"used_percent":5.0,"window_minutes":43200,"resets_at":1799146464},"secondary":{"used_percent":40.0,"window_minutes":300,"resets_at":1799000000},"credits":{"has_credits":true,"unlimited":false,"balance":"1400.0000000000"},"plan_type":"free"}}}"#

    @Test func liestFensterUndGuthaben() throws {
        let usage = try #require(CodexUsage.parse(line: Data(line.utf8)))
        #expect(usage.meters.count == 2)
        #expect(usage.meters[0] == UsageMeter(title: "30 Tage", usedFraction: 0.05,
                                              resetsAt: Date(timeIntervalSince1970: 1799146464)))
        #expect(usage.meters[1].title == "5 Std")
        #expect(usage.meters[1].usedFraction == 0.4)
        #expect(usage.detail == "1400 Credits · free")
    }

    @Test func letzteZeileMitRateLimitsGewinnt() throws {
        let older = line.replacingOccurrences(of: "\"used_percent\":5.0", with: "\"used_percent\":1.0")
        let text = older + "\n" + #"{"type":"event_msg","payload":{"type":"other"}}"# + "\n" + line + "\n"
        let usage = try #require(CodexUsage.parse(log: Data(text.utf8)))
        #expect(usage.meters[0].usedFraction == 0.05)
    }

    @Test func ohneRateLimitsNil() {
        #expect(CodexUsage.parse(log: Data(#"{"type":"event_msg"}"#.utf8)) == nil)
    }
}

struct CopilotUsageTests {
    @Test func liestPremiumKontingent() throws {
        let json = #"{"copilot_plan":"individual","access_type_sku":"free_educational_quota","quota_reset_date_utc":"2027-01-01T00:00:00.000Z","quota_snapshots":{"chat":{"entitlement":0,"remaining":0,"percent_remaining":100.0,"unlimited":true},"premium_interactions":{"entitlement":200,"remaining":194,"percent_remaining":97.0,"unlimited":false}}}"#
        let usage = try CopilotUsage.parse(Data(json.utf8))
        let meter = try #require(usage.meters.first)
        #expect(meter.title == "Premium")
        #expect(abs(meter.usedFraction - 0.03) < 0.0001)
        #expect(meter.resetsAt == ISO8601DateFormatter().date(from: "2027-01-01T00:00:00Z"))
        #expect(usage.detail == "194 von 200 übrig")
    }
}

struct AntigravityUsageTests {
    @Test func liestGruppenUndBuckets() throws {
        let json = #"{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"gemini-weekly","window":"weekly","remaining_fraction":0.96,"reset_time":"2026-12-13T12:36:40Z"},{"id":"gemini-5h","window":"5h","remaining_fraction":1,"reset_time":"2026-12-11T04:59:32Z"}]},{"name":"Claude and GPT models","buckets":[{"id":"x-weekly","window":"weekly","remaining_fraction":1}]}]}}}"#
        let usages = try AntigravityUsage.parse(Data(json.utf8))
        #expect(usages.map(\.name) == ["Gemini Models", "Claude and GPT models"])
        let gemini = usages[0]
        #expect(gemini.meters.map(\.title) == ["Woche", "5 Std"])
        #expect(abs(gemini.meters[0].usedFraction - 0.04) < 0.0001)
        #expect(gemini.meters[0].resetsAt == ISO8601DateFormatter().date(from: "2026-12-13T12:36:40Z"))
        #expect(usages[1].meters[0].resetsAt == nil)
    }

    @Test func fehlerStatusWirft() {
        #expect(throws: (any Error).self) {
            try AntigravityUsage.parse(Data(#"{"status":"ERROR"}"#.utf8))
        }
    }
}

struct ClaudeUsageTests {
    @Test func liestBridgeDatei() throws {
        let json = #"{"updated_at":1799000000,"rate_limits":{"five_hour":{"used_percentage":23.5,"resets_at":1799010000},"seven_day":{"used_percentage":61,"resets_at":1799300000}}}"#
        let usage = try ClaudeUsage.parse(Data(json.utf8))
        #expect(usage.meters == [
            UsageMeter(title: "5 Std", usedFraction: 0.235, resetsAt: Date(timeIntervalSince1970: 1799010000)),
            UsageMeter(title: "Woche", usedFraction: 0.61, resetsAt: Date(timeIntervalSince1970: 1799300000)),
        ])
        #expect(usage.updatedAt == Date(timeIntervalSince1970: 1799000000))
    }

    @Test func fehlendesFensterWirdWeggelassen() throws {
        let json = #"{"updated_at":1,"rate_limits":{"seven_day":{"used_percentage":10,"resets_at":5}}}"#
        #expect(try ClaudeUsage.parse(Data(json.utf8)).meters.map(\.title) == ["Woche"])
    }
}

struct ClaudeOAuthUsageTests {
    @Test func liestUsageEndpunkt() throws {
        let json = #"{"five_hour":{"utilization":62.0,"utilization_precise":61.9,"resets_at":"2026-12-11T03:00:00.820722+00:00"},"seven_day":{"utilization":9.0,"resets_at":"2026-12-15T22:00:00.820747+00:00"},"seven_day_opus":null}"#
        let now = Date(timeIntervalSince1970: 1_796_947_000)
        let usage = try ClaudeUsage.parseOAuth(Data(json.utf8), at: now)
        #expect(usage.meters.map(\.title) == ["5 Std", "Woche"])
        #expect(abs(usage.meters[0].usedFraction - 0.619) < 0.0001)
        #expect(abs(usage.meters[1].usedFraction - 0.09) < 0.0001)
        let reset = try #require(usage.meters[0].resetsAt)
        #expect(abs(reset.timeIntervalSince1970 - 1_796_958_000.82) < 0.01)
        #expect(usage.updatedAt == now)
    }

    @Test func tokenAusKeychainJSON() throws {
        let json = #"{"claudeAiOauth":{"accessToken":"abc","refreshToken":"r","expiresAt":2000000}}"#
        let token = try ClaudeUsage.token(fromCredentials: Data(json.utf8))
        #expect(token.accessToken == "abc")
        #expect(token.expiresAt == Date(timeIntervalSince1970: 2000))
    }
}

struct UsageMeterTests {
    @Test func abgelaufenesFensterGiltAlsLeer() {
        let now = Date(timeIntervalSince1970: 1000)
        let expired = UsageMeter(title: "5 Std", usedFraction: 0.8, resetsAt: Date(timeIntervalSince1970: 999))
        #expect(expired.effectiveUsed(at: now) == 0)
        let running = UsageMeter(title: "5 Std", usedFraction: 0.8, resetsAt: Date(timeIntervalSince1970: 2000))
        #expect(running.effectiveUsed(at: now) == 0.8)
    }

    @Test func countdownText() {
        let now = Date(timeIntervalSince1970: 0)
        #expect(UsageMeter.countdown(to: Date(timeIntervalSince1970: 45 * 60), from: now) == "45 min")
        #expect(UsageMeter.countdown(to: Date(timeIntervalSince1970: 3 * 3600 + 20 * 60), from: now) == "3 h 20 min")
        #expect(UsageMeter.countdown(to: Date(timeIntervalSince1970: 2 * 86400 + 5 * 3600), from: now) == "2 T 5 h")
        #expect(UsageMeter.countdown(to: Date(timeIntervalSince1970: -5), from: now) == "jetzt")
    }
}
