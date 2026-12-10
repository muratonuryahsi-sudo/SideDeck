//
//  DeckConfigStore.swift
//  WingDeck
//

import Foundation
import Observation

/// Lädt deck.json, legt beim ersten Start die Standardbelegung an und lädt bei Änderungen neu.
@Observable
final class DeckConfigStore {
    private(set) var config: DeckConfig = .default
    /// Fehlermeldung des letzten Ladeversuchs; die zuletzt gültige Config bleibt aktiv.
    private(set) var error: String?

    let fileURL: URL

    @ObservationIgnored private var directoryWatcher: DispatchSourceFileSystemObject?
    @ObservationIgnored private var fileWatcher: DispatchSourceFileSystemObject?

    static var defaultFileURL: URL {
        URL.applicationSupportDirectory
            .appendingPathComponent("WingDeck", isDirectory: true)
            .appendingPathComponent("deck.json")
    }

    init(fileURL: URL = DeckConfigStore.defaultFileURL) {
        self.fileURL = fileURL
    }

    func load() {
        let manager = FileManager.default
        do {
            if !manager.fileExists(atPath: fileURL.path) {
                try manager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try DeckConfig.encoder.encode(DeckConfig.default).write(to: fileURL, options: .atomic)
            }
            let data = try Data(contentsOf: fileURL)
            config = try JSONDecoder().decode(DeckConfig.self, from: data)
            error = nil
        } catch let decodingError as DecodingError {
            error = "deck.json: \(Self.describe(decodingError))"
        } catch {
            self.error = "deck.json: \(error.localizedDescription)"
        }
    }

    /// Beobachtet Ordner und Datei: Der Ordner meldet atomares Speichern (Datei wird ersetzt),
    /// die Datei meldet Änderungen in place. Nach jedem Ereignis wird die Datei neu beobachtet,
    /// weil sie beim Ersetzen eine neue Identität bekommt.
    func startWatching() {
        guard directoryWatcher == nil else { return }
        directoryWatcher = Self.watch(path: fileURL.deletingLastPathComponent().path, events: .write) { [weak self] in
            self?.fileDidChange()
        }
        watchFile()
    }

    private func fileDidChange() {
        load()
        watchFile()
    }

    private func watchFile() {
        fileWatcher?.cancel()
        fileWatcher = Self.watch(path: fileURL.path, events: [.write, .extend, .delete, .rename]) { [weak self] in
            self?.fileDidChange()
        }
    }

    private static func watch(
        path: String,
        events: DispatchSource.FileSystemEvent,
        handler: @escaping @MainActor () -> Void
    ) -> DispatchSourceFileSystemObject? {
        let descriptor = open(path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: events, queue: .main)
        source.setEventHandler { MainActor.assumeIsolated { handler() } }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        return source
    }

    private static func describe(_ error: DecodingError) -> String {
        switch error {
        case .dataCorrupted(let context):
            return "ungültiges JSON (\(context.debugDescription))"
        case .keyNotFound(let key, let context):
            return "Feld \"\(key.stringValue)\" fehlt bei \(path(context))"
        case .typeMismatch(_, let context), .valueNotFound(_, let context):
            return "falscher Wert bei \(path(context)): \(context.debugDescription)"
        @unknown default:
            return error.localizedDescription
        }
    }

    private static func path(_ context: DecodingError.Context) -> String {
        context.codingPath.map { $0.intValue.map { "[\($0)]" } ?? $0.stringValue }.joined(separator: ".")
    }
}
