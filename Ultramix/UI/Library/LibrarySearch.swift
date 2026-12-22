//
//  LibrarySearch.swift
//  Ultramix
//
//  What narrows the library's list, above the sources: the search and the
//  tempo range.
//

import SwiftUI

/// The search field: what is typed can be taken back with ✕ or Escape, and
/// while it is empty it shows the key that leads here.
struct LibrarySearchField: View {
    @Binding var search: String
    let focused: FocusState<Bool>.Binding
    /// Escape in an empty field: the keyboard goes back to the list.
    let leave: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)
            TextField("Search artist, title or folder", text: $search)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .focused(focused)
                .onExitCommand {
                    if search.isEmpty { leave() } else { search = "" }
                }
            if !search.isEmpty {
                Button { search = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear the search")
                .help("Clear the search (Escape)")
            } else if let key = ShortcutStore.shared.map.menuKey(.find) {
                Text(key.display)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color(nsColor: .textBackgroundColor).opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 9)
            .strokeBorder(Color.primary.opacity(focused.wrappedValue ? 0.55 : 0.22), lineWidth: focused.wrappedValue ? 1.5 : 1))
        // The whole field takes the click, not only its text.
        .contentShape(Rectangle())
        .onTapGesture { focused.wrappedValue = true }
    }
}

/// The bound being typed in, for ↑ and ↓. The panel around the fields has
/// those keys for its list and gets them first, even while a field has the
/// keyboard; it asks here whom they are meant for.
final class BPMBoundKeys {
    fileprivate var name: String?
    fileprivate var step: ((Int) -> Void)?

    /// False while no bound has the keyboard.
    func step(_ direction: Int) -> Bool {
        step?(direction)
        return step != nil
    }
}

/// The tempo range filter: on or off, its two bounds, whether half and
/// double tempos count, and the range centred on the selected track. In one
/// row where there is room for it; the sidebar at its narrowest has none,
/// and there the two buttons go below.
struct BPMRangeBar: View {
    @Binding var filter: BPMFilter
    /// The tempo of the one selected track; nil with none, several, or an
    /// unanalysed one.
    let selectedBPM: Double?
    let compact: Bool
    let keys: BPMBoundKeys

    var body: some View {
        if compact {
            VStack(spacing: 6) {
                range
                HStack(spacing: 6) {
                    octaves
                    around
                }
            }
        } else {
            HStack(spacing: 6) {
                range
                octaves.fixedSize()
                around.fixedSize()
            }
        }
    }

    /// Written in one go: a second write through the same binding may still
    /// start from the filter as it was before the first.
    private func change(_ edit: (inout BPMFilter) -> Void) {
        var changed = filter
        edit(&changed)
        changed.isOn = true
        filter = changed
    }

    private var range: some View {
        HStack(spacing: 5) {
            Toggle("BPM", isOn: $filter.isOn)
                .toggleStyle(.checkbox)
                .fontWeight(.semibold)
                .fixedSize()
                .help("Show only tracks in this tempo range. Unanalysed tracks are hidden while it is on.")
            Spacer(minLength: 0)
            BPMBound(name: "Lowest BPM", value: filter.lower, keys: keys) { value in
                change { $0.setLower(value) }
            }
            Text("–").foregroundStyle(.secondary)
            BPMBound(name: "Highest BPM", value: filter.upper, keys: keys) { value in
                change { $0.setUpper(value) }
            }
        }
        .foregroundStyle(filter.isOn ? .primary : .secondary)
        .padding(.leading, 9)
        .padding(.trailing, 4)
        .frame(height: 28)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.1)))
    }

    private var octaves: some View {
        // Switching the option on also switches the range on - otherwise the
        // button lights up and the list does not change.
        Button {
            if filter.includesOctaves { filter.includesOctaves = false } else { change { $0.includesOctaves = true } }
        } label: {
            Text("½× 2×").frame(maxWidth: compact ? .infinity : nil)
        }
        .buttonStyle(LibraryButtonStyle(isOn: filter.includesOctaves, height: 28))
        .accessibilityLabel("Include half and double tempo")
        .accessibilityAddTraits(filter.includesOctaves ? .isSelected : [])
        .help("Also list tracks at half or double a tempo in the range")
    }

    private var around: some View {
        Button {
            if let bpm = selectedBPM { change { $0.centre(on: bpm) } }
        } label: {
            Text("Around Selection").frame(maxWidth: compact ? .infinity : nil)
        }
        .buttonStyle(LibraryButtonStyle(height: 28))
        .disabled(selectedBPM == nil)
        .help("Set the range to ±\(Int(BPMFilter.aroundSpan)) BPM about the selected track's tempo")
    }
}

/// One bound of the range. Like BPMField, typing edits a draft; unlike it,
/// leaving the field applies the draft as well as Return does. A filter
/// changes what is listed and nothing else, so there is no Set to guard it.
/// ↑ and ↓ step it a whole BPM.
///
/// Changing a bound also switches the filter on: someone who steps the
/// range to 124 wants to see what is at 124.
private struct BPMBound: View {
    let name: String
    let value: Double
    let keys: BPMBoundKeys
    let onChange: (Double) -> Void

    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(name, text: $draft)
            .labelsHidden()
            .textFieldStyle(.plain)
            .monospacedDigit()
            .multilineTextAlignment(.center)
            // "126.30" whole.
            .frame(width: 50, height: 20)
            .background(RoundedRectangle(cornerRadius: 5).fill(Color(nsColor: .textBackgroundColor).opacity(0.7)))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(focused ? 0.55 : 0)))
            .focused($focused)
            .onSubmit(commit)
            .onExitCommand { draft = BPMFilter.format(value) }
            .accessibilityLabel(name)
            .help("\(name): type it, or ↑ ↓ for a whole BPM")
            .onAppear { draft = BPMFilter.format(value) }
            .onChange(of: value) {
                draft = BPMFilter.format(value)
                // The step kept there works from the value it was made with.
                if focused { keys.step = step }
            }
            .onChange(of: focused) { _, now in
                if now {
                    keys.name = name
                    keys.step = step
                } else {
                    // The other bound may have taken the keys already.
                    if keys.name == name { keys.step = nil }
                    commit()
                }
            }
    }

    private func step(_ direction: Int) {
        onChange(BPMFilter.stepped(BPMInput.parse(draft) ?? value, by: direction))
    }

    /// Text that is not a number puts the bound back; a draft equal to the
    /// bound is no change, so tabbing through does not switch the filter on.
    private func commit() {
        guard let parsed = BPMInput.parse(draft) else {
            draft = BPMFilter.format(value)
            return
        }
        draft = BPMFilter.format(parsed)
        guard BPMFilter.format(parsed) != BPMFilter.format(value) else { return }
        onChange(parsed)
    }
}
