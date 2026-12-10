//
//  ActionRunner.swift
//  WingDeck
//

import AppKit
import ApplicationServices

nonisolated struct ActionError: LocalizedError, Sendable {
    let message: String
    var errorDescription: String? { message }
}

/// Führt Button-Aktionen aus. Fehler werden zurückgegeben, damit die UI sie am Button anzeigen kann.
final class ActionRunner {
    func run(_ action: DeckAction) async throws {
        switch action {
        case .app(let value):
            try await openApp(value)
        case .open(let path):
            let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw ActionError(message: "Nicht gefunden: \(path)")
            }
            guard NSWorkspace.shared.open(url) else {
                throw ActionError(message: "Konnte nicht geöffnet werden: \(path)")
            }
        case .url(let text):
            guard let url = URL(string: text), url.scheme != nil else {
                throw ActionError(message: "Ungültige URL: \(text)")
            }
            guard NSWorkspace.shared.open(url) else {
                throw ActionError(message: "Keine App für diese URL: \(text)")
            }
        case .shortcut(let name):
            try await Self.runProcess("/usr/bin/shortcuts", ["run", name])
        case .script(let command):
            try await Self.runProcess("/bin/zsh", ["-lc", command])
        case .keys(let text):
            try sendKeys(text)
        case .govee(let text, let device):
            guard let command = GoveeCommand(parsing: text) else {
                throw ActionError(message: "Ungültiger Govee-Befehl: \(text) (on, off, toggle, brightness:40)")
            }
            try await GoveeLAN.shared.run(command, device: device)
        }
    }

    // MARK: - Apps

    private func openApp(_ value: String) async throws {
        let workspace = NSWorkspace.shared
        let url: URL?
        if value.contains("/") {
            url = URL(fileURLWithPath: (value as NSString).expandingTildeInPath)
        } else if value.contains("."), let byBundle = workspace.urlForApplication(withBundleIdentifier: value) {
            url = byBundle
        } else {
            let name = value.hasSuffix(".app") ? value : "\(value).app"
            url = ["/Applications", "/System/Applications", "/System/Applications/Utilities"]
                .map { URL(fileURLWithPath: $0).appendingPathComponent(name) }
                .first { FileManager.default.fileExists(atPath: $0.path) }
        }
        guard let url else { throw ActionError(message: "App nicht gefunden: \(value)") }
        _ = try await workspace.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: - Prozesse

    /// Startet einen Prozess und wartet auf sein Ende; Exit-Code ≠ 0 wird mit stderr als Fehler gemeldet.
    nonisolated private static func runProcess(_ executable: String, _ arguments: [String]) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            let errorPipe = Pipe()
            process.standardError = errorPipe
            process.standardOutput = FileHandle.nullDevice
            process.terminationHandler = { finished in
                let stderr = String(decoding: errorPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if finished.terminationStatus == 0 {
                    continuation.resume()
                } else {
                    let detail = stderr.isEmpty ? "Exit-Code \(finished.terminationStatus)" : stderr
                    continuation.resume(throwing: ActionError(message: detail))
                }
            }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    // MARK: - Tastenkombinationen

    /// Sendet die Kombination an die App im Vordergrund. Das Deck-Fenster ist ein nicht aktivierendes
    /// Panel, daher bleibt die zuletzt benutzte App vorne. Braucht die Bedienungshilfen-Freigabe.
    private func sendKeys(_ text: String) throws {
        guard let combo = KeyCombo(parsing: text) else {
            throw ActionError(message: "Ungültige Tastenkombination: \(text)")
        }
        // Kein System-Dialog hier: Die Actions-Seite zeigt eine Anleitung mit Direktlink (AccessibilityPermission).
        guard AXIsProcessTrusted() else {
            throw ActionError(message: "Bedienungshilfen-Freigabe fehlt, siehe Hinweis oben")
        }
        let source = CGEventSource(stateID: .hidSystemState)
        for keyDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: combo.keyCode, keyDown: keyDown) else {
                throw ActionError(message: "Tastendruck konnte nicht erzeugt werden")
            }
            event.flags = combo.flags
            event.post(tap: .cghidEventTap)
        }
    }
}
