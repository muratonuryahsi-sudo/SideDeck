//
//  WingDeckTests.swift
//  WingDeckTests
//

import CoreGraphics
import Foundation
import Testing
@testable import WingDeck

struct DisplaySelectionTests {
    private let lg = DisplayInfo(
        id: 1, name: "LG ULTRAGEAR",
        frame: CGRect(x: 0, y: 0, width: 2560, height: 1440),
        visibleFrame: CGRect(x: 0, y: 0, width: 2560, height: 1415),
        isMain: true
    )
    private let zowie = DisplayInfo(
        id: 2, name: "ZOWIE XL LCD",
        frame: CGRect(x: 2560, y: -240, width: 1080, height: 1920),
        visibleFrame: CGRect(x: 2560, y: -240, width: 1080, height: 1895),
        isMain: false
    )
    private let ipad = DisplayInfo(
        id: 3, name: "Sidecar Display",
        frame: CGRect(x: -1366, y: 0, width: 1366, height: 1024),
        visibleFrame: CGRect(x: -1366, y: 0, width: 1366, height: 999),
        isMain: false
    )

    @Test func bevorzugterBildschirmWirdGewaehlt() {
        let chosen = DisplaySelection.choose(preferredName: "Sidecar Display", from: [lg, zowie, ipad])
        #expect(chosen == ipad)
    }

    @Test func fehlenderBildschirmFaelltAufNebenbildschirmZurueck() {
        // iPad getrennt: Dashboard soll auf dem vertikalen Monitor landen, nicht auf dem Hauptbildschirm.
        let chosen = DisplaySelection.choose(preferredName: "Sidecar Display", from: [lg, zowie])
        #expect(chosen == zowie)
    }

    @Test func nurHauptbildschirmBleibtUebrig() {
        #expect(DisplaySelection.choose(preferredName: "Sidecar Display", from: [lg]) == lg)
        #expect(DisplaySelection.choose(preferredName: nil, from: []) == nil)
    }

    @Test func naechsterBildschirmLaeuftUm() {
        let ordered = DisplaySelection.sorted([lg, zowie, ipad])
        #expect(ordered == [ipad, lg, zowie])
        #expect(DisplaySelection.next(after: lg, in: ordered) == zowie)
        #expect(DisplaySelection.next(after: zowie, in: ordered) == ipad)
        #expect(DisplaySelection.next(after: nil, in: ordered) == ipad)
    }

    @Test func ausrichtungFolgtSeitenverhaeltnis() {
        #expect(zowie.orientation == .portrait)
        #expect(lg.orientation == .landscape)
        #expect(Orientation(size: CGSize(width: 100, height: 100)) == .landscape)
    }
}

@MainActor
struct LegacyMigrationTests {
    private func temporaryDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("WingDeckMigration-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func freshDefaults() -> UserDefaults {
        let name = "WingDeckTests-\(UUID().uuidString)"
        return UserDefaults(suiteName: name)!
    }

    @Test func uebernimmtConfigUndEinstellungenEinmal() throws {
        let root = temporaryDirectory()
        let oldDirectory = root.appendingPathComponent("SideDeck")
        try FileManager.default.createDirectory(at: oldDirectory, withIntermediateDirectories: true)
        try Data("{\"alt\":true}".utf8).write(to: oldDirectory.appendingPathComponent("deck.json"))
        let newFile = root.appendingPathComponent("WingDeck/deck.json")

        let legacy = freshDefaults()
        legacy.set("ZOWIE XL LCD", forKey: "preferredDisplayName")
        legacy.set(true, forKey: "alwaysOnTop")
        let defaults = freshDefaults()

        LegacyMigration.run(oldSupportDirectory: oldDirectory, newConfigFile: newFile, legacyDefaults: legacy, defaults: defaults)

        #expect(try String(contentsOf: newFile, encoding: .utf8) == "{\"alt\":true}")
        #expect(defaults.string(forKey: "preferredDisplayName") == "ZOWIE XL LCD")
        #expect(defaults.bool(forKey: "alwaysOnTop"))

        // Zweiter Lauf darf spätere Änderungen nicht mehr überschreiben.
        defaults.set("LG ULTRAGEAR", forKey: "preferredDisplayName")
        LegacyMigration.run(oldSupportDirectory: oldDirectory, newConfigFile: newFile, legacyDefaults: legacy, defaults: defaults)
        #expect(defaults.string(forKey: "preferredDisplayName") == "LG ULTRAGEAR")
    }

    @Test func ueberschreibtVorhandeneNeueConfigNicht() throws {
        let root = temporaryDirectory()
        let oldDirectory = root.appendingPathComponent("SideDeck")
        try FileManager.default.createDirectory(at: oldDirectory, withIntermediateDirectories: true)
        try Data("alt".utf8).write(to: oldDirectory.appendingPathComponent("deck.json"))
        let newFile = root.appendingPathComponent("WingDeck/deck.json")
        try FileManager.default.createDirectory(at: newFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("neu".utf8).write(to: newFile)

        LegacyMigration.run(oldSupportDirectory: oldDirectory, newConfigFile: newFile, legacyDefaults: nil, defaults: freshDefaults())

        #expect(try String(contentsOf: newFile, encoding: .utf8) == "neu")
    }

    @Test func fehlgeschlagenesKopierenWirdBeimNaechstenStartWiederholt() throws {
        let root = temporaryDirectory()
        let oldDirectory = root.appendingPathComponent("SideDeck")
        try FileManager.default.createDirectory(at: oldDirectory, withIntermediateDirectories: true)
        try Data("alt".utf8).write(to: oldDirectory.appendingPathComponent("deck.json"))
        // Ziel liegt unter einer Datei statt eines Ordners: Anlegen des Ordners schlägt fehl.
        let blocker = root.appendingPathComponent("blocker")
        try Data().write(to: blocker)
        let defaults = freshDefaults()

        LegacyMigration.run(oldSupportDirectory: oldDirectory, newConfigFile: blocker.appendingPathComponent("deck.json"), legacyDefaults: nil, defaults: defaults)
        #expect(!defaults.bool(forKey: LegacyMigration.migratedKey))

        let newFile = root.appendingPathComponent("WingDeck/deck.json")
        LegacyMigration.run(oldSupportDirectory: oldDirectory, newConfigFile: newFile, legacyDefaults: nil, defaults: defaults)
        #expect(defaults.bool(forKey: LegacyMigration.migratedKey))
        #expect(try String(contentsOf: newFile, encoding: .utf8) == "alt")
    }
}
