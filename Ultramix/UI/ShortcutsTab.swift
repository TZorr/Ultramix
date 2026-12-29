//
//  ShortcutsTab.swift
//  Ultramix
//
//  Settings › Shortcuts: every action with its keys, grouped by what it acts
//  on, and where they are changed - a click on a key, then the new one. One
//  key triggers one action: whatever had it before loses it, and is named.
//

import SwiftUI
import AppKit

struct ShortcutsTab: View {
    /// The key waiting to be replaced: an action's, or its free place (nil).
    private struct Recording: Equatable {
        var action: ShortcutAction
        var old: KeyCombo?
    }

    var store = ShortcutStore.shared
    @State private var recording: Recording?
    @State private var monitor: Any?
    @State private var note: String?
    @State private var query = ""

    /// What has no key of its own to change: the mouse, and keys that belong
    /// to one place.
    private static let fixed: [(String, String)] = [
        ("Settings", "⌘,"), ("Help", "⌘?"), ("Add a clip to the selection", "⇧-click"),
        ("Place a point without snapping", "⌘-click"), ("Delete one point or movement", "⌥-click"),
        ("Zoom around the pointer", "Mouse wheel"), ("Zoom in on a transition, and back", "Double-click"),
        ("Drag a clip to any beat", "⌘-drag"),
    ]

    private func found(_ title: String, keys: String, group: String) -> Bool {
        let text = "\(title) \(group) \(keys)".lowercased()
        return query.lowercased().split(separator: " ").allSatisfy { text.contains($0) }
    }

    var body: some View {
        let groups = ShortcutAction.groups.map { group in
            (title: group.title, actions: group.actions.filter {
                found($0.title, keys: store.map.keys($0).map(\.words).joined(separator: " "), group: group.title)
            })
        }.filter { !$0.actions.isEmpty }
        let fixed = Self.fixed.filter { found($0.0, keys: $0.1, group: "Fixed") }
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search", text: $query, prompt: Text("Search actions and keys"))
                    .textFieldStyle(.plain)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Show all shortcuts")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 7))
            .padding(.horizontal, 20)
            .padding(.top, 10)
            Form {
                if groups.isEmpty, fixed.isEmpty {
                    Text("No action or key matches “\(query)”.").foregroundStyle(.secondary)
                }
                ForEach(groups, id: \.title) { group in
                    Section(group.title) { ForEach(group.actions) { row($0) } }
                }
                if !fixed.isEmpty {
                    Section("Fixed") {
                        ForEach(fixed, id: \.0) { entry in
                            LabeledContent(entry.0) { Text(entry.1).foregroundStyle(.secondary) }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Text(note ?? "Click a key, then press the new one. ⌫ takes the key away, Esc leaves it. Keys without ⌘ work while the timeline has the focus.")
                    .font(.caption)
                    .foregroundStyle(note == nil ? Color.secondary : Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Reset All") {
                    end()
                    note = nil
                    store.resetAll()
                }
                .disabled(store.map.changed.isEmpty)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
        .onDisappear { end() }
    }

    private func row(_ action: ShortcutAction) -> some View {
        let keys = store.map.keys(action)
        return LabeledContent(action.title) {
            HStack(spacing: 5) {
                if store.map.isChanged(action) {
                    Button {
                        end()
                        note = nil
                        store.change { $0.reset(action) }
                    } label: { Image(systemName: "arrow.uturn.backward") }
                        .buttonStyle(.borderless)
                        .help(action.standard.isEmpty ? "Back to no key"
                              : "Back to " + action.standard.map(\.display).joined(separator: " and "))
                        .accessibilityLabel("Reset")
                }
                ForEach(keys, id: \.self) { key(action, $0) }
                if keys.count < ShortcutMap.slots { key(action, nil, first: keys.isEmpty) }
            }
        }
    }

    private func key(_ action: ShortcutAction, _ combo: KeyCombo?, first: Bool = false) -> some View {
        let waiting = recording == Recording(action: action, old: combo)
        return Button { waiting ? end() : begin(Recording(action: action, old: combo)) } label: {
            Text(waiting ? "Press a key…" : combo?.display ?? (first ? "–" : "+"))
                .foregroundStyle(waiting || combo != nil ? .primary : .tertiary)
                .frame(minWidth: combo == nil && !first && !waiting ? 12 : 40)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(waiting ? AnyShapeStyle(.tint.opacity(0.55)) : AnyShapeStyle(Color.primary.opacity(combo == nil ? 0.04 : 0.1)),
                            in: RoundedRectangle(cornerRadius: 5))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(combo == nil ? "Give it a key" : "Change this key")
        .accessibilityLabel("\(action.title): \(combo?.display ?? "add a key")")
    }

    /// Waits for the next key and gives it to the action.
    private func begin(_ wanted: Recording) {
        end()
        recording = wanted
        note = nil
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            take(event, wanted)
            return nil
        }
    }

    private func take(_ event: NSEvent, _ wanted: Recording) {
        guard !event.isARepeat, let combo = KeyCombo(event: event) else { return }
        defer { end() }
        if combo.key == "escape" { return }
        // ⌫ alone takes the key away - except where it is the key wanted.
        if combo == KeyCombo("delete"), wanted.action != .delete {
            if let old = wanted.old { store.change { $0.remove(old, from: wanted.action) } }
            return
        }
        if let refusal = store.map.refusal(combo, for: wanted.action) {
            note = refusal
            return
        }
        if let loser = store.change({ $0.assign(combo, to: wanted.action, replacing: wanted.old) }) {
            note = "\(combo.display) was a key of “\(loser.title)”, which has lost it."
        }
    }

    private func end() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = nil
    }
}
