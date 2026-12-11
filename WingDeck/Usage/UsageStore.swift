//
//  UsageStore.swift
//  WingDeck
//
//  Lädt die Limits aller AI-Tools: lokale Dateien oft, Kommandozeilen-Abfragen seltener.
//

import Foundation
import Observation

@Observable
final class UsageStore {
    /// Ein Eintrag pro Quelle; Fehler stehen neben dem letzten gültigen Stand.
    struct Source: Identifiable {
        let id: String
        var usages: [ProviderUsage] = []
        var error: String?
        var fetchedAt: Date?
    }

    private(set) var sources: [Source] = [
        Source(id: "Claude"), Source(id: "Codex"), Source(id: "Copilot"), Source(id: "Antigravity"),
    ]
    private(set) var isRefreshing = false

    nonisolated static var claudeFile: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Application Support/WingDeck/claude-usage.json")
    }

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastSlowRefresh = Date.distantPast
    /// gh und agy fragen Server ab: höchstens alle 5 Minuten.
    private static let slowInterval: TimeInterval = 300

    func start() {
        guard timer == nil else { return }
        Task { await refresh(force: true) }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh(force: false) }
        }
    }

    func refresh(force: Bool) async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        async let claude = Self.capture { try await Self.loadClaude() }
        async let codex = Self.capture { try await Self.loadCodex() }
        let slow = force || Date().timeIntervalSince(lastSlowRefresh) >= Self.slowInterval
        if slow {
            lastSlowRefresh = Date()
            async let copilot = Self.capture { try await Self.loadCopilot() }
            async let antigravity = Self.capture { try await Self.loadAntigravity() }
            update("Copilot", with: await copilot)
            update("Antigravity", with: await antigravity)
        }
        update("Claude", with: await claude)
        update("Codex", with: await codex)
    }

    private func update(_ id: String, with result: Result<[ProviderUsage], Error>) {
        guard let index = sources.firstIndex(where: { $0.id == id }) else { return }
        switch result {
        case .success(let usages):
            sources[index].usages = usages
            sources[index].error = nil
            sources[index].fetchedAt = Date()
        case .failure(let error):
            sources[index].error = error.localizedDescription
        }
    }

    private nonisolated static func capture(_ work: @Sendable () async throws -> [ProviderUsage]) async -> Result<[ProviderUsage], Error> {
        do { return .success(try await work()) } catch { return .failure(error) }
    }

    // MARK: - Quellen

    private nonisolated static func loadClaude() async throws -> [ProviderUsage] {
        guard let data = try? Data(contentsOf: claudeFile) else {
            throw UsageError(message: "Noch keine Daten: Statusline-Bridge einrichten (scripts/claude-statusline-bridge.sh)")
        }
        return [try ClaudeUsage.parse(data)]
    }

    private nonisolated static func loadCodex() async throws -> [ProviderUsage] {
        let sessions = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex/sessions")
        // Neueste Sitzungen zuerst; ältere nur, falls die neueste noch keine Limits enthält.
        for file in try newestFiles(in: sessions, extension: "jsonl", limit: 5) {
            if let data = try? Data(contentsOf: file), let usage = CodexUsage.parse(log: data) {
                return [usage]
            }
        }
        throw UsageError(message: "Keine Codex-Sitzung mit Limits gefunden")
    }

    private nonisolated static func loadCopilot() async throws -> [ProviderUsage] {
        let output = try await CommandLine.run("gh", ["api", "/copilot_internal/user"])
        return [try CopilotUsage.parse(output)]
    }

    private nonisolated static func loadAntigravity() async throws -> [ProviderUsage] {
        let output = try await CommandLine.run("agy", ["usage", "--json"])
        return try AntigravityUsage.parse(output)
    }

    /// Neueste Dateien in einem Verzeichnisbaum nach Änderungsdatum.
    private nonisolated static func newestFiles(in directory: URL, extension ext: String, limit: Int) throws -> [URL] {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey]
        guard let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: keys) else {
            throw UsageError(message: "Codex-Ordner fehlt: \(directory.path)")
        }
        var files: [(URL, Date)] = []
        for case let url as URL in enumerator where url.pathExtension == ext {
            let values = try? url.resourceValues(forKeys: Set(keys))
            if values?.isRegularFile == true { files.append((url, values?.contentModificationDate ?? .distantPast)) }
        }
        return files.sorted { $0.1 > $1.1 }.prefix(limit).map(\.0)
    }
}

/// Startet Kommandozeilen-Tools. GUI-Apps erben keinen Shell-PATH, deshalb feste Suchpfade.
nonisolated enum CommandLine {
    private static let searchPaths = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"]

    static func run(_ tool: String, _ arguments: [String], timeout: TimeInterval = 30) async throws -> Data {
        guard let path = searchPaths.map({ "\($0)/\(tool)" }).first(where: FileManager.default.isExecutableFile) else {
            throw UsageError(message: "\(tool) nicht gefunden")
        }
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: path)
                process.arguments = arguments
                var environment = ProcessInfo.processInfo.environment
                environment["PATH"] = (searchPaths + ["/bin", "/usr/sbin", "/sbin"]).joined(separator: ":")
                process.environment = environment
                let output = Pipe(), errors = Pipe()
                process.standardOutput = output
                process.standardError = errors
                do {
                    try process.run()
                } catch {
                    continuation.resume(throwing: error)
                    return
                }
                let killer = DispatchWorkItem { if process.isRunning { process.terminate() } }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
                let data = output.fileHandleForReading.readDataToEndOfFile()
                let errorData = errors.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                killer.cancel()
                if process.terminationStatus == 0 {
                    continuation.resume(returning: data)
                } else {
                    let message = String(decoding: errorData, as: UTF8.self)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    continuation.resume(throwing: UsageError(
                        message: "\(tool) Fehler \(process.terminationStatus): \(message.prefix(160))"))
                }
            }
        }
    }
}
