//
//  Navigation.swift
//  WingDeck
//
//  Seitenwechsel per Zwei-Finger-Wischen und globale Tastenkürzel.
//

import AppKit
import Carbon.HIToolbox

extension DeckPage {
    /// Gespeicherte Auswahl; DeckView liest denselben Schlüssel per @AppStorage.
    static let storageKey = "selectedPage"

    /// Seite 1…n aus der Leiste, z. B. für ⌃⌥⌘1.
    init?(number: Int) {
        let pages = Self.allCases
        guard number >= 1, number <= pages.count else { return nil }
        self = pages[pages.index(pages.startIndex, offsetBy: number - 1)]
    }

    /// Nachbarseite ohne Umlauf.
    func moved(by step: Int) -> DeckPage {
        let pages = Array(Self.allCases)
        guard let index = pages.firstIndex(of: self) else { return self }
        return pages[min(max(index + step, 0), pages.count - 1)]
    }

    static var current: DeckPage {
        get { UserDefaults.standard.string(forKey: storageKey).flatMap(DeckPage.init(rawValue:)) ?? .system }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: storageKey) }
    }
}

/// Erkennt eine horizontale Zwei-Finger-Wischgeste aus Scroll-Ereignissen.
/// Vertikales Scrollen (Listen) bleibt unberührt.
nonisolated struct SwipeDetector {
    var threshold: Double = 60
    private var dx = 0.0
    private var dy = 0.0
    private var fired = false

    init(threshold: Double = 60) { self.threshold = threshold }

    mutating func begin() {
        dx = 0; dy = 0; fired = false
    }

    /// Liefert +1 (nächste Seite) oder -1 (vorige), höchstens einmal pro Geste.
    mutating func add(dx deltaX: Double, dy deltaY: Double) -> Int? {
        guard !fired else { return nil }
        dx += deltaX
        dy += deltaY
        guard abs(dx) >= threshold, abs(dx) > 2 * abs(dy) else { return nil }
        fired = true
        // Finger nach links (negatives Delta bei natürlicher Scrollrichtung) = weiter.
        return dx < 0 ? 1 : -1
    }
}

extension SwipeDetector {
    /// Ein-Finger-Wischen (Ziehen) über die Seite: +1 nächste, -1 vorige Seite.
    /// Nur deutlich horizontale, ausreichend lange Bewegungen zählen.
    static func step(forDrag width: Double, height: Double, threshold: Double = 80) -> Int? {
        guard abs(width) >= threshold, abs(width) > 2 * abs(height) else { return nil }
        return width < 0 ? 1 : -1
    }
}

/// Lauscht auf Scroll-Ereignisse im Deck-Fenster und blättert die Seiten.
final class SwipePager {
    private var monitor: Any?
    private var detector = SwipeDetector()

    func install(on window: NSWindow) {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self, weak window] event in
            guard let self, event.window === window else { return event }
            self.handle(event)
            return event
        }
    }

    private func handle(_ event: NSEvent) {
        // Nur echte Gesten (Trackpad, Sidecar), keine Mausrad-Klicks.
        guard event.hasPreciseScrollingDeltas else { return }
        if event.phase == .began { detector.begin() }
        guard event.phase == .changed || event.phase == .began else { return }
        var dx = Double(event.scrollingDeltaX)
        if !event.isDirectionInvertedFromDevice { dx = -dx }
        if let step = detector.add(dx: dx, dy: Double(event.scrollingDeltaY)) {
            DeckPage.current = DeckPage.current.moved(by: step)
        }
    }
}

/// Globale Tastenkürzel über die Carbon-Hotkey-API (braucht keine Bedienungshilfen-Freigabe).
final class GlobalHotKeys {
    struct Shortcut {
        let keyCode: Int
        let title: String
        let action: () -> Void
    }

    static let modifierSymbols = "⌃⌥⌘"
    private static let modifiers = UInt32(controlKey | optionKey | cmdKey)

    private var refs: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    private var actions: [UInt32: () -> Void] = [:]

    func register(_ shortcuts: [Shortcut]) {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let hotKeys = Unmanaged<GlobalHotKeys>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { hotKeys.actions[id.id]?() }
            return noErr
        }, 1, &spec, context, &handler)

        for (index, shortcut) in shortcuts.enumerated() {
            let id = EventHotKeyID(signature: OSType(0x5744_4B59), id: UInt32(index + 1)) // 'WDKY'
            var ref: EventHotKeyRef?
            if RegisterEventHotKey(UInt32(shortcut.keyCode), Self.modifiers, id, GetApplicationEventTarget(), 0, &ref) == noErr,
               let ref {
                refs.append(ref)
                actions[id.id] = shortcut.action
            }
        }
    }

    /// Für die Anzeige in den Einstellungen.
    static let descriptions: [(String, String)] = [
        ("\(modifierSymbols)W", "Deck zeigen/verbergen"),
        ("\(modifierSymbols)→", "Auf nächsten Bildschirm"),
        ("\(modifierSymbols)1 … \(DeckPage.allCases.count)", "Seite wählen"),
        ("Zwei Finger wischen", "Vorige/nächste Seite"),
    ]
}
