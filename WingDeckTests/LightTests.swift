//
//  LightTests.swift
//  WingDeckTests
//

import Foundation
import Testing
@testable import WingDeck

struct RGBColorTests {
    @Test func packtUndEntpacktInteger() {
        let orange = RGBColor(red: 255, green: 128, blue: 0)
        #expect(orange.packed == 0xFF8000)
        #expect(RGBColor(packed: 0xFF8000) == orange)
        #expect(RGBColor(packed: 0x1FFFFFF) == RGBColor(red: 255, green: 255, blue: 255)) // obere Bits ignoriert
    }

    @Test func gradientUeberSegmente() {
        let colors = RGBColor.gradient(from: RGBColor(red: 0, green: 0, blue: 0),
                                       to: RGBColor(red: 200, green: 100, blue: 0), count: 3)
        #expect(colors == [
            RGBColor(red: 0, green: 0, blue: 0),
            RGBColor(red: 100, green: 50, blue: 0),
            RGBColor(red: 200, green: 100, blue: 0),
        ])
        #expect(RGBColor.gradient(from: .white, to: .white, count: 1) == [.white])
        #expect(RGBColor.gradient(from: .white, to: .white, count: 0).isEmpty)
    }

    @Test func regenbogenHatGewuenschteLaenge() {
        let rainbow = RGBColor.rainbow(count: 13)
        #expect(rainbow.count == 13)
        #expect(rainbow.first == RGBColor(red: 255, green: 0, blue: 0))
    }
}

struct GoveeCloudRequestTests {
    private func object(_ data: Data) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func controlBodyFuerSegmentfarbe() throws {
        let body = try GoveeCloud.controlBody(
            requestID: "r1", sku: "H60A1", device: "AA:BB",
            type: "devices.capabilities.segment_color_setting", instance: "segmentedColorRgb",
            value: .object(["segment": .array([.int(0), .int(1)]), "rgb": .int(0xFF0000)])
        )
        let json = try object(body)
        #expect(json["requestId"] as? String == "r1")
        let payload = try #require(json["payload"] as? [String: Any])
        #expect(payload["sku"] as? String == "H60A1")
        #expect(payload["device"] as? String == "AA:BB")
        let capability = try #require(payload["capability"] as? [String: Any])
        #expect(capability["instance"] as? String == "segmentedColorRgb")
        let value = try #require(capability["value"] as? [String: Any])
        #expect(value["segment"] as? [Int] == [0, 1])
        #expect(value["rgb"] as? Int == 0xFF0000)
    }

    @Test func parstGeraeteMitFaehigkeiten() throws {
        let response = """
        {"code":200,"message":"success","data":[{"sku":"H60A1","device":"AA:BB","deviceName":"Ceiling Light","type":"devices.types.light",
          "capabilities":[
            {"type":"devices.capabilities.segment_color_setting","instance":"segmentedColorRgb",
             "parameters":{"dataType":"STRUCT","fields":[{"fieldName":"segment","elementRange":{"min":0,"max":12}},{"fieldName":"rgb"}]}},
            {"type":"devices.capabilities.color_setting","instance":"colorTemperatureK","parameters":{"dataType":"INTEGER","range":{"min":2200,"max":6500}}}
          ]}]}
        """
        let devices = try GoveeCloud.parseDevices(Data(response.utf8))
        let lamp = try #require(devices.first)
        #expect(lamp.sku == "H60A1")
        #expect(lamp.name == "Ceiling Light")
        #expect(lamp.colorSegmentCount == 13)
        #expect(lamp.colorTemperatureRange == 2200...6500)
        #expect(lamp.has("segmentedColorRgb"))
        #expect(!lamp.has("lightScene"))
    }

    @Test func parstSzenen() throws {
        let response = """
        {"requestId":"x","code":200,"payload":{"capabilities":[{"type":"devices.capabilities.dynamic_scene","instance":"lightScene",
          "parameters":{"dataType":"ENUM","options":[{"name":"Sunrise","value":{"paramId":17040,"id":10170}},{"name":"Fire","value":{"paramId":1,"id":2}}]}}]}}
        """
        let scenes = try GoveeCloud.parseScenes(Data(response.utf8))
        #expect(scenes.map(\.name) == ["Sunrise", "Fire"])
        #expect(scenes[0].value == .object(["paramId": .int(17040), "id": .int(10170)]))
    }

    @Test func erkenntRatenbegrenzung() {
        #expect(GoveeCloud.isRateLimited(status: 429, data: Data()))
        #expect(GoveeCloud.isRateLimited(status: 200, data: Data(#"{"code":429,"msg":"too many"}"#.utf8)))
        #expect(!GoveeCloud.isRateLimited(status: 200, data: Data(#"{"code":200}"#.utf8)))
    }

    @Test func fehlerAntwortWirdGemeldet() {
        let response = #"{"code":401,"message":"Unauthorized"}"#
        #expect(throws: ActionError.self) {
            try GoveeCloud.parseDevices(Data(response.utf8))
        }
    }
}

struct JSONValueTests {
    @Test func rundreise() throws {
        let value: JSONValue = .object(["a": .array([.int(1), .string("x"), .bool(true), .null, .double(1.5)])])
        let decoded = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(value))
        #expect(decoded == value)
    }
}

struct GoveeColorMessageTests {
    @Test func colorwcFuerFarbeUndWeisston() throws {
        let color = try JSONSerialization.jsonObject(with: GoveeMessage.color(RGBColor(red: 1, green: 2, blue: 3))) as? [String: Any]
        let colorData = try #require((color?["msg"] as? [String: Any])?["data"] as? [String: Any])
        #expect((colorData["color"] as? [String: Int]) == ["r": 1, "g": 2, "b": 3])
        #expect(colorData["colorTemInKelvin"] as? Int == 0)

        let white = try JSONSerialization.jsonObject(with: GoveeMessage.colorTemperature(4000)) as? [String: Any]
        let whiteData = try #require((white?["msg"] as? [String: Any])?["data"] as? [String: Any])
        #expect(whiteData["colorTemInKelvin"] as? Int == 4000)
    }
}

struct LightPresetTests {
    @Test func standardwerteOhneGespeicherteDaten() {
        #expect(LightPreset.decodeList(nil).map(\.name) == ["Chill", "Lesen", "Arbeiten"])
        #expect(LightPreset.decodeList(Data("kaputt".utf8)) == LightPreset.defaults)
    }

    @Test func speichernUndUeberschreiben() throws {
        let defaults = try #require(UserDefaults(suiteName: "wingdeck-test-\(UUID().uuidString)"))
        let light = LightController(defaults: defaults)
        light.kelvin = 3000
        light.brightness = 50
        light.savePreset(named: " Abend ")
        light.kelvin = 3200
        light.savePreset(named: "Abend")
        #expect(light.presets.last == LightPreset(name: "Abend", kelvin: 3200, brightness: 50))
        #expect(light.presets.filter { $0.name == "Abend" }.count == 1)

        let reloaded = LightController(defaults: defaults)
        #expect(reloaded.presets == light.presets)
        reloaded.deletePreset(LightPreset(name: "Abend", kelvin: 0, brightness: 0))
        #expect(!reloaded.presets.contains { $0.name == "Abend" })
    }
}

struct SegmentGroupTests {
    @Test func buendeltGleicheFarbenUndUeberspringtBasis() {
        let red = RGBColor(packed: 0xFF0000), green = RGBColor(packed: 0x00FF00), blue = RGBColor(packed: 0x0000FF)
        #expect(SegmentGroup.grouping([red, green, red, blue]) == [
            SegmentGroup(color: red, segments: [0, 2]),
            SegmentGroup(color: green, segments: [1]),
            SegmentGroup(color: blue, segments: [3]),
        ])
        #expect(SegmentGroup.grouping([red, green, red], skipping: red) == [SegmentGroup(color: green, segments: [1])])
        #expect(SegmentGroup.grouping([red, red], skipping: red).isEmpty)
    }
}
