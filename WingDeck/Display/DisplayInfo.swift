//
//  DisplayInfo.swift
//  WingDeck
//

import CoreGraphics

/// Ausrichtung eines Bildschirms bzw. einer Fläche.
nonisolated enum Orientation: String, Sendable {
    case portrait
    case landscape

    /// Hochformat, sobald die Höhe die Breite übersteigt.
    init(size: CGSize) {
        self = size.height > size.width ? .portrait : .landscape
    }
}

/// Beschreibt einen angeschlossenen Bildschirm, unabhängig von AppKit, damit die Auswahl-Logik testbar bleibt.
nonisolated struct DisplayInfo: Equatable, Identifiable, Sendable {
    /// `CGDirectDisplayID` des Bildschirms. Kann sich nach einem Neuanschluss ändern.
    let id: UInt32
    /// Anzeigename (z. B. "LG ULTRAGEAR" oder "Sidecar-Display"). Wird als Präferenz gespeichert.
    let name: String
    let frame: CGRect
    let visibleFrame: CGRect
    /// Primärer Bildschirm (mit Menüleiste beim Start).
    let isMain: Bool

    var orientation: Orientation { Orientation(size: frame.size) }

    var resolutionText: String { "\(Int(frame.width)) × \(Int(frame.height))" }
}

/// Reine Auswahl-Logik: welcher Bildschirm das Dashboard bekommt.
nonisolated enum DisplaySelection {
    /// Wählt den bevorzugten Bildschirm. Fehlt er (z. B. iPad getrennt), wird der erste
    /// Nebenbildschirm genommen, da das Dashboard dorthin gehört, sonst der Hauptbildschirm.
    static func choose(preferredName: String?, from displays: [DisplayInfo]) -> DisplayInfo? {
        if let preferredName, let match = displays.first(where: { $0.name == preferredName }) {
            return match
        }
        return displays.first(where: { !$0.isMain }) ?? displays.first
    }

    /// Nächster Bildschirm in der übergebenen Reihenfolge, mit Umlauf am Ende.
    static func next(after current: DisplayInfo?, in displays: [DisplayInfo]) -> DisplayInfo? {
        guard !displays.isEmpty else { return nil }
        guard let current, let index = displays.firstIndex(where: { $0.id == current.id }) else {
            return displays.first
        }
        return displays[(index + 1) % displays.count]
    }

    /// Stabile Reihenfolge von links nach rechts, bei gleicher x-Position von unten nach oben.
    static func sorted(_ displays: [DisplayInfo]) -> [DisplayInfo] {
        displays.sorted {
            $0.frame.minX != $1.frame.minX ? $0.frame.minX < $1.frame.minX : $0.frame.minY < $1.frame.minY
        }
    }
}
