//
//  DeckConfigTests.swift
//  SideDeckTests
//

import CoreGraphics
import Foundation
import Testing
@testable import SideDeck

struct DeckConfigCodingTests {
    @Test func dekodiertAlleAktionstypen() throws {
        let json = """
        {
          "version": 1,
          "buttons": [
            { "title": "Xcode", "symbol": "hammer", "color": "blue",
              "action": { "type": "app", "value": "com.apple.dt.Xcode" } },
            { "title": "HKA", "action": { "type": "open", "value": "~/HKA" } },
            { "title": "GitHub", "action": { "type": "url", "value": "https://github.com" } },
            { "title": "Licht an", "action": { "type": "shortcut", "value": "Licht an" } },
            { "title": "Aus", "action": { "type": "script", "value": "pmset displaysleepnow" } },
            { "title": "Shot", "action": { "type": "keys", "value": "cmd+shift+4" } }
          ]
        }
        """
        let config = try JSONDecoder().decode(DeckConfig.self, from: Data(json.utf8))
        #expect(config.buttons.map(\.action) == [
            .app("com.apple.dt.Xcode"), .open("~/HKA"), .url("https://github.com"),
            .shortcut("Licht an"), .script("pmset displaysleepnow"), .keys("cmd+shift+4"),
        ])
        #expect(config.buttons[0].symbol == "hammer")
        #expect(config.buttons[1].symbol == nil)
    }

    @Test func unbekannterTypWirftFehler() {
        let json = #"{ "version": 1, "buttons": [ { "title": "X", "action": { "type": "teleport", "value": "" } } ] }"#
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(DeckConfig.self, from: Data(json.utf8))
        }
    }

    @Test func standardConfigUeberlebtRundreise() throws {
        let data = try DeckConfig.encoder.encode(DeckConfig.default)
        let decoded = try JSONDecoder().decode(DeckConfig.self, from: data)
        #expect(decoded == DeckConfig.default)
        #expect(!DeckConfig.default.buttons.isEmpty)
    }
}

struct KeyComboTests {
    @Test func parstModifierUndTaste() throws {
        let combo = try #require(KeyCombo(parsing: "cmd+shift+4"))
        #expect(combo.keyCode == 21)
        #expect(combo.flags == [.maskCommand, .maskShift])
    }

    @Test func aliaseUndGrossschreibung() throws {
        let combo = try #require(KeyCombo(parsing: " Ctrl + Option + Space "))
        #expect(combo.keyCode == 49)
        #expect(combo.flags == [.maskControl, .maskAlternate])
        #expect(KeyCombo(parsing: "⌘+⇧+3")?.flags == [.maskCommand, .maskShift])
    }

    @Test func ungueltigeKombinationen() {
        #expect(KeyCombo(parsing: "") == nil)
        #expect(KeyCombo(parsing: "cmd+shift") == nil)        // keine Taste
        #expect(KeyCombo(parsing: "cmd+a+b") == nil)          // zwei Tasten
        #expect(KeyCombo(parsing: "hyper+a") == nil)          // unbekannter Modifier
    }

    @Test func funktionsUndPfeiltasten() {
        #expect(KeyCombo(parsing: "f5")?.keyCode == 96)
        #expect(KeyCombo(parsing: "cmd+left")?.keyCode == 123)
    }
}

@MainActor
struct DeckConfigStoreTests {
    private func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("SideDeckTests-\(UUID().uuidString)")
            .appendingPathComponent("deck.json")
    }

    @Test func fehlendeDateiSchreibtStandard() throws {
        let file = temporaryFile()
        let store = DeckConfigStore(fileURL: file)
        store.load()
        #expect(store.config == DeckConfig.default)
        #expect(store.error == nil)
        #expect(FileManager.default.fileExists(atPath: file.path))
    }

    @Test func kaputtesJSONBehaeltLetzteGueltigeConfig() throws {
        let file = temporaryFile()
        let store = DeckConfigStore(fileURL: file)
        store.load()

        try Data("{ kaputt".utf8).write(to: file)
        store.load()

        #expect(store.config == DeckConfig.default)
        #expect(store.error != nil)
    }

    @Test func gueltigeAenderungWirdUebernommen() throws {
        let file = temporaryFile()
        let store = DeckConfigStore(fileURL: file)
        store.load()

        let custom = DeckConfig(buttons: [DeckButton(title: "Nur einer", action: .url("https://example.com"))])
        try DeckConfig.encoder.encode(custom).write(to: file)
        store.load()

        #expect(store.config == custom)
        #expect(store.error == nil)
    }
}
