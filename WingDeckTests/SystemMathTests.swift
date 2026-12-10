//
//  SystemMathTests.swift
//  WingDeckTests
//

import Testing
@testable import WingDeck

struct CPUUsageTests {
    @Test func auslastungAusTickDifferenz() {
        let old = CPUTicks(user: 100, system: 50, idle: 800, nice: 50)
        let new = CPUTicks(user: 160, system: 70, idle: 900, nice: 70)
        // busy: 60 + 20 + 20 = 100, gesamt: 100 + 100 = 200
        #expect(CPUTicks.usage(from: old, to: new) == 0.5)
    }

    @Test func keineDifferenzErgibtNull() {
        let ticks = CPUTicks(user: 1, system: 1, idle: 1, nice: 1)
        #expect(CPUTicks.usage(from: ticks, to: ticks) == 0)
    }

    @Test func zaehlerRuecksprungErgibtNull() {
        let old = CPUTicks(user: 500, system: 500, idle: 500, nice: 0)
        let new = CPUTicks(user: 10, system: 10, idle: 10, nice: 0)
        #expect(CPUTicks.usage(from: old, to: new) == 0)
    }
}

struct NetworkRateTests {
    @Test func rateProSekunde() {
        let old = NetworkCounters(received: 1_000, sent: 500)
        let new = NetworkCounters(received: 5_000, sent: 1_500)
        let rate = NetworkCounters.rate(from: old, to: new, interval: 2)
        #expect(rate.down == 2_000)
        #expect(rate.up == 500)
    }

    @Test func zaehlerUeberlaufErgibtNullStattNegativ() {
        let old = NetworkCounters(received: 9_000, sent: 9_000)
        let new = NetworkCounters(received: 100, sent: 9_100)
        let rate = NetworkCounters.rate(from: old, to: new, interval: 1)
        #expect(rate.down == 0)
        #expect(rate.up == 100)
    }

    @Test func intervallNullErgibtNull() {
        let rate = NetworkCounters.rate(
            from: NetworkCounters(received: 0, sent: 0),
            to: NetworkCounters(received: 10, sent: 10),
            interval: 0
        )
        #expect(rate.down == 0 && rate.up == 0)
    }
}

struct ProcessListParserTests {
    @Test func parstPsAusgabeMitLeerzeichenImNamen() {
        let output = """
         42.5 Google Chrome Helper
          7.0 Xcode
          0.3 WindowServer

        """
        let processes = ProcessListParser.parse(output, limit: 5)
        #expect(processes == [
            ProcessUsage(name: "Google Chrome Helper", cpuPercent: 42.5),
            ProcessUsage(name: "Xcode", cpuPercent: 7.0),
            ProcessUsage(name: "WindowServer", cpuPercent: 0.3),
        ])
    }

    @Test func limitUndKaputteZeilen() {
        let output = "abc\n 3,5 Deutsch\n 9.0 A\n 8.0 B\n 7.0 C\n"
        let processes = ProcessListParser.parse(output, limit: 2)
        #expect(processes.map(\.name) == ["A", "B"])
    }
}

struct UptimeFormatTests {
    @Test func formate() {
        #expect(UptimeFormat.string(seconds: 59) == "0m")
        #expect(UptimeFormat.string(seconds: 12 * 60) == "12m")
        #expect(UptimeFormat.string(seconds: 4 * 3600 + 12 * 60) == "4h 12m")
        #expect(UptimeFormat.string(seconds: 3 * 86400 + 4 * 3600 + 59 * 60) == "3d 4h")
    }
}

struct VolumeAvailableTests {
    @Test func apfsNimmtWertFuerWichtigeNutzung() {
        #expect(VolumeStat.availableBytes(importantUsage: 22_000, plain: 19_000) == 22_000)
    }

    @Test func exfatLiefertNullUndFaelltAufEinfachenWertZurueck() {
        // Echter Fall: SAMSUNG (ExFAT) meldet important = 0, frei sind aber ~972 GB.
        #expect(VolumeStat.availableBytes(importantUsage: 0, plain: 972_171_771_904) == 972_171_771_904)
    }

    @Test func ohneWerteNull() {
        #expect(VolumeStat.availableBytes(importantUsage: nil, plain: nil) == 0)
    }
}
