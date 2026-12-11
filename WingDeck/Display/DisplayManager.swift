//
//  DisplayManager.swift
//  WingDeck
//

import AppKit
import Observation
import os

/// Verwaltet die angeschlossenen Bildschirme und platziert das Dashboard-Fenster.
@Observable
final class DisplayManager {
    private enum Keys {
        static let preferredName = "preferredDisplayName"
        static let fillScreen = "fillScreen"
        static let alwaysOnTop = "alwaysOnTop"
    }

    private(set) var displays: [DisplayInfo] = []
    private(set) var current: DisplayInfo?
    /// Per Tastenkürzel verborgen: Neu-Platzieren (Bildschirmwechsel, Einstellungen) holt das Deck
    /// dann nicht ungefragt wieder nach vorne.
    var isHidden = false {
        didSet {
            guard isHidden != oldValue else { return }
            if isHidden { window?.orderOut(nil) } else { placeWindow() }
        }
    }

    /// Gewünschter Bildschirm, gemerkt über den Anzeigenamen.
    var preferredName: String? {
        didSet {
            defaults.set(preferredName, forKey: Keys.preferredName)
            placeWindow()
        }
    }

    /// Randloses Fenster, das den sichtbaren Bereich des Bildschirms ausfüllt.
    var fillScreen: Bool {
        didSet {
            defaults.set(fillScreen, forKey: Keys.fillScreen)
            placeWindow()
        }
    }

    /// Fenster bleibt über anderen Fenstern.
    var alwaysOnTop: Bool {
        didSet {
            defaults.set(alwaysOnTop, forKey: Keys.alwaysOnTop)
            placeWindow()
        }
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private weak var window: NSWindow?
    @ObservationIgnored private var screenObserver: NSObjectProtocol?
    @ObservationIgnored private let log = Logger(subsystem: "de.muratonuryahsi.WingDeck", category: "Display")

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        preferredName = defaults.string(forKey: Keys.preferredName)
        fillScreen = defaults.object(forKey: Keys.fillScreen) as? Bool ?? true
        alwaysOnTop = defaults.bool(forKey: Keys.alwaysOnTop)
    }

    /// Übernimmt das Fenster und reagiert ab jetzt auf Bildschirmänderungen (z. B. iPad getrennt).
    func attach(_ window: NSWindow) {
        self.window = window
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }

    /// Liest die Bildschirme neu ein und platziert das Fenster.
    func refresh() {
        displays = DisplaySelection.sorted(NSScreen.screens.compactMap { Self.info(for: $0) })
        log.info("Bildschirme: \(self.displays.map { "\($0.name) \($0.resolutionText)" }.joined(separator: ", "), privacy: .public)")
        placeWindow()
    }

    func moveToNextDisplay() {
        guard let next = DisplaySelection.next(after: current, in: displays) else { return }
        preferredName = next.name
    }

    // MARK: - Platzierung

    private func placeWindow() {
        guard let window else { return }
        guard let target = DisplaySelection.choose(preferredName: preferredName, from: displays),
              let screen = NSScreen.screens.first(where: { Self.displayID(of: $0) == target.id })
        else {
            // Kein Bildschirm verfügbar: ausblenden statt irgendwo hinzulegen.
            current = nil
            window.orderOut(nil)
            log.error("Kein Bildschirm für das Dashboard gefunden")
            return
        }

        current = target
        window.level = alwaysOnTop ? .floating : .normal

        // Den Panel-Typ (nicht aktivierend) beim Umschalten des Rahmens beibehalten.
        let panelMask = window.styleMask.intersection(.nonactivatingPanel)
        let frame: NSRect
        if fillScreen {
            window.styleMask = panelMask.union(.borderless)
            frame = screen.visibleFrame
        } else {
            window.styleMask = panelMask.union([.titled, .closable, .miniaturizable, .resizable])
            let area = screen.visibleFrame
            frame = area.insetBy(dx: area.width * 0.1, dy: area.height * 0.1)
        }
        window.setFrame(frame, display: true)
        if !isHidden { window.makeKeyAndOrderFront(nil) }
        log.info("Dashboard auf \(target.name, privacy: .public) \(NSStringFromRect(frame), privacy: .public)")
    }

    // MARK: - AppKit-Umrechnung

    private static func displayID(of screen: NSScreen) -> UInt32? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    private static func info(for screen: NSScreen) -> DisplayInfo? {
        guard let id = displayID(of: screen) else { return nil }
        return DisplayInfo(
            id: id,
            name: screen.localizedName,
            frame: screen.frame,
            visibleFrame: screen.visibleFrame,
            // Der primäre Bildschirm liegt im Ursprung des globalen Koordinatensystems.
            isMain: screen.frame.origin == .zero
        )
    }
}
