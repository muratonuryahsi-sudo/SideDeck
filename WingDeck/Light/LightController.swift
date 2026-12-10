//
//  LightController.swift
//  WingDeck
//

import Foundation
import Observation

/// Zustand und Befehle der Light-Seite. Schnelle Befehle (an/aus, Helligkeit, Farbe, Weißton) gehen
/// lokal über LAN, Szenen und Segmente über die Govee-Cloud.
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

    /// Lokales Abbild der Segmentfarben; die Lampe meldet sie nicht zurück.
    private(set) var segmentColors: [RGBColor] = []
    var selectedSegments: Set<Int> = []

    private(set) var favorites: Set<String>
    private(set) var presets: [LightPreset]
    private(set) var activePreset: String?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var errorTask: Task<Void, Never>?
    @ObservationIgnored private var pickTask: Task<Void, Never>?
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
                    segmentColors = Array(repeating: color, count: device.colorSegmentCount)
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
        if status.kelvin > 0 {
            kelvin = Double(status.kelvin)
        } else if let color = status.color {
            self.color = color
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
        runLAN(.colorTemperature(Int(kelvin.rounded())))
    }

    func setColor(_ newColor: RGBColor) {
        color = newColor
        activePreset = nil
        activeScene = nil
        if selectedSegments.isEmpty {
            segmentColors = Array(repeating: newColor, count: segmentCount)
            runLAN(.color(newColor))
        } else {
            colorSelectedSegments(newColor)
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
        perform { [device] in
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
        perform { [device] in
            try await GoveeLAN.shared.run(command, device: device?.device)
        }
    }

    // MARK: - Cloud-Befehle

    func applyScene(_ scene: LightScene) {
        guard let device else { return }
        activeScene = scene.name
        isOn = true
        perform {
            try await GoveeCloud.shared.control(device, type: "devices.capabilities.dynamic_scene",
                                                instance: "lightScene", value: scene.value)
        }
    }

    func toggleFavorite(_ scene: LightScene) {
        if favorites.contains(scene.name) { favorites.remove(scene.name) } else { favorites.insert(scene.name) }
        defaults.set(Array(favorites).sorted(), forKey: Self.favoritesKey)
    }

    private func colorSelectedSegments(_ newColor: RGBColor) {
        let segments = selectedSegments.sorted()
        for index in segments where index < segmentColors.count { segmentColors[index] = newColor }
        sendSegments([(newColor, segments)])
    }

    func applyRainbow() {
        applyPerSegment(RGBColor.rainbow(count: segmentCount))
    }

    /// Verlauf von der aktuellen Farbe zu Weiß über alle Segmente.
    func applyGradient(to end: RGBColor = .white) {
        applyPerSegment(RGBColor.gradient(from: color, to: end, count: segmentCount))
    }

    private func applyPerSegment(_ colors: [RGBColor]) {
        guard colors.count == segmentCount, !colors.isEmpty else { return }
        segmentColors = colors
        activeScene = nil
        // Gleiche Farben in einer Anfrage bündeln, um das Cloud-Limit zu schonen.
        var groups: [(RGBColor, [Int])] = []
        for (index, color) in colors.enumerated() {
            if let position = groups.firstIndex(where: { $0.0 == color }) {
                groups[position].1.append(index)
            } else {
                groups.append((color, [index]))
            }
        }
        sendSegments(groups)
    }

    private func sendSegments(_ groups: [(RGBColor, [Int])]) {
        guard let device else { return }
        perform {
            for (color, segments) in groups {
                let value: JSONValue = .object([
                    "segment": .array(segments.map { .int($0) }),
                    "rgb": .int(color.packed),
                ])
                try await GoveeCloud.shared.control(device, type: "devices.capabilities.segment_color_setting",
                                                    instance: "segmentedColorRgb", value: value)
            }
        }
    }

    // MARK: - Ausführung

    private func perform(_ work: @escaping @Sendable () async throws -> Void) {
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                try await work()
            } catch {
                show(error)
            }
        }
    }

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
