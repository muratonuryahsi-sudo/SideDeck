//
//  LegacyMigration.swift
//  WingDeck
//
//  Einmalige Übernahme der Daten aus der Zeit, als die App noch "SideDeck" hieß.
//

import Foundation

enum LegacyMigration {
    static let legacyDefaultsDomain = "de.muratonuryahsi.SideDeck"
    static let migratedKey = "migratedFromSideDeck"
    static let defaultsKeys = ["preferredDisplayName", "fillScreen", "alwaysOnTop", "selectedPage"]

    /// Kopiert deck.json aus dem alten Support-Ordner und die Einstellungen aus der alten Defaults-Domain.
    /// Läuft nur einmal und überschreibt nichts, was unter dem neuen Namen schon existiert.
    static func run(
        oldSupportDirectory: URL = URL.applicationSupportDirectory.appendingPathComponent("SideDeck", isDirectory: true),
        newConfigFile: URL = DeckConfigStore.defaultFileURL,
        legacyDefaults: UserDefaults? = UserDefaults(suiteName: legacyDefaultsDomain),
        defaults: UserDefaults = .standard
    ) {
        guard !defaults.bool(forKey: migratedKey) else { return }

        let manager = FileManager.default
        let oldConfig = oldSupportDirectory.appendingPathComponent("deck.json")
        var configDone = true
        if manager.fileExists(atPath: oldConfig.path), !manager.fileExists(atPath: newConfigFile.path) {
            do {
                try manager.createDirectory(at: newConfigFile.deletingLastPathComponent(), withIntermediateDirectories: true)
                try manager.copyItem(at: oldConfig, to: newConfigFile)
            } catch {
                // Beim nächsten Start erneut versuchen.
                configDone = false
            }
        }

        if let legacyDefaults {
            for key in defaultsKeys where defaults.object(forKey: key) == nil {
                if let value = legacyDefaults.object(forKey: key) {
                    defaults.set(value, forKey: key)
                }
            }
        }

        if configDone {
            defaults.set(true, forKey: migratedKey)
        }
    }
}
