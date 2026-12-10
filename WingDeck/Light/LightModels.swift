//
//  LightModels.swift
//  WingDeck
//
//  Reine Datentypen für die Light-Seite: Farben, beliebige JSON-Werte, Cloud-Geräte und Szenen.
//

import Foundation

/// sRGB-Farbe mit Kanälen 0…255, wie Govee sie erwartet.
nonisolated struct RGBColor: Equatable, Hashable, Sendable, Codable {
    var red: Int
    var green: Int
    var blue: Int

    init(red: Int, green: Int, blue: Int) {
        self.red = min(max(red, 0), 255)
        self.green = min(max(green, 0), 255)
        self.blue = min(max(blue, 0), 255)
    }

    /// Aus dem Govee-Integer 0xRRGGBB.
    init(packed: Int) {
        self.init(red: (packed >> 16) & 0xFF, green: (packed >> 8) & 0xFF, blue: packed & 0xFF)
    }

    var packed: Int { (red << 16) | (green << 8) | blue }

    static let white = RGBColor(red: 255, green: 255, blue: 255)

    /// Farbe aus Farbton 0…1 bei voller Sättigung und Helligkeit.
    init(hue: Double) {
        let h = (hue - floor(hue)) * 6
        let x = 1 - abs(h.truncatingRemainder(dividingBy: 2) - 1)
        let (r, g, b): (Double, Double, Double) = switch Int(h) {
        case 0: (1, x, 0)
        case 1: (x, 1, 0)
        case 2: (0, 1, x)
        case 3: (0, x, 1)
        case 4: (x, 0, 1)
        default: (1, 0, x)
        }
        self.init(red: Int((r * 255).rounded()), green: Int((g * 255).rounded()), blue: Int((b * 255).rounded()))
    }

    /// Linearer Verlauf mit `count` Farben inklusive Start und Ende.
    static func gradient(from start: RGBColor, to end: RGBColor, count: Int) -> [RGBColor] {
        guard count > 0 else { return [] }
        guard count > 1 else { return [start] }
        return (0..<count).map { index in
            let t = Double(index) / Double(count - 1)
            func mix(_ a: Int, _ b: Int) -> Int { Int((Double(a) + (Double(b) - Double(a)) * t).rounded()) }
            return RGBColor(red: mix(start.red, end.red), green: mix(start.green, end.green), blue: mix(start.blue, end.blue))
        }
    }

    /// Regenbogen über `count` Segmente, beginnend bei Rot.
    static func rainbow(count: Int) -> [RGBColor] {
        (0..<max(count, 0)).map { RGBColor(hue: Double($0) / Double(max(count, 1))) }
    }
}

/// Beliebiger JSON-Wert, z. B. der Wert einer Szene (`{"paramId":…,"id":…}`).
nonisolated enum JSONValue: Equatable, Hashable, Sendable, Codable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null }
        else if let value = try? container.decode(Bool.self) { self = .bool(value) }
        else if let value = try? container.decode(Int.self) { self = .int(value) }
        else if let value = try? container.decode(Double.self) { self = .double(value) }
        else if let value = try? container.decode(String.self) { self = .string(value) }
        else if let value = try? container.decode([JSONValue].self) { self = .array(value) }
        else { self = .object(try container.decode([String: JSONValue].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .double(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }

    /// Für `elementRange`/`range` in den Geräte-Fähigkeiten.
    subscript(key: String) -> JSONValue? {
        if case .object(let object) = self { return object[key] } else { return nil }
    }

    var intValue: Int? {
        switch self {
        case .int(let value): value
        case .double(let value): Int(value)
        default: nil
        }
    }

    var arrayValue: [JSONValue]? {
        if case .array(let array) = self { array } else { nil }
    }

    var stringValue: String? {
        if case .string(let string) = self { string } else { nil }
    }
}

nonisolated struct CloudCapability: Equatable, Sendable, Codable {
    let type: String
    let instance: String
    let parameters: JSONValue?
}

/// Ein Gerät aus der Govee-Cloud mit seinen Fähigkeiten.
nonisolated struct CloudDevice: Equatable, Sendable, Codable {
    let sku: String
    let device: String
    let deviceName: String?
    let capabilities: [CloudCapability]

    var name: String { deviceName ?? sku }

    func has(_ instance: String) -> Bool {
        capabilities.contains { $0.instance == instance }
    }

    func capability(_ instance: String) -> CloudCapability? {
        capabilities.first { $0.instance == instance }
    }

    /// Anzahl der Segmente aus `elementRange.max + 1` des Feldes `segment`.
    private func segmentCount(_ instance: String) -> Int {
        guard let fields = capability(instance)?.parameters?["fields"]?.arrayValue,
              let segment = fields.first(where: { $0["fieldName"]?.stringValue == "segment" }),
              let max = segment["elementRange"]?["max"]?.intValue else { return 0 }
        return max + 1
    }

    var colorSegmentCount: Int { segmentCount("segmentedColorRgb") }
    var brightnessSegmentCount: Int { segmentCount("segmentedBrightness") }

    var colorTemperatureRange: ClosedRange<Int>? {
        guard let range = capability("colorTemperatureK")?.parameters?["range"],
              let min = range["min"]?.intValue, let max = range["max"]?.intValue, min < max else { return nil }
        return min...max
    }
}

/// Segmente gleicher Farbe, die in einer Cloud-Anfrage gesetzt werden.
nonisolated struct SegmentGroup: Equatable, Sendable {
    let color: RGBColor
    let segments: [Int]

    /// Bündelt gleiche Farben (Reihenfolge des ersten Auftretens). Segmente in `base` werden
    /// übersprungen: Sie haben diese Farbe nach einem Ganzlampen-Farbbefehl schon.
    static func grouping(_ colors: [RGBColor], skipping base: RGBColor? = nil) -> [SegmentGroup] {
        var order: [RGBColor] = []
        var members: [RGBColor: [Int]] = [:]
        for (index, color) in colors.enumerated() where color != base {
            if members[color] == nil { order.append(color) }
            members[color, default: []].append(index)
        }
        return order.map { SegmentGroup(color: $0, segments: members[$0] ?? []) }
    }
}

nonisolated struct LightScene: Equatable, Hashable, Sendable, Codable, Identifiable {
    let name: String
    let value: JSONValue

    var id: String { name }
}

/// Eigene Lichteinstellung (Weißton + Helligkeit), lokal per LAN sofort anwendbar.
nonisolated struct LightPreset: Equatable, Hashable, Sendable, Codable, Identifiable {
    var name: String
    var kelvin: Int
    var brightness: Int

    var id: String { name }

    static let defaults: [LightPreset] = [
        LightPreset(name: "Chill", kelvin: 2700, brightness: 35),
        LightPreset(name: "Lesen", kelvin: 3500, brightness: 80),
        LightPreset(name: "Arbeiten", kelvin: 5000, brightness: 100),
    ]

    static func decodeList(_ data: Data?) -> [LightPreset] {
        guard let data, let list = try? JSONDecoder().decode([LightPreset].self, from: data) else { return defaults }
        return list
    }
}
