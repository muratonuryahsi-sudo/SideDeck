//
//  LightController.swift
//  WingDeck
//

import Foundation
import Observation

/// Zustand und Befehle der Light-Seite. Schnelle Befehle (an/aus, Helligkeit, Farbe, Weißton) gehen
/// lokal über LAN, Szenen und Segmente über die Govee-Cloud.
///
/// Verhalten der H60A1 (an der Lampe geprüft):
/// - Weißton (Kelvin) schaltet in den Weißmodus: nur das Mittellicht leuchtet, der Ring ist aus.
/// - Ganzlampen-Farbe färbt Mittellicht und Ring.
/// - Segmentfarben färben nur den Ring; das Mittellicht behält die letzte Ganzlampen-Farbe.
/// Für eine eigene Mittelfarbe also erst die Ganzlampen-Farbe senden, dann den Ring neu setzen.
@Observable
final class LightController {
    private(set) var device: CloudDevice?
    private(set) var scenes: [LightScene] = []
    private(set) var hasKey = GoveeKeychain.readKey() != nil
    private(set) var isLoading = false
    private(set) var isBusy = false
    /// Letzter Fehler, wird nach einigen Sekunden wieder ausgeblendet.
    private(set) var error: String?
    private(set) var activeScene: String?

    var isOn = false
    var brightness: Double = 100
    var kelvin: Double = 4000
    var color = RGBColor.white

    /// Lokales Abbild der Ringfarben; die Lampe meldet sie nicht zurück.
    private(set) var segmentColors: [RGBColor] = []
    var selectedSegments: Set<Int> = []
    /// Farbe des Mittellichts im Farbmodus.
    private(set) var centerColor = RGBColor.white
    var centerSelected = false
    /// Weißmodus: Mittellicht weiß, Ring aus.
    private(set) var isWhiteMode = false

    var hasSelection: Bool { centerSelected || !selectedSegments.isEmpty }

    private(set) var favorites: Set<String>
    private(set) var presets: [LightPreset]
    private(set) var activePreset: String?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var errorTask: Task<Void, Never>?
    @ObservationIgnored private var pickTask: Task<Void, Never>?
    /// Laufende Segment-Anfragen. Ein neuer Befehl für die ganze Lampe bricht sie ab,
    /// damit verspätete Segmentfarben die neue Farbe nicht wieder überschreiben.
    @ObservationIgnored private var segmentTasks: [Task<Void, Never>] = []
    @ObservationIgnored private var busyCount = 0
    private static let favoritesKey = "lightFavoriteScenes"
    private static let presetsKey = "lightPresets"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        favorites = Set(defaults.stringArray(forKey: Self.favoritesKey) ?? [])
        presets = LightPreset.decodeList(defaults.data(forKey: Self.presetsKey))
    }

    var temperatureRange: ClosedRange<Double> {
        let range = device?.colorTemperatureRange ?? 2200...6500
        return Double(range.lowerBound)...Double(range.upperBound)
    }

    var segmentCount: Int { device?.colorSegmentCount ?? 0 }

    /// Favoriten zuerst, sonst alphabetisch wie von Govee geliefert.
    func filteredScenes(matching search: String) -> [LightScene] {
        let filtered = search.isEmpty ? scenes : scenes.filter { $0.name.localizedCaseInsensitiveContains(search) }
        return filtered.filter { favorites.contains($0.name) } + filtered.filter { !favorites.contains($0.name) }
    }

    // MARK: - Laden

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        // LAN zuerst: liefert den aktuellen Zustand ohne Internet.
        var gotStatus = false
        if let status = try? await GoveeLAN.shared.status(device: device?.device) {
            apply(status)
            gotStatus = true
        }

        hasKey = GoveeKeychain.readKey() != nil
        guard hasKey else { return }
        do {
            let lights = try await GoveeCloud.shared.devices().filter { $0.has("powerSwitch") }
            device = lights.first { $0.has("segmentedColorRgb") } ?? lights.first
            if let device {
                // Bei mehreren Lampen war der LAN-Abruf ohne Gerät mehrdeutig: jetzt gezielt nachholen.
                if !gotStatus, let status = try? await GoveeLAN.shared.status(device: device.device) {
                    apply(status)
                }
                if segmentColors.count != device.colorSegmentCount {
                    segmentColors = Array(repeating: centerColor, count: device.colorSegmentCount)
                }
                if device.has("lightScene") {
                    scenes = try await GoveeCloud.shared.scenes(for: device)
                }
            }
        } catch {
            show(error)
        }
    }

    private func apply(_ status: GoveeStatus) {
        isOn = status.isOn
        brightness = Double(max(status.brightness, 1))
        isWhiteMode = status.kelvin > 0
        if status.kelvin > 0 {
            kelvin = Double(status.kelvin)
        } else if let color = status.color {
            self.color = color
            centerColor = color
        }
    }

    // MARK: - Lokale Befehle

    func setPower(_ on: Bool) {
        activePreset = nil
        isOn = on
        activeScene = nil
        runLAN(.turn(on: on))
    }

    func commitBrightness() {
        activePreset = nil
        runLAN(.brightness(Int(brightness.rounded())))
    }

    func commitKelvin() {
        activePreset = nil
        activeScene = nil
        isWhiteMode = true
        runLAN(.colorTemperature(Int(kelvin.rounded())))
    }

    func setColor(_ newColor: RGBColor) {
        color = newColor
        activePreset = nil
        activeScene = nil
        guard hasSelection else {
            // Ganze Lampe: Mittellicht und Ring.
            centerColor = newColor
            segmentColors = Array(repeating: newColor, count: segmentCount)
            isWhiteMode = false
            runLAN(.color(newColor))
            return
        }
        for index in selectedSegments where index < segmentColors.count { segmentColors[index] = newColor }
        isWhiteMode = false
        guard let device else { return }
        if centerSelected {
            // Mitte: Ganzlampen-Farbe setzen, danach den Ring wiederherstellen.
            centerColor = newColor
            let ring = SegmentGroup.grouping(segmentColors, skipping: newColor)
            perform(segments: .replace) {
                try await GoveeLAN.shared.run(.color(newColor), device: device.device)
                try await Self.sendSegments(ring, to: device)
            }
        } else {
            let groups = [SegmentGroup(color: newColor, segments: selectedSegments.sorted())]
            perform(segments: .add) { try await Self.sendSegments(groups, to: device) }
        }
    }

    /// Für den Farbwähler, der beim Ziehen laufend Werte liefert: erst senden, wenn er kurz ruht.
    func pickColor(_ newColor: RGBColor) {
        color = newColor
        pickTask?.cancel()
        pickTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.setColor(newColor)
        }
    }

    // MARK: - Eigene Voreinstellungen

    func applyPreset(_ preset: LightPreset) {
        kelvin = Double(preset.kelvin)
        brightness = Double(preset.brightness)
        isOn = true
        activeScene = nil
        activePreset = preset.name
        isWhiteMode = true
        perform(segments: .cancel) { [device] in
            let selector = device?.device
            try await GoveeLAN.shared.run(.turn(on: true), device: selector)
            try await GoveeLAN.shared.run(.colorTemperature(preset.kelvin), device: selector)
            try await GoveeLAN.shared.run(.brightness(preset.brightness), device: selector)
        }
    }

    /// Speichert den aktuellen Weißton und die Helligkeit unter dem Namen (überschreibt gleichnamige).
    func savePreset(named rawName: String) {
        let name = rawName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        let preset = LightPreset(name: name, kelvin: Int(kelvin.rounded()), brightness: Int(brightness.rounded()))
        if let index = presets.firstIndex(where: { $0.name == name }) {
            presets[index] = preset
        } else {
            presets.append(preset)
        }
        activePreset = name
        storePresets()
    }

    func deletePreset(_ preset: LightPreset) {
        presets.removeAll { $0.name == preset.name }
        storePresets()
    }

    private func storePresets() {
        defaults.set(try? JSONEncoder().encode(presets), forKey: Self.presetsKey)
    }

    private func runLAN(_ command: GoveeCommand) {
        // Alles außer Helligkeit wirkt auf die ganze Lampe: ausstehende Segmentfarben verwerfen.
        let segments: SegmentWork = if case .brightness = command { .keep } else { .cancel }
        perform(segments: segments) { [device] in
            try await GoveeLAN.shared.run(command, device: device?.device)
        }
    }

    // MARK: - Cloud-Befehle

    func applyScene(_ scene: LightScene) {
        guard let device else { return }
        activeScene = scene.name
        isOn = true
        perform(segments: .cancel) {
            try await GoveeCloud.shared.control(device, type: "devices.capabilities.dynamic_scene",
                                                instance: "lightScene", value: scene.value)
        }
    }

    func toggleFavorite(_ scene: LightScene) {
        if favorites.contains(scene.name) { favorites.remove(scene.name) } else { favorites.insert(scene.name) }
        defaults.set(Array(favorites).sorted(), forKey: Self.favoritesKey)
    }

    func applyRainbow() {
        applyPerSegment(RGBColor.rainbow(count: segmentCount))
    }

    /// Verlauf von der aktuellen Farbe zu Weiß über alle Segmente.
    func applyGradient(to end: RGBColor = .white) {
        applyPerSegment(RGBColor.gradient(from: color, to: end, count: segmentCount))
    }

    private func applyPerSegment(_ colors: [RGBColor]) {
        guard colors.count == segmentCount, !colors.isEmpty, let device else { return }
        segmentColors = colors
        activeScene = nil
        activePreset = nil
        isWhiteMode = false
        // Gleiche Farben in einer Anfrage bündeln, um das Cloud-Limit zu schonen.
        let groups = SegmentGroup.grouping(colors)
        perform(segments: .replace) { try await Self.sendSegments(groups, to: device) }
    }

    /// Parallel, weil jede Segment-Anfrage in der Govee-Cloud 7–12 s dauert; abgelehnte (429)
    /// Anfragen wiederholt `GoveeCloud.control` selbst.
    private static func sendSegments(_ groups: [SegmentGroup], to device: CloudDevice) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            for segmentGroup in groups {
                let value: JSONValue = .object([
                    "segment": .array(segmentGroup.segments.map { .int($0) }),
                    "rgb": .int(segmentGroup.color.packed),
                ])
                group.addTask {
                    try await GoveeCloud.shared.control(device, type: "devices.capabilities.segment_color_setting",
                                                        instance: "segmentedColorRgb", value: value)
                }
            }
            try await group.waitForAll()
        }
    }

    // MARK: - Ausführung

    /// - Parameter segments: `.add` ist zusätzliche Segmentarbeit, `.replace` ersetzt alle laufende
    ///   Segmentarbeit, `.cancel` ist ein Befehl für die ganze Lampe und bricht Segmentarbeit ab.
    private func perform(segments: SegmentWork = .keep, _ work: @escaping @Sendable () async throws -> Void) {
        if segments == .replace || segments == .cancel {
            segmentTasks.forEach { $0.cancel() }
            segmentTasks.removeAll()
        }
        busyCount += 1
        isBusy = true
        let task = Task {
            defer {
                busyCount -= 1
                isBusy = busyCount > 0
            }
            do {
                try await work()
            } catch is CancellationError {
            } catch let error as URLError where error.code == .cancelled {
            } catch {
                show(error)
            }
        }
        if segments == .add || segments == .replace {
            segmentTasks.removeAll { $0.isCancelled }
            segmentTasks.append(task)
        }
    }

    private enum SegmentWork { case keep, add, replace, cancel }

    private func show(_ error: Error) {
        self.error = error.localizedDescription
        errorTask?.cancel()
        errorTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            self?.error = nil
        }
    }
}
