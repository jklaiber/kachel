import AppKit
import KachelCore
import SwiftUI

// What the settings pages are made of, so that it's clear at a glance what
// each thing is: what you can type in has an outlined box, what you choose
// from is a filled button with arrows, and plain text is only text.

/// A text field you can see is one: an outlined box, the text on the left, an
/// example in grey while it's empty. Applies on Return and when you leave it.
struct BoxedField: View {
    /// For VoiceOver; what's on screen is the label next to it.
    var title: String
    @Binding var text: String
    var prompt = ""
    /// A command: fixed-width letters, and as many lines as it needs.
    var command = false
    /// Start typing here right away.
    var autofocus = false
    /// Only Return applies it: for adding something, where leaving isn't a yes.
    var onlyOnReturn = false
    var commit: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        TextField(title, text: $text, axis: command ? .vertical : .horizontal)
            .labelsHidden()
            .textFieldStyle(.plain)
            .multilineTextAlignment(.leading)
            .lineLimit(command ? 1...8 : 1...1)
            .font(command ? .system(.callout, design: .monospaced) : .body)
            .autocorrectionDisabled()
            .focused($focused)
            .background(alignment: .topLeading) {
                if text.isEmpty {
                    Text(prompt).lineLimit(1).foregroundStyle(Color.primary.opacity(0.42))
                        .font(command ? .system(.callout, design: .monospaced) : .body)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 6)
                .strokeBorder(focused ? Color.accentColor : Color.primary.opacity(0.28), lineWidth: focused ? 2 : 1))
            .contentShape(Rectangle())
            .onTapGesture { focused = true }     // the box's edge counts too
            .onSubmit(commit)
            .onChange(of: focused) { _, isFocused in if !isFocused, !onlyOnReturn { commit() } }
            .onChange(of: text) { old, new in
                // A command pasted with a line break at its end or in it: one line.
                // One that has several lines already (in config.yaml) keeps them.
                if focused, command, let line = Self.oneLine(old: old, new: new) { text = line }
            }
            .onAppear { if autofocus { focused = true } }
            .onDisappear { if !onlyOnReturn { commit() } }
    }

    /// `new` on one line, if line breaks were just added to a one-line text.
    static func oneLine(old: String, new: String) -> String? {
        guard !old.contains(where: \.isNewline), new.contains(where: \.isNewline) else { return nil }
        return new.split(whereSeparator: \.isNewline).map(String.init).joined(separator: " ")
    }
}

/// A setting you type: its name (and a line about it) on the left, the box on
/// the right. A command has the whole width under its name instead.
struct FieldRow: View {
    static let width: CGFloat = 300
    var title: String
    var detail: String?
    @Binding var text: String
    var prompt = ""
    var command = false
    var autofocus = false
    var commit: () -> Void

    init(_ title: String, _ detail: String? = nil, text: Binding<String>, prompt: String = "", command: Bool = false,
         autofocus: Bool = false, commit: @escaping () -> Void) {
        self.title = title; self.detail = detail; _text = text; self.prompt = prompt
        self.command = command; self.autofocus = autofocus; self.commit = commit
    }

    var body: some View {
        if command {
            VStack(alignment: .leading, spacing: 6) {
                label
                field
            }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                label
                Spacer(minLength: 0)
                field.frame(width: Self.width)
            }
        }
    }

    private var label: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            if let detail {
                Text(detail).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var field: some View {
        BoxedField(title: title, text: $text, prompt: prompt, command: command, autofocus: autofocus, commit: commit)
    }
}

/// A setting you choose from a menu: like a Picker in a form, but the menu is
/// a filled button.
struct Choice<Value: Hashable, Options: View, Title: View>: View {
    @Binding var selection: Value
    var options: Options
    var title: Title

    init(selection: Binding<Value>, @ViewBuilder content: () -> Options, @ViewBuilder label: () -> Title) {
        _selection = selection; options = content(); title = label()
    }

    var body: some View {
        LabeledContent {
            Picker(selection: $selection) { options } label: { title }
                .labelsHidden().pickerStyle(.menu).filledMenu()
        } label: { title }
    }
}

extension Choice where Title == Text {
    init(_ title: String, selection: Binding<Value>, @ViewBuilder content: () -> Options) {
        self.init(selection: selection, content: content) { Text(title) }
    }
}

/// A menu in a table: all as wide, the choice on the left, the arrows lined up
/// on the right, and a click anywhere on it opens it.
struct TableMenu<Value: Hashable, Options: View>: View {
    /// For VoiceOver; what's on screen is the table's heading.
    var title: String
    /// The choice, as shown.
    var current: String
    @Binding var selection: Value
    var width: CGFloat
    @ViewBuilder var options: () -> Options

    var body: some View {
        Menu {
            Picker(title, selection: $selection, content: options).pickerStyle(.inline).labelsHidden()
        } label: {
            HStack(spacing: 6) {
                Text(current).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10).padding(.vertical, 4)
            .frame(width: width)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.09)))
            .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .accessibilityLabel(title).accessibilityValue(current)
    }
}

/// Takes something away, the same everywhere: a bin on the right.
struct RemoveButton: View {
    var help: String
    var action: () -> Void
    init(_ help: String, action: @escaping () -> Void) { self.help = help; self.action = action }

    var body: some View {
        Button(role: .destructive, action: action) { Image(systemName: "trash") }
            .buttonStyle(.borderless).foregroundStyle(.secondary)
            .help(help).accessibilityLabel(help)
    }
}

/// Up and down in a list where the order counts.
struct MoveButtons: View {
    var name: String
    var index: Int
    var last: Int
    /// What being first means, for the tooltip.
    var first: String
    var move: (Int) -> Void

    var body: some View {
        HStack(spacing: 6) {
            Button { move(-1) } label: { Image(systemName: "chevron.up") }
                .disabled(index == 0).opacity(index == 0 ? 0.3 : 1)
                .help("Move up: \(first)").accessibilityLabel("Move \(name) up")
            Button { move(1) } label: { Image(systemName: "chevron.down") }
                .disabled(index == last).opacity(index == last ? 0.3 : 1)
                .help("Move down").accessibilityLabel("Move \(name) down")
        }
        .buttonStyle(.borderless).foregroundStyle(.secondary)
    }
}

/// An app's icon in a row of settings.
struct AppIcon: View {
    var app: String
    var body: some View {
        if let icon = AppChip.icon(app) {
            Image(nsImage: icon).resizable().frame(width: 18, height: 18)
        } else {
            Image(systemName: "app.dashed").foregroundStyle(.secondary).frame(width: 18, height: 18)
        }
    }
}

extension View {
    /// A menu as a filled button: in a form macOS draws only its text and arrows,
    /// which reads like plain text.
    func filledMenu() -> some View {
        fixedSize()
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.09)))
    }

    /// Still on its default: quieter than what you've set yourself.
    func quiet(_ isDefault: Bool) -> some View { opacity(isDefault ? 0.6 : 1) }
}
