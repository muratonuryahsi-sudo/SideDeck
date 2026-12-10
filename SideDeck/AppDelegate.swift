//
//  AppDelegate.swift
//  SideDeck
//

import AppKit
import SwiftUI

/// Randloses Fenster, das trotzdem Tastatur- und Klickfokus bekommen darf.
final class DeckWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Erstellt das Dashboard-Fenster selbst, weil SwiftUI-Szenen sich nicht gezielt auf einem Bildschirm platzieren lassen.
final class AppDelegate: NSObject, NSApplicationDelegate {
    let displayManager = DisplayManager()
    let systemStats = SystemStatsProvider()
    private var window: DeckWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let window = DeckWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.title = "SideDeck"
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.backgroundColor = .black

        let hostingView = NSHostingView(rootView: DeckView()
                .environment(displayManager)
                .environment(systemStats)
        )
        // Die Fenstergröße bestimmt der DisplayManager, nicht der SwiftUI-Inhalt.
        hostingView.sizingOptions = []
        window.contentView = hostingView

        self.window = window
        displayManager.attach(window)
        systemStats.start()
    }

    /// Klick aufs Dock-Symbol holt das Dashboard zurück.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        window?.makeKeyAndOrderFront(nil)
        return true
    }
}
