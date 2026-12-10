//
//  LightPageView.swift
//  WingDeck
//
//  Light-Seite: Ein/Aus, Helligkeit, Weißton, Farbe, Segmentring und Szenen der Govee-Leuchte.
//

import SwiftUI

struct LightPageView: View {
    @Environment(LightController.self) private var light
    let orientation: Orientation

    @State private var search = ""
    @State private var showScenes = false
    @State private var isNaming = false
    @State private var newPresetName = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let error = light.error {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.callout)
                        .textSelection(.enabled)
                }

                powerCard
                presetCard

                if orientation == .portrait {
                    colorCard
                    if light.segmentCount > 0 { segmentCard }
                } else {
                    HStack(alignment: .top, spacing: 20) {
                        colorCard
                        if light.segmentCount > 0 { segmentCard }
                    }
                }

                if !light.hasKey {
                    keyHint
                } else if !light.scenes.isEmpty {
                    sceneCard
                }
            }
        }
        .task { await light.load() }
    }

    // MARK: - Ein/Aus, Helligkeit, Weißton

    private var powerCard: some View {
        @Bindable var light = light
        return Card {
            HStack(spacing: 16) {
                Button {
                    light.setPower(!light.isOn)
                } label: {
                    Image(systemName: light.isOn ? "lightbulb.max.fill" : "lightbulb.slash")
                        .font(.system(size: 34))
                        .frame(width: 84, height: 84)
                        .background(light.isOn ? Color.yellow.opacity(0.85) : Color.white.opacity(0.08),
                                    in: RoundedRectangle(cornerRadius: 20))
                        .foregroundStyle(light.isOn ? .black : .white)
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text(light.device?.name ?? "Govee")
                            .font(.title3.bold())
                        if light.isBusy || light.isLoading { ProgressView().controlSize(.small) }
                        Spacer()
                        Button { Task { await light.load() } } label: { Image(systemName: "arrow.clockwise") }
                            .buttonStyle(.plain)
                    }
                    LabeledSlider(symbol: "sun.max.fill", value: $light.brightness, range: 1...100,
                                  text: "\(Int(light.brightness)) %") { light.commitBrightness() }
                    LabeledSlider(symbol: "thermometer.medium", value: $light.kelvin, range: light.temperatureRange,
                                  text: "\(Int(light.kelvin)) K", track: warmColdGradient) { light.commitKelvin() }
                }
            }
        }
    }

    private var warmColdGradient: LinearGradient {
        LinearGradient(colors: [Color(red: 1, green: 0.6, blue: 0.25), .white, Color(red: 0.7, green: 0.85, blue: 1)],
                       startPoint: .leading, endPoint: .trailing)
    }

    // MARK: - Farbe

    private static let swatches: [RGBColor] = [
        RGBColor(packed: 0xFF0000), RGBColor(packed: 0xFF6A00), RGBColor(packed: 0xFFC800),
        RGBColor(packed: 0x00E05A), RGBColor(packed: 0x00D5FF), RGBColor(packed: 0x0050FF),
        RGBColor(packed: 0x8A2BE2), RGBColor(packed: 0xFF2D95), RGBColor(packed: 0xFFFFFF),
    ]

    private var colorTitle: String {
        guard light.hasSelection else { return "Farbe (ganze Lampe)" }
        var parts: [String] = []
        if light.centerSelected { parts.append("Mitte") }
        if !light.selectedSegments.isEmpty { parts.append("\(light.selectedSegments.count) Ring-Segment(e)") }
        return "Farbe für " + parts.joined(separator: " + ")
    }

    private var colorCard: some View {
        let colorBinding = Binding<Color>(
            get: { light.color.swiftUI },
            set: { light.pickColor(RGBColor($0)) }
        )
        return Card(title: colorTitle) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 5), spacing: 12) {
                ForEach(Self.swatches, id: \.self) { swatch in
                    Button { light.setColor(swatch) } label: {
                        Circle()
                            .fill(swatch.swiftUI)
                            .frame(height: 48)
                            .overlay(Circle().stroke(.white, lineWidth: swatch == light.color ? 3 : 0))
                    }
                    .buttonStyle(.plain)
                }
                ColorPicker("", selection: colorBinding, supportsOpacity: false)
                    .labelsHidden()
                    .frame(height: 48)
            }
        }
    }

    // MARK: - Segmente

    private var segmentCard: some View {
        @Bindable var light = light
        return Card(title: "Segmente") {
            VStack(spacing: 14) {
                SegmentRing(colors: light.segmentColors, centerColor: light.centerColor,
                            whiteMode: light.isWhiteMode, kelvin: light.kelvin,
                            selection: $light.selectedSegments, centerSelected: $light.centerSelected)
                    .frame(width: 240, height: 240)
                    .frame(maxWidth: .infinity)
                Text(light.isWhiteMode
                     ? "Weißmodus: nur die Mitte leuchtet. Farbe wählen schaltet den Ring wieder an."
                     : "Mitte oder Ring-Segmente antippen, dann Farbe wählen. Ohne Auswahl: ganze Lampe.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                HStack {
                    Button("Mitte") { light.centerSelected = true; light.selectedSegments = [] }
                    Button("Ring") { light.centerSelected = false; light.selectedSegments = Set(0..<light.segmentCount) }
                    Button("Keine") { light.centerSelected = false; light.selectedSegments = [] }
                    Spacer()
                    Button { light.applyRainbow() } label: { Label("Regenbogen", systemImage: "rainbow") }
                    Button { light.applyGradient() } label: { Label("Verlauf", systemImage: "circle.lefthalf.filled") }
                }
                .controlSize(.large)
            }
        }
    }

    // MARK: - Szenen

    // MARK: - Eigene Voreinstellungen

    private var presetCard: some View {
        Card(title: "Voreinstellungen") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12),
                                     count: orientation == .portrait ? 3 : 5), spacing: 12) {
                ForEach(light.presets) { preset in
                    PresetTile(preset: preset, isActive: light.activePreset == preset.name) {
                        light.applyPreset(preset)
                    }
                    .contextMenu {
                        Button("Mit aktuellem Licht überschreiben") { light.savePreset(named: preset.name) }
                        Button("Löschen", role: .destructive) { light.deletePreset(preset) }
                    }
                }
                Button {
                    newPresetName = ""
                    isNaming = true
                } label: {
                    Label("Aktuelles speichern", systemImage: "plus")
                        .font(.callout.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [5])))
                        .contentShape(RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
            }
        }
        .alert("Voreinstellung speichern", isPresented: $isNaming) {
            TextField("Name", text: $newPresetName)
            Button("Speichern") { light.savePreset(named: newPresetName) }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Speichert \(Int(light.kelvin)) K und \(Int(light.brightness)) %.")
        }
    }

    // MARK: - Szenen (eingeklappt)

    private var sceneCard: some View {
        Card {
            DisclosureGroup(isExpanded: $showScenes) {
            VStack(alignment: .leading, spacing: 12) {
                TextField("Suchen", text: $search)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.large)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10),
                                         count: orientation == .portrait ? 3 : 5), spacing: 10) {
                    ForEach(light.filteredScenes(matching: search)) { scene in
                        SceneTile(scene: scene,
                                  isActive: light.activeScene == scene.name,
                                  isFavorite: light.favorites.contains(scene.name),
                                  apply: { light.applyScene(scene) },
                                  toggleFavorite: { light.toggleFavorite(scene) })
                    }
                }
            }
            .padding(.top, 8)
            } label: {
                Text("Govee-Szenen (\(light.scenes.count))").font(.headline).foregroundStyle(.secondary)
            }
        }
    }

    private var keyHint: some View {
        Card(title: "Szenen und Segmente") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Dafür braucht WingDeck deinen Govee-API-Key im Schlüsselbund. Im Terminal ausführen und den Key einfügen:")
                Text(GoveeKeychain.setupCommand)
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
                Button("Erneut prüfen") { Task { await light.load() } }
            }
            .font(.callout)
        }
    }
}

// MARK: - Bausteine

private struct Card<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content

    init(title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                Text(title).font(.headline).foregroundStyle(.secondary)
            }
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 20))
    }
}

/// Slider, der erst beim Loslassen sendet, damit die Lampe nicht mit Befehlen geflutet wird.
private struct LabeledSlider: View {
    let symbol: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let text: String
    var track: LinearGradient? = nil
    let commit: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).frame(width: 22)
            Slider(value: $value, in: range) { editing in
                if !editing { commit() }
            }
            .background {
                if let track {
                    Capsule().fill(track).frame(height: 4).opacity(0.8)
                }
            }
            Text(text)
                .font(.callout.monospacedDigit())
                .frame(width: 64, alignment: .trailing)
        }
        .controlSize(.large)
    }
}

/// Ring aus Segmenten; Antippen wählt ein Segment an oder ab.
private struct SegmentRing: View {
    let colors: [RGBColor]
    let centerColor: RGBColor
    /// Im Weißmodus ist der Ring aus und die Mitte weiß.
    let whiteMode: Bool
    let kelvin: Double
    @Binding var selection: Set<Int>
    @Binding var centerSelected: Bool

    private var centerFill: Color {
        guard whiteMode else { return centerColor.swiftUI }
        let t = min(max((kelvin - 2200) / 4300, 0), 1)
        return Color(red: 1, green: 0.8 + 0.15 * t, blue: 0.55 + 0.45 * t)
    }

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let count = max(colors.count, 1)
            ZStack {
                Circle()
                    .fill(centerFill)
                    .overlay(Circle().stroke(.white, lineWidth: centerSelected ? 4 : 0))
                    .overlay(Text("Mitte").font(.caption.bold()).foregroundStyle(.black.opacity(0.55)))
                    .frame(width: size * 0.48, height: size * 0.48)
                    .contentShape(Circle())
                    .onTapGesture { centerSelected.toggle() }
                ForEach(colors.indices, id: \.self) { index in
                    let gap = 2.0
                    let start = Angle.degrees(Double(index) / Double(count) * 360 - 90 + gap)
                    let end = Angle.degrees(Double(index + 1) / Double(count) * 360 - 90 - gap)
                    SegmentShape(start: start, end: end, thickness: size * 0.2)
                        .fill(whiteMode ? Color.white.opacity(0.08) : colors[index].swiftUI)
                        .overlay(
                            SegmentShape(start: start, end: end, thickness: size * 0.2)
                                .stroke(.white, lineWidth: selection.contains(index) ? 4 : 0)
                        )
                        .contentShape(SegmentShape(start: start, end: end, thickness: size * 0.2))
                        .onTapGesture {
                            if selection.contains(index) { selection.remove(index) } else { selection.insert(index) }
                        }
                }
            }
            .frame(width: size, height: size)
        }
    }
}

private struct SegmentShape: Shape {
    let start: Angle
    let end: Angle
    let thickness: CGFloat

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let outer = min(rect.width, rect.height) / 2
        var path = Path()
        path.addArc(center: center, radius: outer, startAngle: start, endAngle: end, clockwise: false)
        path.addArc(center: center, radius: outer - thickness, startAngle: end, endAngle: start, clockwise: true)
        path.closeSubpath()
        return path
    }
}

private struct PresetTile: View {
    let preset: LightPreset
    let isActive: Bool
    let apply: () -> Void

    var body: some View {
        Button(action: apply) {
            VStack(alignment: .leading, spacing: 4) {
                Text(preset.name)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text("\(preset.kelvin) K · \(preset.brightness) %")
                    .font(.caption.monospacedDigit())
                    .opacity(0.7)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .background(Self.tint(preset.kelvin).opacity(isActive ? 0.9 : 0.25), in: RoundedRectangle(cornerRadius: 14))
            .foregroundStyle(isActive ? .black : .white)
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }

    /// Ungefähre Lichtfarbe zum Weißton: warm orange bis kühl bläulich.
    private static func tint(_ kelvin: Int) -> Color {
        let t = min(max(Double(kelvin - 2200) / 4300, 0), 1)
        return Color(red: 1 - 0.3 * t, green: 0.65 + 0.2 * t, blue: 0.3 + 0.7 * t)
    }
}

private struct SceneTile: View {
    let scene: LightScene
    let isActive: Bool
    let isFavorite: Bool
    let apply: () -> Void
    let toggleFavorite: () -> Void

    var body: some View {
        Button(action: apply) {
            HStack(spacing: 6) {
                Text(scene.name)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                Image(systemName: isFavorite ? "star.fill" : "star")
                    .foregroundStyle(isFavorite ? .yellow : .secondary)
                    .onTapGesture(perform: toggleFavorite)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(isActive ? Color.accentColor.opacity(0.6) : Color.white.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: 12))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Farbumrechnung

extension RGBColor {
    var swiftUI: Color {
        Color(red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255)
    }

    init(_ color: Color) {
        let resolved = NSColor(color).usingColorSpace(.sRGB) ?? .white
        self.init(red: Int((resolved.redComponent * 255).rounded()),
                  green: Int((resolved.greenComponent * 255).rounded()),
                  blue: Int((resolved.blueComponent * 255).rounded()))
    }
}
