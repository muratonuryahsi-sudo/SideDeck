//
//  SettingsView.swift
//  WingDeck
//

import ServiceManagement
import SwiftUI

/// Einstellungen (⌘,): Allgemein, Display, Verbindungen.
struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings()
                .tabItem { Label("Allgemein", systemImage: "gearshape") }
            DisplaySettings()
                .tabItem { Label("Display", systemImage: "display") }
            ConnectionSettings()
                .tabItem { Label("Verbindungen", systemImage: "link") }
        }
        .frame(width: 480)
        .padding()
    }
}

private struct GeneralSettings: View {
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                Toggle("Bei Anmeldung starten", isOn: Binding(
                    get: { launchAtLogin },
                    set: { setLaunchAtLogin($0) }
                ))
                if SMAppService.mainApp.status == .requiresApproval {
                    Text("macOS wartet auf Freigabe: Systemeinstellungen → Allgemein → Anmeldeobjekte.")
                        .font(.callout).foregroundStyle(.orange)
                }
                if let error {
                    Text(error).font(.callout).foregroundStyle(.red)
                }
            }
            Section("Tastenkürzel (überall)") {
                ForEach(GlobalHotKeys.descriptions, id: \.0) { keys, meaning in
                    LabeledContent(meaning) {
                        Text(keys).font(.body.monospaced())
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}

private struct DisplaySettings: View {
    @Environment(DisplayManager.self) private var displays

    var body: some View {
        @Bindable var displays = displays
        Form {
            Picker("Display", selection: $displays.preferredName) {
                Text("Automatisch").tag(String?.none)
                ForEach(displays.displays) { display in
                    Text("\(display.name) (\(display.resolutionText))")
                        .tag(Optional(display.name))
                }
            }
            Toggle("Bildschirm füllen (randlos)", isOn: $displays.fillScreen)
            Toggle("Immer im Vordergrund", isOn: $displays.alwaysOnTop)
        }
        .formStyle(.grouped)
    }
}

private struct ConnectionSettings: View {
    @Environment(LightController.self) private var light
    @Environment(AccessibilityPermission.self) private var accessibility
    @State private var hasGoveeKey = GoveeKeychain.readKey() != nil

    private var bridgeInstalled: Bool {
        let settings = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude/settings.json")
        let text = (try? String(contentsOf: settings, encoding: .utf8)) ?? ""
        return text.contains("claude-statusline-bridge")
    }

    var body: some View {
        Form {
            Section("Govee") {
                status("API-Key im Schlüsselbund", ok: hasGoveeKey)
                if !hasGoveeKey {
                    Text(GoveeKeychain.setupCommand)
                        .font(.callout.monospaced())
                        .textSelection(.enabled)
                }
                if let device = light.device {
                    LabeledContent("Lampe", value: "\(device.name) (\(device.sku))")
                }
            }
            Section("Tastenkombinationen in Buttons") {
                status("Bedienungshilfen freigegeben", ok: accessibility.isTrusted)
                if !accessibility.isTrusted {
                    Button("Freigabe anfordern") { accessibility.openSettings() }
                }
            }
            Section("Claude") {
                status("Statusline-Bridge eingerichtet (nur Claude Code im Terminal)", ok: bridgeInstalled)
                Text("Die AI-Seite fragt Claude zusätzlich direkt ab; dafür einmal den Schlüsselbund-Zugriff erlauben.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { hasGoveeKey = GoveeKeychain.readKey() != nil }
    }

    private func status(_ title: String, ok: Bool) -> some View {
        Label(title, systemImage: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
            .foregroundStyle(ok ? .green : .orange)
    }
}
