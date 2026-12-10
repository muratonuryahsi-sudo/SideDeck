//
//  Govee.swift
//  WingDeck
//
//  Steuerung von Govee-Leuchten über die lokale Govee-LAN-API (in der Govee-App "LAN Control" einschalten).
//  Protokoll: Scan per Multicast an 239.255.255.250:4001, Antworten kommen an Port 4002,
//  Befehle gehen per UDP an <IP>:4003.
//

import Foundation
import Darwin

/// Befehl aus dem `value` eines Buttons: `on`, `off`, `toggle`, `brightness:40`.
nonisolated enum GoveeCommand: Equatable, Sendable {
    case turn(on: Bool)
    case toggle
    /// Helligkeit 1…100.
    case brightness(Int)
    case color(RGBColor)
    /// Weißton in Kelvin (Govee-LAN akzeptiert 2000…9000).
    case colorTemperature(Int)

    init?(parsing text: String) {
        let normalized = text.trimmingCharacters(in: .whitespaces).lowercased()
        switch normalized {
        case "on": self = .turn(on: true)
        case "off": self = .turn(on: false)
        case "toggle": self = .toggle
        case _ where normalized.hasPrefix("color"):
            let hex = normalized.dropFirst("color".count).trimmingCharacters(in: CharacterSet(charactersIn: " :=#"))
            guard hex.count == 6, let packed = Int(hex, radix: 16) else { return nil }
            self = .color(RGBColor(packed: packed))
        case _ where normalized.hasPrefix("kelvin"):
            let number = normalized.dropFirst("kelvin".count).trimmingCharacters(in: CharacterSet(charactersIn: " :=k"))
            guard let value = Int(number) else { return nil }
            self = .colorTemperature(min(max(value, 2000), 9000))
        default:
            guard normalized.hasPrefix("brightness") else { return nil }
            let number = normalized.dropFirst("brightness".count)
                .trimmingCharacters(in: CharacterSet(charactersIn: " :=%"))
            guard let value = Int(number) else { return nil }
            self = .brightness(min(max(value, 1), 100))
        }
    }
}

nonisolated struct GoveeDevice: Equatable, Sendable, Codable {
    let id: String
    let ip: String
    let sku: String

    /// Wählt das Gerät zu einer Angabe (IP, Geräte-ID oder SKU, ohne Groß-/Kleinschreibung).
    /// Ohne Angabe nur, wenn genau ein Gerät gefunden wurde.
    static func select(_ selector: String?, from devices: [GoveeDevice]) -> GoveeDevice? {
        guard let selector = selector?.trimmingCharacters(in: .whitespaces), !selector.isEmpty else {
            return devices.count == 1 ? devices[0] : nil
        }
        return devices.first {
            $0.ip == selector
                || $0.id.caseInsensitiveCompare(selector) == .orderedSame
                || $0.sku.caseInsensitiveCompare(selector) == .orderedSame
        }
    }
}

nonisolated struct GoveeStatus: Equatable, Sendable {
    var isOn: Bool
    var brightness: Int
    /// Aktuelle RGB-Farbe; bei Weißlicht meist Schwarz, dann zählt `kelvin`.
    var color: RGBColor? = nil
    /// 0, wenn die Lampe im Farbmodus ist.
    var kelvin: Int = 0
}

/// JSON-Nachrichten der Govee-LAN-API.
nonisolated enum GoveeMessage {
    static var scan: Data { encode(cmd: "scan", data: ["account_topic": "reserve"]) }
    static var status: Data { encode(cmd: "devStatus", data: [:]) }
    static func turn(on: Bool) -> Data { encode(cmd: "turn", data: ["value": on ? 1 : 0]) }
    static func brightness(_ value: Int) -> Data { encode(cmd: "brightness", data: ["value": value]) }
    static func color(_ color: RGBColor) -> Data {
        encode(cmd: "colorwc", data: ["color": ["r": color.red, "g": color.green, "b": color.blue], "colorTemInKelvin": 0])
    }
    static func colorTemperature(_ kelvin: Int) -> Data {
        encode(cmd: "colorwc", data: ["color": ["r": 0, "g": 0, "b": 0], "colorTemInKelvin": kelvin])
    }

    static func parseScan(_ data: Data) -> GoveeDevice? {
        guard let payload = payload(of: data, cmd: "scan"),
              let ip = payload["ip"] as? String,
              let id = payload["device"] as? String,
              let sku = payload["sku"] as? String else { return nil }
        return GoveeDevice(id: id, ip: ip, sku: sku)
    }

    static func parseStatus(_ data: Data) -> GoveeStatus? {
        guard let payload = payload(of: data, cmd: "devStatus"),
              let onOff = payload["onOff"] as? Int else { return nil }
        var color: RGBColor?
        if let rgb = payload["color"] as? [String: Any],
           let r = rgb["r"] as? Int, let g = rgb["g"] as? Int, let b = rgb["b"] as? Int {
            color = RGBColor(red: r, green: g, blue: b)
        }
        return GoveeStatus(isOn: onOff == 1, brightness: payload["brightness"] as? Int ?? 0,
                           color: color, kelvin: payload["colorTemInKelvin"] as? Int ?? 0)
    }

    private static func encode(cmd: String, data: [String: Any]) -> Data {
        // Feste, gültige Struktur: Serialisierung kann nicht fehlschlagen.
        (try? JSONSerialization.data(withJSONObject: ["msg": ["cmd": cmd, "data": data]])) ?? Data()
    }

    private static func payload(of data: Data, cmd: String) -> [String: Any]? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let msg = object["msg"] as? [String: Any],
              msg["cmd"] as? String == cmd else { return nil }
        return msg["data"] as? [String: Any]
    }
}

// MARK: - Netzwerk

/// Spricht mit Govee-Geräten im lokalen Netz. Bekannte Geräte werden in den UserDefaults gemerkt,
/// damit nicht vor jedem Tastendruck gescannt werden muss; ändert sich die IP, wird neu gescannt.
actor GoveeLAN {
    static let shared = GoveeLAN()

    private static let multicastAddress = "239.255.255.250"
    private static let scanPort: UInt16 = 4001
    private static let responsePort: UInt16 = 4002
    private static let commandPort: UInt16 = 4003
    private static let cacheKey = "goveeDevices"

    private var devices: [GoveeDevice]

    init() {
        let data = UserDefaults.standard.data(forKey: Self.cacheKey)
        devices = data.flatMap { try? JSONDecoder().decode([GoveeDevice].self, from: $0) } ?? []
    }

    /// Führt den Befehl aus und prüft per Statusabfrage, ob die Lampe ihn übernommen hat.
    func run(_ command: GoveeCommand, device selector: String?) async throws {
        var refreshed = false
        if GoveeDevice.select(selector, from: devices) == nil {
            try await refreshDevices()
            refreshed = true
        }

        while true {
            guard let device = GoveeDevice.select(selector, from: devices) else {
                throw ActionError(message: Self.noDeviceMessage(selector: selector, devices: devices))
            }
            if try await execute(command, on: device) { return }
            // Keine Antwort: IP hat sich evtl. geändert. Einmal neu scannen und wiederholen.
            guard !refreshed else {
                throw ActionError(message: "\(device.sku) (\(device.ip)) antwortet nicht. LAN Control an, gleiches WLAN?")
            }
            try await refreshDevices()
            refreshed = true
        }
    }

    /// Aktueller Zustand für die Light-Seite. Scannt neu, wenn das Gerät nicht bekannt ist oder nicht antwortet.
    func status(device selector: String?) async throws -> GoveeStatus {
        for attempt in 0..<2 {
            if attempt == 1 || GoveeDevice.select(selector, from: devices) == nil {
                try await refreshDevices()
            }
            if let device = GoveeDevice.select(selector, from: devices),
               let status = try await Self.queryStatus(ip: device.ip) {
                return status
            }
        }
        throw ActionError(message: Self.noDeviceMessage(selector: selector, devices: devices))
    }

    /// `true`, wenn das Gerät geantwortet hat und den gewünschten Zustand meldet.
    private func execute(_ command: GoveeCommand, on device: GoveeDevice) async throws -> Bool {
        let target: (isOn: Bool?, brightness: Int?)
        switch command {
        case .turn(let on):
            try Self.send(GoveeMessage.turn(on: on), to: device.ip, port: Self.commandPort)
            target = (on, nil)
        case .toggle:
            guard let current = try await Self.queryStatus(ip: device.ip) else { return false }
            try Self.send(GoveeMessage.turn(on: !current.isOn), to: device.ip, port: Self.commandPort)
            target = (!current.isOn, nil)
        case .brightness(let value):
            try Self.send(GoveeMessage.brightness(value), to: device.ip, port: Self.commandPort)
            target = (nil, value)
        case .color(let color):
            // Farbe/Weißton werden nur auf Erreichbarkeit geprüft: die Lampe meldet sie leicht gerundet zurück.
            try Self.send(GoveeMessage.color(color), to: device.ip, port: Self.commandPort)
            target = (nil, nil)
        case .colorTemperature(let kelvin):
            try Self.send(GoveeMessage.colorTemperature(kelvin), to: device.ip, port: Self.commandPort)
            target = (nil, nil)
        }

        // Die Lampe übernimmt Befehle mit kurzer Verzögerung: bis zu dreimal nachfragen.
        for _ in 0..<3 {
            try await Task.sleep(for: .milliseconds(250))
            guard let status = try await Self.queryStatus(ip: device.ip) else { return false }
            let onMatches = target.isOn.map { $0 == status.isOn } ?? true
            let brightnessMatches = target.brightness.map { $0 == status.brightness } ?? true
            if onMatches && brightnessMatches { return true }
        }
        throw ActionError(message: "\(device.sku) hat den Befehl nicht übernommen")
    }

    private func refreshDevices() async throws {
        let responses = try await Self.exchange(
            GoveeMessage.scan, to: Self.multicastAddress, port: Self.scanPort,
            timeout: 2, multicast: true, collectAll: true
        )
        var found: [GoveeDevice] = []
        for (_, data) in responses {
            if let device = GoveeMessage.parseScan(data), !found.contains(where: { $0.id == device.id }) {
                found.append(device)
            }
        }
        devices = found
        UserDefaults.standard.set(try? JSONEncoder().encode(found), forKey: Self.cacheKey)
    }

    private static func noDeviceMessage(selector: String?, devices: [GoveeDevice]) -> String {
        if devices.isEmpty {
            return "Keine Govee-Lampe gefunden. LAN Control in der Govee-App an, gleiches WLAN?"
        }
        let list = devices.map { "\($0.sku) \($0.ip)" }.joined(separator: ", ")
        if selector == nil {
            return "Mehrere Govee-Geräte (\(list)): \"device\" im Button angeben"
        }
        return "Kein Govee-Gerät passt zu \"\(selector ?? "")\". Gefunden: \(list)"
    }

    // MARK: UDP

    private static func queryStatus(ip: String) async throws -> GoveeStatus? {
        let responses = try await exchange(GoveeMessage.status, to: ip, port: commandPort,
                                           timeout: 1, multicast: false, collectAll: false)
        return responses.lazy.compactMap { GoveeMessage.parseStatus($0.data) }.first
    }

    private static func send(_ payload: Data, to ip: String, port: UInt16) throws {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { throw socketError("socket") }
        defer { close(fd) }
        try sendDatagram(payload, on: fd, to: ip, port: port)
    }

    /// Sendet eine Nachricht und sammelt Antworten auf Port 4002 bis zum Timeout
    /// (bei `collectAll == false` nur bis zur ersten Antwort). Blockierende Socket-Arbeit läuft
    /// auf einer eigenen Queue, nicht im Swift-Concurrency-Pool.
    private static func exchange(
        _ payload: Data, to host: String, port: UInt16,
        timeout: TimeInterval, multicast: Bool, collectAll: Bool
    ) async throws -> [(ip: String, data: Data)] {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    continuation.resume(returning: try blockingExchange(
                        payload, to: host, port: port, timeout: timeout,
                        multicast: multicast, collectAll: collectAll
                    ))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func blockingExchange(
        _ payload: Data, to host: String, port: UInt16,
        timeout: TimeInterval, multicast: Bool, collectAll: Bool
    ) throws -> [(ip: String, data: Data)] {
        let receiver = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard receiver >= 0 else { throw socketError("socket") }
        defer { close(receiver) }

        var yes: Int32 = 1
        setsockopt(receiver, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(receiver, SOL_SOCKET, SO_REUSEPORT, &yes, socklen_t(MemoryLayout<Int32>.size))
        var local = sockaddr_in()
        local.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        local.sin_family = sa_family_t(AF_INET)
        local.sin_port = responsePort.bigEndian
        local.sin_addr.s_addr = INADDR_ANY
        let bound = withUnsafePointer(to: &local) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(receiver, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0 else { throw socketError("bind 4002") }

        var slice = timeval(tv_sec: 0, tv_usec: 200_000)
        setsockopt(receiver, SOL_SOCKET, SO_RCVTIMEO, &slice, socklen_t(MemoryLayout<timeval>.size))

        if multicast {
            var ttl: UInt8 = 2
            setsockopt(receiver, IPPROTO_IP, IP_MULTICAST_TTL, &ttl, socklen_t(MemoryLayout<UInt8>.size))
        }
        // Vom selben Socket senden, damit Antworten auf denselben Port zurückkommen.
        try sendDatagram(payload, on: receiver, to: host, port: port)

        var results: [(ip: String, data: Data)] = []
        let deadline = Date().addingTimeInterval(timeout)
        var buffer = [UInt8](repeating: 0, count: 4096)
        while Date() < deadline {
            var sender = sockaddr_in()
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let count = withUnsafeMutablePointer(to: &sender) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    recvfrom(receiver, &buffer, buffer.count, 0, $0, &length)
                }
            }
            guard count > 0 else { continue } // Zeitscheibe abgelaufen
            var text = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            inet_ntop(AF_INET, &sender.sin_addr, &text, socklen_t(INET_ADDRSTRLEN))
            let ip = String(decoding: text.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            results.append((ip, Data(buffer[0..<count])))
            if !collectAll { break }
        }
        return results
    }

    private static func sendDatagram(_ payload: Data, on fd: Int32, to host: String, port: UInt16) throws {
        var destination = sockaddr_in()
        destination.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        destination.sin_family = sa_family_t(AF_INET)
        destination.sin_port = port.bigEndian
        guard inet_pton(AF_INET, host, &destination.sin_addr) == 1 else {
            throw ActionError(message: "Ungültige IP: \(host)")
        }
        let sent = payload.withUnsafeBytes { bytes in
            withUnsafePointer(to: &destination) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    sendto(fd, bytes.baseAddress, bytes.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        guard sent >= 0 else {
            if errno == EHOSTUNREACH {
                // So meldet macOS eine fehlende Freigabe für das lokale Netzwerk.
                throw ActionError(message: "Kein Zugriff aufs lokale Netzwerk: Systemeinstellungen → Datenschutz & Sicherheit → Lokales Netzwerk → WingDeck einschalten")
            }
            throw socketError("sendto")
        }
    }

    private static func socketError(_ step: String) -> ActionError {
        ActionError(message: "Netzwerkfehler (\(step)): \(String(cString: strerror(errno)))")
    }
}
