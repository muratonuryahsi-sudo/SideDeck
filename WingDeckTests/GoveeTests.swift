//
//  GoveeTests.swift
//  WingDeckTests
//

import Foundation
import Testing
@testable import WingDeck

struct GoveeCommandTests {
    @Test func parstBefehle() {
        #expect(GoveeCommand(parsing: "on") == .turn(on: true))
        #expect(GoveeCommand(parsing: " OFF ") == .turn(on: false))
        #expect(GoveeCommand(parsing: "toggle") == .toggle)
        #expect(GoveeCommand(parsing: "brightness:40") == .brightness(40))
        #expect(GoveeCommand(parsing: "brightness 75%") == .brightness(75))
        #expect(GoveeCommand(parsing: "color:#FF8800") == .color(RGBColor(red: 255, green: 136, blue: 0)))
        #expect(GoveeCommand(parsing: "kelvin:2700") == .colorTemperature(2700))
        #expect(GoveeCommand(parsing: "kelvin:99999") == .colorTemperature(9000))
        #expect(GoveeCommand(parsing: "color:#XYZ") == nil)
    }

    @Test func helligkeitWirdBegrenzt() {
        #expect(GoveeCommand(parsing: "brightness:0") == .brightness(1))
        #expect(GoveeCommand(parsing: "brightness:250") == .brightness(100))
    }

    @Test func ungueltigeBefehle() {
        #expect(GoveeCommand(parsing: "") == nil)
        #expect(GoveeCommand(parsing: "dimmen") == nil)
        #expect(GoveeCommand(parsing: "brightness:viel") == nil)
    }
}

struct GoveeMessageTests {
    private func json(_ data: Data) throws -> [String: Any] {
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return try #require(object?["msg"] as? [String: Any])
    }

    @Test func turnUndBrightnessNachrichten() throws {
        let on = try json(GoveeMessage.turn(on: true))
        #expect(on["cmd"] as? String == "turn")
        #expect((on["data"] as? [String: Any])?["value"] as? Int == 1)

        let brightness = try json(GoveeMessage.brightness(55))
        #expect(brightness["cmd"] as? String == "brightness")
        #expect((brightness["data"] as? [String: Any])?["value"] as? Int == 55)

        #expect(try json(GoveeMessage.status)["cmd"] as? String == "devStatus")
        #expect(try json(GoveeMessage.scan)["cmd"] as? String == "scan")
    }

    @Test func parstScanAntwort() throws {
        // Echte Antwort der H60A1.
        let response = #"{"msg":{"cmd":"scan","data":{"ip":"192.168.2.92","device":"0F:28:D0:C9:07:15:4A:DA","sku":"H60A1","bleVersionHard":"1.02.00"}}}"#
        let device = try #require(GoveeMessage.parseScan(Data(response.utf8)))
        #expect(device == GoveeDevice(id: "0F:28:D0:C9:07:15:4A:DA", ip: "192.168.2.92", sku: "H60A1"))
    }

    @Test func parstStatusAntwort() throws {
        let response = #"{"msg":{"cmd":"devStatus","data":{"onOff":0,"brightness":42,"color":{"r":255,"g":0,"b":0},"colorTemInKelvin":0}}}"#
        let status = try #require(GoveeMessage.parseStatus(Data(response.utf8)))
        #expect(status == GoveeStatus(isOn: false, brightness: 42, color: RGBColor(red: 255, green: 0, blue: 0), kelvin: 0))
    }

    @Test func fremdeAntwortenWerdenIgnoriert() {
        #expect(GoveeMessage.parseScan(Data(#"{"msg":{"cmd":"devStatus","data":{}}}"#.utf8)) == nil)
        #expect(GoveeMessage.parseStatus(Data("kein json".utf8)) == nil)
    }
}

struct GoveeDeviceMatchTests {
    private let lamp = GoveeDevice(id: "0F:28:D0:C9:07:15:4A:DA", ip: "192.168.2.92", sku: "H60A1")
    private let strip = GoveeDevice(id: "AA:BB", ip: "192.168.2.50", sku: "H6159")

    @Test func ohneAngabeNurBeiGenauEinemGeraet() {
        #expect(GoveeDevice.select(nil, from: [lamp]) == lamp)
        #expect(GoveeDevice.select(nil, from: [lamp, strip]) == nil)
        #expect(GoveeDevice.select(nil, from: []) == nil)
    }

    @Test func passtAufIPIdOderSku() {
        #expect(GoveeDevice.select("192.168.2.50", from: [lamp, strip]) == strip)
        #expect(GoveeDevice.select("0f:28:d0:c9:07:15:4a:da", from: [lamp, strip]) == lamp)
        #expect(GoveeDevice.select("h6159", from: [lamp, strip]) == strip)
        #expect(GoveeDevice.select("H9999", from: [lamp, strip]) == nil)
    }
}

struct GoveeActionCodingTests {
    @Test func dekodiertGoveeMitUndOhneGeraet() throws {
        let json = """
        { "version": 1, "buttons": [
          { "title": "Licht an", "action": { "type": "govee", "value": "on" } },
          { "title": "Licht 50", "action": { "type": "govee", "value": "brightness:50", "device": "H60A1" } }
        ] }
        """
        let config = try JSONDecoder().decode(DeckConfig.self, from: Data(json.utf8))
        #expect(config.buttons[0].action == .govee("on", device: nil))
        #expect(config.buttons[1].action == .govee("brightness:50", device: "H60A1"))

        let roundTrip = try JSONDecoder().decode(DeckConfig.self, from: DeckConfig.encoder.encode(config))
        #expect(roundTrip == config)
    }
}
