//
//  SettingsView.swift
//  WingDeck
//

import SwiftUI

/// Einstellungen (⌘,): Zielbildschirm und Fenstermodus.
struct SettingsView: View {
    @Environment(DisplayManager.self) private var displays

    var body: some View {
        @Bindable var displays = displays

        Form {
            Picker("Display", selection: $displays.preferredName) {
                Text("Automatic").tag(String?.none)
                ForEach(displays.displays) { display in
                    Text("\(display.name) (\(display.resolutionText))")
                        .tag(Optional(display.name))
                }
            }
            Toggle("Fill screen (borderless)", isOn: $displays.fillScreen)
            Toggle("Always on top", isOn: $displays.alwaysOnTop)
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .padding()
    }
}
