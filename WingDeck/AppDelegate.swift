//
//  AppDelegate.swift
//  WingDeck
//

import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Nicht aktivierendes Panel: Ein Tipp aufs Deck holt WingDeck nicht nach vorne, damit
/// Aktionen (vor allem Tastenkombinationen) bei der zuletzt benutzten App ankommen.
final class DeckWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Erstellt das Dashboard-Fenster selbst, weil SwiftUI-Szenen sich nicht gezielt auf einem Bildschirm platzieren lassen.
final class AppDelegate: NSObject, NSApplicationDelegate {
    let displayManager: DisplayManager
    let systemStats = SystemStatsProvider()
    let deckStore = DeckConfigStore()
    let accessibility = AccessibilityPermission()
    let light = LightController()
    let usage = UsageStore()
    private let actionRunner = ActionRunner()
    private var window: DeckWindow?
    private let swipePager = SwipePager()
    private let hotKeys = GlobalHotKeys()

    override init() {
        // Vor dem DisplayManager, der seine Einstellungen schon im init liest.
        LegacyMigration.run()
        displayManager = DisplayManager()
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let window = DeckWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        window.title = "WingDeck"
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.backgroundColor = .black

        let hostingView = NSHostingView(rootView: DeckView(runner: actionRunner)
                .environment(displayManager)
                .environment(systemStats)
                .environment(deckStore)
                .environment(accessibility)
                .environment(light)
                .environment(usage)
        )
        // Die Fenstergröße bestimmt der DisplayManager, nicht der SwiftUI-Inhalt.
        hostingView.sizingOptions = []
        window.contentView = hostingView

        self.window = window
        displayManager.attach(window)
        swipePager.install(on: window)
        registerHotKeys()
        systemStats.start()
        deckStore.load()
        deckStore.startWatching()
        // Unter Tests keine Abfragen (Schlüsselbund-Dialoge, gh/agy-Prozesse).
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            usage.start()
        }
        accessibility.startMonitoring()
    }

    /// Klick aufs Dock-Symbol holt das Dashboard zurück.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        window?.makeKeyAndOrderFront(nil)
        return true
    }

    // MARK: - Globale Tastenkürzel

    private func registerHotKeys() {
        var shortcuts: [GlobalHotKeys.Shortcut] = [
            .init(keyCode: kVK_ANSI_W, title: "Zeigen/Verbergen") { [weak self] in self?.toggleWindow() },
            .init(keyCode: kVK_RightArrow, title: "Nächster Bildschirm") { [weak self] in
                self?.displayManager.moveToNextDisplay()
                self?.showWindow()
            },
        ]
        let digits = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6]
        for (index, page) in DeckPage.allCases.enumerated() where index < digits.count {
            shortcuts.append(.init(keyCode: digits[index], title: page.rawValue) { [weak self] in
                DeckPage.current = page
                self?.showWindow()
            })
        }
        hotKeys.register(shortcuts)
    }

    private func toggleWindow() {
        guard let window else { return }
        if window.isVisible { window.orderOut(nil) } else { showWindow() }
    }

    private func showWindow() {
        guard let window, !window.isVisible else { return }
        displayManager.refresh()
        window.orderFrontRegardless()
    }
}
