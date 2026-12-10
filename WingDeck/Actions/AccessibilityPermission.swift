//
//  AccessibilityPermission.swift
//  WingDeck
//

import AppKit
import ApplicationServices
import Observation

/// Zustand der Bedienungshilfen-Freigabe, die für `keys`-Aktionen nötig ist.
/// Wird laufend geprüft, damit der Hinweis verschwindet, sobald Onur den Schalter umlegt.
@Observable
final class AccessibilityPermission {
    private(set) var isTrusted = AXIsProcessTrusted()

    @ObservationIgnored private var task: Task<Void, Never>?

    /// Direktlink zu Systemeinstellungen → Datenschutz & Sicherheit → Bedienungshilfen.
    private static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!

    func startMonitoring(interval: Duration = .seconds(2)) {
        guard task == nil else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let trusted = AXIsProcessTrusted()
                if trusted != self.isTrusted { self.isTrusted = trusted }
                try? await Task.sleep(for: interval)
            }
        }
    }

    /// Nur auf ausdrücklichen Tipp: Der Prompt trägt WingDeck in die Liste der Bedienungshilfen ein
    /// (Schalter noch aus); ohne ihn fehlt die App dort und müsste per „+“ hinzugefügt werden.
    func openSettings() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        isTrusted = AXIsProcessTrustedWithOptions(options)
        NSWorkspace.shared.open(Self.settingsURL)
    }

    /// Pfad der laufenden App, falls sie in der Liste fehlt und per „+“ hinzugefügt werden muss.
    var appPath: String { Bundle.main.bundlePath }

    func revealAppInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }
}
