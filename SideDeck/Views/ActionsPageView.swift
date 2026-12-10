//
//  ActionsPageView.swift
//  SideDeck
//

import SwiftUI

/// Actions-Seite: Button-Raster aus deck.json.
struct ActionsPageView: View {
    @Environment(DeckConfigStore.self) private var store
    let orientation: Orientation
    let runner: ActionRunner

    var body: some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: 16),
            count: orientation == .portrait ? 3 : 5
        )

        VStack(alignment: .leading, spacing: 16) {
            if let error = store.error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.callout)
            }

            ScrollView {
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(Array(store.config.buttons.enumerated()), id: \.offset) { _, button in
                        DeckButtonView(button: button, runner: runner)
                    }
                }
            }

            HStack {
                Button {
                    NSWorkspace.shared.open(store.fileURL)
                } label: {
                    Label("Edit deck.json", systemImage: "square.and.pencil")
                }
                Button {
                    store.load()
                } label: {
                    Label("Reload", systemImage: "arrow.clockwise")
                }
            }
            .controlSize(.large)
        }
    }
}

/// Ein Deck-Button mit kurzer Rückmeldung (grün = ok, rot = Fehler mit Meldung).
private struct DeckButtonView: View {
    let button: DeckButton
    let runner: ActionRunner

    private enum Feedback: Equatable { case none, running, success, failure(String) }
    @State private var feedback: Feedback = .none

    var body: some View {
        Button {
            Task { await trigger() }
        } label: {
            VStack(spacing: 10) {
                Image(systemName: button.symbol ?? "square.grid.2x2")
                    .font(.system(size: 34, weight: .semibold))
                    .frame(height: 40)
                Text(button.title)
                    .font(.headline)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                if case .failure(let message) = feedback {
                    Text(message)
                        .font(.caption2)
                        .lineLimit(3)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 130)
            .background(background, in: RoundedRectangle(cornerRadius: 18))
            .overlay {
                RoundedRectangle(cornerRadius: 18).strokeBorder(border, lineWidth: 3)
            }
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .disabled(feedback == .running)
        .animation(.easeOut(duration: 0.2), value: feedback)
    }

    private var tint: Color { Self.color(named: button.color) }

    private var background: Color {
        feedback == .running ? tint.opacity(0.45) : tint.opacity(0.22)
    }

    private var border: Color {
        switch feedback {
        case .success: .green
        case .failure: .red
        default: .clear
        }
    }

    private func trigger() async {
        feedback = .running
        do {
            try await runner.run(button.action)
            feedback = .success
            try? await Task.sleep(for: .seconds(0.8))
        } catch {
            feedback = .failure(error.localizedDescription)
            try? await Task.sleep(for: .seconds(4))
        }
        feedback = .none
    }

    private static func color(named name: String?) -> Color {
        switch name?.lowercased() {
        case "blue": .blue
        case "green": .green
        case "orange": .orange
        case "red": .red
        case "purple": .purple
        case "pink": .pink
        case "teal": .teal
        case "yellow": .yellow
        default: .gray
        }
    }
}
