//
//  GoveeCloud.swift
//  WingDeck
//
//  Govee-Cloud-API (openapi.api.govee.com). Nur für persönliche, nichtkommerzielle Nutzung erlaubt.
//  Der API-Key liegt ausschließlich im Keychain, nie im Repo oder in deck.json.
//

import Foundation
import Security

nonisolated enum GoveeKeychain {
    static let service = "de.muratonuryahsi.WingDeck.govee"
    static let account = "api-key"

    /// Befehl, mit dem Onur den Key selbst im Terminal ablegt (Eingabe bleibt unsichtbar).
    static let setupCommand = "security add-generic-password -U -s \(service) -a \(account) -w"

    static func readKey() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        let key = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return key.isEmpty ? nil : key
    }
}

actor GoveeCloud {
    static let shared = GoveeCloud()

    private static let baseURL = URL(string: "https://openapi.api.govee.com/router/api/v1/")!

    func devices() async throws -> [CloudDevice] {
        let data = try await checkedRequest("user/devices", body: nil)
        return try Self.parseDevices(data)
    }

    func scenes(for device: CloudDevice) async throws -> [LightScene] {
        let body = try JSONSerialization.data(withJSONObject: [
            "requestId": UUID().uuidString,
            "payload": ["sku": device.sku, "device": device.device],
        ])
        return try Self.parseScenes(try await checkedRequest("device/scenes", body: body))
    }

    func control(_ device: CloudDevice, type: String, instance: String, value: JSONValue) async throws {
        let body = try Self.controlBody(requestID: UUID().uuidString, sku: device.sku, device: device.device,
                                        type: type, instance: instance, value: value)
        // Bei Ratenbegrenzung (429) kurz warten und bis zu dreimal neu versuchen,
        // damit z. B. ein Regenbogen über 13 Segmente nicht halb gesetzt bleibt.
        for attempt in 0..<6 {
            let (data, status) = try await request("device/control", body: body)
            if Self.isRateLimited(status: status, data: data), attempt < 5 {
                // Zufälliger Anteil, damit parallele Anfragen nicht gleichzeitig erneut anklopfen.
                try await Task.sleep(for: .seconds(1.5 * Double(attempt + 1) + Double.random(in: 0...1.5)))
                continue
            }
            if data.isEmpty, status != 200 { throw Self.error(code: status, message: nil) }
            try Self.checkCode(data)
            return
        }
    }

    static func isRateLimited(status: Int, data: Data) -> Bool {
        struct Response: Decodable { let code: Int }
        return status == 429 || (try? JSONDecoder().decode(Response.self, from: data))?.code == 429
    }

    // MARK: - Reine Hilfsfunktionen (getestet)

    static func controlBody(requestID: String, sku: String, device: String,
                            type: String, instance: String, value: JSONValue) throws -> Data {
        struct Capability: Encodable { let type: String; let instance: String; let value: JSONValue }
        struct Payload: Encodable { let sku: String; let device: String; let capability: Capability }
        struct Body: Encodable { let requestId: String; let payload: Payload }
        return try JSONEncoder().encode(Body(
            requestId: requestID,
            payload: Payload(sku: sku, device: device, capability: Capability(type: type, instance: instance, value: value))
        ))
    }

    static func parseDevices(_ data: Data) throws -> [CloudDevice] {
        struct Response: Decodable { let code: Int; let message: String?; let data: [CloudDevice]? }
        let response = try JSONDecoder().decode(Response.self, from: data)
        guard response.code == 200 else { throw error(code: response.code, message: response.message) }
        return response.data ?? []
    }

    static func parseScenes(_ data: Data) throws -> [LightScene] {
        struct Option: Decodable { let name: String; let value: JSONValue }
        struct Parameters: Decodable { let options: [Option]? }
        struct Capability: Decodable { let instance: String; let parameters: Parameters? }
        struct Payload: Decodable { let capabilities: [Capability]? }
        struct Response: Decodable { let code: Int; let message: String?; let msg: String?; let payload: Payload? }
        let response = try JSONDecoder().decode(Response.self, from: data)
        guard response.code == 200 else { throw error(code: response.code, message: response.message ?? response.msg) }
        let options = response.payload?.capabilities?.first { $0.instance == "lightScene" }?.parameters?.options ?? []
        return options.map { LightScene(name: $0.name, value: $0.value) }
    }

    private static func checkCode(_ data: Data) throws {
        struct Response: Decodable { let code: Int; let message: String?; let msg: String? }
        let response = try JSONDecoder().decode(Response.self, from: data)
        guard response.code == 200 else { throw error(code: response.code, message: response.message ?? response.msg) }
    }

    private static func error(code: Int, message: String?) -> ActionError {
        switch code {
        case 401: ActionError(message: "Govee-API-Key ungültig. Neu ablegen: \(GoveeKeychain.setupCommand)")
        case 429: ActionError(message: "Govee-Cloud: zu viele Anfragen, kurz warten")
        default: ActionError(message: "Govee-Cloud \(code): \(message ?? "unbekannter Fehler")")
        }
    }

    // MARK: - HTTP

    private func checkedRequest(_ path: String, body: Data?) async throws -> Data {
        let (data, status) = try await request(path, body: body)
        if status != 200, data.isEmpty { throw Self.error(code: status, message: nil) }
        return data
    }

    private func request(_ path: String, body: Data?) async throws -> (Data, Int) {
        guard let key = GoveeKeychain.readKey() else {
            throw ActionError(message: "Kein Govee-API-Key im Keychain")
        }
        var request = URLRequest(url: Self.baseURL.appendingPathComponent(path))
        request.timeoutInterval = 30 // Segmentbefehle brauchen in der Govee-Cloud oft 7–12 s
        request.setValue(key, forHTTPHeaderField: "Govee-API-Key")
        if let body {
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}
