//
//  DeckView.swift
//  SideDeck
//

import SwiftUI

/// Dashboard-Container: Kopfzeile mit aktuellem Bildschirm, System-Seite und Fenster-Steuerung.
struct DeckView: View {
    @Environment(DisplayManager.self) private var displays

    var body: some View {
        GeometryReader { proxy in
            let orientation = Orientation(size: proxy.size)

            VStack(alignment: .leading, spacing: 24) {
                header(orientation: orientation)

                SystemPageView(orientation: orientation)

                Spacer(minLength: 0)

                controls
            }
            .padding(24)
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        .background(.black)
        .foregroundStyle(.white)
    }

    private func header(orientation: Orientation) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("SideDeck")
                .font(.system(size: 34, weight: .bold, design: .rounded))
            if let current = displays.current {
                Text("\(current.name) · \(current.resolutionText) · \(orientation.rawValue)")
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var controls: some View {
        @Bindable var displays = displays
        return HStack(spacing: 16) {
            Button {
                displays.moveToNextDisplay()
            } label: {
                Label("Next Display", systemImage: "rectangle.portrait.and.arrow.right")
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
            }
            .controlSize(.large)

            Toggle("Fill", isOn: $displays.fillScreen)
            Toggle("On Top", isOn: $displays.alwaysOnTop)
        }
        .toggleStyle(.switch)
    }
}
