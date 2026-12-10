//
//  DeckConfig.swift
//  SideDeck
//
//  Modell der Buttons auf der Actions-Seite, gespeichert als JSON.
//

import Foundation

/// Was ein Button auslöst. JSON-Form: `{ "type": "app", "value": "com.apple.dt.Xcode" }`.
nonisolated enum DeckAction: Equatable, Sendable, Codable {
    /// App öffnen: Bundle-ID, App-Name (in /Applications) oder Pfad zur .app.
    case app(String)
    /// Datei oder Ordner öffnen, `~` wird aufgelöst.
    case open(String)
    case url(String)
    /// Apple-Kurzbefehl über `shortcuts run`.
    case shortcut(String)
    /// Shell-Befehl über `zsh -lc`.
    case script(String)
    /// Tastenkombination wie `cmd+shift+4`, siehe `KeyCombo`.
    case keys(String)

    private enum CodingKeys: String, CodingKey { case type, value }
    private enum Kind: String, Codable { case app, open, url, shortcut, script, keys }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let value = try container.decode(String.self, forKey: .value)
        switch try container.decode(Kind.self, forKey: .type) {
        case .app: self = .app(value)
        case .open: self = .open(value)
        case .url: self = .url(value)
        case .shortcut: self = .shortcut(value)
        case .script: self = .script(value)
        case .keys: self = .keys(value)
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        let (kind, value): (Kind, String) = switch self {
        case .app(let v): (.app, v)
        case .open(let v): (.open, v)
        case .url(let v): (.url, v)
        case .shortcut(let v): (.shortcut, v)
        case .script(let v): (.script, v)
        case .keys(let v): (.keys, v)
        }
        try container.encode(kind, forKey: .type)
        try container.encode(value, forKey: .value)
    }
}

nonisolated struct DeckButton: Equatable, Sendable, Codable {
    var title: String
    /// SF-Symbol-Name, optional.
    var symbol: String?
    /// Farbname: blue, green, orange, red, purple, pink, teal, yellow, gray.
    var color: String?
    var action: DeckAction

    init(title: String, symbol: String? = nil, color: String? = nil, action: DeckAction) {
        self.title = title
        self.symbol = symbol
        self.color = color
        self.action = action
    }
}

nonisolated struct DeckConfig: Equatable, Sendable, Codable {
    var version: Int = 1
    var buttons: [DeckButton]

    /// `keys`-Aktionen brauchen die Bedienungshilfen-Freigabe.
    var needsAccessibility: Bool {
        buttons.contains { if case .keys = $0.action { true } else { false } }
    }

    static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        return encoder
    }

    /// Startbelegung für Onurs Setup; wird beim ersten Start als deck.json geschrieben.
    static let `default` = DeckConfig(buttons: [
        DeckButton(title: "Xcode", symbol: "hammer.fill", color: "blue", action: .app("com.apple.dt.Xcode")),
        DeckButton(title: "Claude", symbol: "sparkles", color: "orange", action: .app("Claude")),
        DeckButton(title: "Chrome", symbol: "globe", color: "green", action: .app("Google Chrome")),
        DeckButton(title: "Obsidian", symbol: "brain.head.profile", color: "purple", action: .app("Obsidian")),
        DeckButton(title: "Spotify", symbol: "music.note", color: "green", action: .app("Spotify")),
        DeckButton(title: "workspace", symbol: "folder.fill", color: "teal", action: .open("~/workspace")),
        DeckButton(title: "HKA", symbol: "graduationcap.fill", color: "teal", action: .open("~/HKA")),
        DeckButton(title: "GitHub", symbol: "chevron.left.forwardslash.chevron.right", color: "gray", action: .url("https://github.com")),
        DeckButton(title: "Licht an", symbol: "lightbulb.max.fill", color: "yellow", action: .shortcut("Licht an")),
        DeckButton(title: "Licht aus", symbol: "lightbulb.slash", color: "gray", action: .shortcut("Licht aus")),
        DeckButton(title: "Pomodoro", symbol: "timer", color: "red", action: .shortcut("Start Pomodoro")),
        DeckButton(title: "Bildschirme aus", symbol: "display", color: "gray", action: .script("pmset displaysleepnow")),
        DeckButton(title: "Screenshot", symbol: "camera.viewfinder", color: "pink", action: .keys("cmd+shift+4")),
    ])
}
