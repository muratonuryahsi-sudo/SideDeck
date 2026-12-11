//
//  WingDeckApp.swift
//  WingDeck
//
//  Created by Murat Onur Yahsi on 10.12.26.
//

import SwiftUI

@main
struct WingDeckApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        let displays = appDelegate.displayManager

        Settings {
            SettingsView()
                .environment(displays)
                .environment(appDelegate.light)
                .environment(appDelegate.accessibility)
        }
        .commands {
            CommandMenu("Display") {
                Button("Move to Next Display") { displays.moveToNextDisplay() }
                    .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                Divider()
                Toggle("Fill Screen", isOn: Binding(
                    get: { displays.fillScreen },
                    set: { displays.fillScreen = $0 }
                ))
                .keyboardShortcut("f", modifiers: [.command, .option])
                Toggle("Always on Top", isOn: Binding(
                    get: { displays.alwaysOnTop },
                    set: { displays.alwaysOnTop = $0 }
                ))
                .keyboardShortcut("t", modifiers: [.command, .option])
            }
        }
    }
}
