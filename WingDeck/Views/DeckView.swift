//
//  DeckView.swift
//  WingDeck
//

import SwiftUI

/// Seiten des Dashboards, umschaltbar über die Leiste unten.
enum DeckPage: String, CaseIterable, Identifiable {
    case system = "System"
    case actions = "Actions"
    case light = "Light"
    case usage = "AI"

    var id: Self { self }

    var symbol: String {
        switch self {
        case .system: "gauge.with.dots.needle.67percent"
        case .actions: "square.grid.3x3.fill"
        case .light: "lightbulb.fill"
        case .usage: "sparkles"
        }
    }
}

/// Dashboard-Container: Kopfzeile mit Fenster-Steuerung, aktuelle Seite, Seitenleiste unten.
struct DeckView: View {
    @Environment(DisplayManager.self) private var displays
    @Environment(\.openSettings) private var openSettings
    let runner: ActionRunner

    @AppStorage("selectedPage") private var page: DeckPage = .system

    var body: some View {
        GeometryReader { proxy in
            let orientation = Orientation(size: proxy.size)

            VStack(alignment: .leading, spacing: 20) {
                header(orientation: orientation)

                Group {
                    switch page {
                    case .system: SystemPageView(orientation: orientation)
                    case .actions: ActionsPageView(orientation: orientation, runner: runner)
                    case .light: LightPageView(orientation: orientation)
                    case .usage: UsagePageView(orientation: orientation)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .contentShape(Rectangle())
                // Ein-Finger-Wischen blättert; Slider und Farbwähler fangen ihr Ziehen selbst ab.
                .gesture(DragGesture(minimumDistance: 30).onEnded { value in
                    if let step = SwipeDetector.step(forDrag: value.translation.width,
                                                     height: value.translation.height) {
                        withAnimation(.easeOut(duration: 0.2)) { page = page.moved(by: step) }
                    }
                })

                tabBar
            }
            .padding(24)
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        .background(.black)
        .foregroundStyle(.white)
    }

    private func header(orientation: Orientation) -> some View {
        @Bindable var displays = displays
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .center) {
                title(orientation: orientation)
                Spacer()
                controls(displays: $displays)
            }
            VStack(alignment: .leading, spacing: 12) {
                title(orientation: orientation)
                controls(displays: $displays)
            }
        }
    }

    private func title(orientation: Orientation) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("WingDeck")
                .font(.system(size: 30, weight: .bold, design: .rounded))
            if let current = displays.current {
                Text("\(current.name) · \(current.resolutionText) · \(orientation.rawValue)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func controls(displays: Bindable<DisplayManager>) -> some View {
        HStack(spacing: 16) {
            Button {
                displays.wrappedValue.moveToNextDisplay()
            } label: {
                Label("Next Display", systemImage: "rectangle.portrait.and.arrow.right")
            }
            Toggle("Fill", isOn: displays.fillScreen)
            Toggle("On Top", isOn: displays.alwaysOnTop)
            Button {
                // Das Deck ist ein nicht aktivierendes Panel: App erst nach vorne holen.
                NSApp.activate()
                openSettings()
            } label: {
                Label("Einstellungen", systemImage: "gearshape")
            }
        }
        .toggleStyle(.switch)
        .controlSize(.large)
    }

    /// Große Tabs, damit sie auf dem iPad per Finger gut treffbar sind.
    private var tabBar: some View {
        HStack(spacing: 12) {
            ForEach(DeckPage.allCases) { candidate in
                Button {
                    page = candidate
                } label: {
                    Label(candidate.rawValue, systemImage: candidate.symbol)
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(
                            candidate == page ? Color.white.opacity(0.18) : Color.white.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 14)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
            }
        }
    }
}
