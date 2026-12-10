//
//  DeckView.swift
//  SideDeck
//

import SwiftUI

/// M0-Platzhalter: zeigt, auf welchem Bildschirm das Dashboard liegt, und wechselt
/// das Layout zwischen Hoch- und Querformat.
struct DeckView: View {
    @Environment(DisplayManager.self) private var displays

    var body: some View {
        GeometryReader { proxy in
            let orientation = Orientation(size: proxy.size)
            let columns = Array(
                repeating: GridItem(.flexible(), spacing: 16),
                count: orientation == .portrait ? 2 : 4
            )

            VStack(alignment: .leading, spacing: 24) {
                header(orientation: orientation)

                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(1...8, id: \.self) { index in
                        PlaceholderTile(title: "Button \(index)")
                    }
                }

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

/// Großer, fingertauglicher Platzhalter für spätere Deck-Buttons.
private struct PlaceholderTile: View {
    let title: String

    var body: some View {
        RoundedRectangle(cornerRadius: 18)
            .fill(.white.opacity(0.08))
            .overlay {
                Text(title)
                    .font(.title3.weight(.semibold))
            }
            .frame(minHeight: 110)
    }
}
