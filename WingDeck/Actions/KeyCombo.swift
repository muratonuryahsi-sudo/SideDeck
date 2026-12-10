//
//  KeyCombo.swift
//  WingDeck
//

import CoreGraphics
import Foundation

/// Tastenkombination aus einem Text wie `cmd+shift+4`.
///
/// Tastennamen beziehen sich auf die physische Position im US-ANSI-Layout (virtuelle Keycodes).
/// Auf QWERTZ liegen deshalb `y` und `z` vertauscht; Ziffern, Pfeile, F-Tasten und Sondertasten passen.
nonisolated struct KeyCombo: Equatable, Sendable {
    let keyCode: CGKeyCode
    let flags: CGEventFlags

    init?(parsing text: String) {
        var flags: CGEventFlags = []
        var key: CGKeyCode?

        let parts = text.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        for part in parts where !part.isEmpty {
            if let modifier = Self.modifiers[part] {
                flags.insert(modifier)
            } else if let code = Self.keyCodes[part] {
                guard key == nil else { return nil } // nur eine Taste erlaubt
                key = code
            } else {
                return nil
            }
        }
        guard let key else { return nil }
        self.keyCode = key
        self.flags = flags
    }

    private static let modifiers: [String: CGEventFlags] = [
        "cmd": .maskCommand, "command": .maskCommand, "⌘": .maskCommand,
        "shift": .maskShift, "⇧": .maskShift,
        "ctrl": .maskControl, "control": .maskControl, "⌃": .maskControl,
        "alt": .maskAlternate, "option": .maskAlternate, "opt": .maskAlternate, "⌥": .maskAlternate,
        "fn": .maskSecondaryFn,
    ]

    private static let keyCodes: [String: CGKeyCode] = {
        var codes: [String: CGKeyCode] = [
            "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
            "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17,
            "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26,
            "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35,
            "return": 36, "enter": 36, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42,
            ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, "tab": 48, "space": 49, "`": 50,
            "delete": 51, "backspace": 51, "escape": 53, "esc": 53,
            "left": 123, "right": 124, "down": 125, "up": 126,
            "home": 115, "end": 119, "pageup": 116, "pagedown": 121, "forwarddelete": 117,
        ]
        let functionKeys: [CGKeyCode] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111]
        for (index, code) in functionKeys.enumerated() {
            codes["f\(index + 1)"] = code
        }
        return codes
    }()
}
