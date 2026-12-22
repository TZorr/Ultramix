//
//  ShortcutStore.swift
//  Ultramix
//
//  The shortcuts as they are set on this Mac, for everything that asks: the
//  menu bar, which takes its key equivalents from here; the right-click menus,
//  which show them (`menuShortcut`); the timeline, for the keys it handles
//  itself; and Settings › Shortcuts, which changes them.
//

import AppKit
import Observation
import SwiftUI

@Observable
final class ShortcutStore {
    static let shared = ShortcutStore()
    static let storageKey = "shortcuts"

    private(set) var map: ShortcutMap

    init() {
        map = UserDefaults.standard.data(forKey: Self.storageKey)
            .flatMap { try? JSONDecoder().decode(ShortcutMap.self, from: $0) } ?? ShortcutMap()
    }

    func change<Result>(_ edit: (inout ShortcutMap) -> Result) -> Result {
        let result = edit(&map)
        if map.changed.isEmpty {
            UserDefaults.standard.removeObject(forKey: Self.storageKey)
        } else if let data = try? JSONEncoder().encode(map) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
        return result
    }

    func resetAll() { change { $0 = ShortcutMap() } }
}

extension KeyCombo {
    private static let named: [UInt16: String] = [
        49: "space", 36: "return", 76: "return", 51: "delete", 117: "delete", 48: "tab", 123: "left", 124: "right",
        125: "down", 126: "up", 115: "home", 119: "end", 116: "pageup", 121: "pagedown", 53: "escape",
    ]
    private static let firstFunctionKey = NSF1FunctionKey
    private static let functionKeys = NSF1FunctionKey...NSF20FunctionKey

    /// The combination a key event stands for; nil for a key without a
    /// character and without a name.
    init?(event: NSEvent) {
        let flags = event.modifierFlags
        func combo(_ key: String, shift: Bool) -> KeyCombo {
            KeyCombo(key, command: flags.contains(.command), shift: shift, option: flags.contains(.option),
                     control: flags.contains(.control))
        }
        if let name = Self.named[event.keyCode] {
            self = combo(name, shift: flags.contains(.shift))
            return
        }
        guard let first = event.charactersIgnoringModifiers?.first, let scalar = first.unicodeScalars.first else { return nil }
        if Self.functionKeys.contains(Int(scalar.value)) {
            self = combo("f\(Int(scalar.value) - Self.firstFunctionKey + 1)", shift: flags.contains(.shift))
            return
        }
        // A sign that only exists with ⇧ - "+", "?" - already says so.
        self = combo(String(first).lowercased(), shift: first.isLetter && flags.contains(.shift))
    }

    /// For a menu item; nil for a key that cannot be one.
    var keyboardShortcut: KeyboardShortcut? {
        let equivalents: [String: KeyEquivalent] = [
            "space": .space, "return": .return, "delete": .delete, "tab": .tab, "left": .leftArrow, "right": .rightArrow,
            "up": .upArrow, "down": .downArrow, "home": .home, "end": .end, "pageup": .pageUp, "pagedown": .pageDown,
        ]
        var equivalent = equivalents[key]
        if equivalent == nil, key.count > 1, key.hasPrefix("f"), let number = Int(key.dropFirst()),
           let scalar = UnicodeScalar(Self.firstFunctionKey + number - 1) {
            equivalent = KeyEquivalent(Character(scalar))
        }
        if equivalent == nil, key.count == 1, let character = key.first { equivalent = KeyEquivalent(character) }
        guard let equivalent else { return nil }
        var modifiers: EventModifiers = []
        if command { modifiers.insert(.command) }
        if shift { modifiers.insert(.shift) }
        if option { modifiers.insert(.option) }
        if control { modifiers.insert(.control) }
        return KeyboardShortcut(equivalent, modifiers: modifiers)
    }
}

extension View {
    /// The key of a menu bar item: the action's key with ⌘.
    func menuBarKey(_ action: ShortcutAction) -> some View {
        keyboardShortcut(ShortcutStore.shared.map.menuKey(action)?.keyboardShortcut)
    }

    /// Shows an action's key at the right of a right-click menu's item - if
    /// it has one, and if the key would do the same as the item.
    func menuShortcut(_ action: ShortcutAction, when applies: Bool = true) -> some View {
        keyboardShortcut(applies ? ShortcutStore.shared.map.keys(action).first?.keyboardShortcut : nil)
    }
}
