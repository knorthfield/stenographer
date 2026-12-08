import AppKit
import SwiftUI

enum SettingsPane: CaseIterable {
    case general, permissions, dictionary

    var title: String {
        switch self {
        case .general: "General"
        case .permissions: "Permissions"
        case .dictionary: "Dictionary"
        }
    }

    var symbolName: String {
        switch self {
        case .general: "gearshape"
        case .permissions: "lock.shield"
        case .dictionary: "character.book.closed"
        }
    }
}

/// The window with all the options: open at login, the permissions and the dictionary.
@MainActor
final class SettingsWindow {
    private let window: NSWindow
    private let tabs = NSTabViewController()
    private let dictation: Dictation

    init(dictation: Dictation) {
        self.dictation = dictation
        tabs.tabStyle = .toolbar
        window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        for pane in SettingsPane.allCases {
            tabs.addTabViewItem(tab(for: pane))
        }
    }

    func show(_ pane: SettingsPane? = nil) {
        if let pane { tabs.selectedTabViewItemIndex = SettingsPane.allCases.firstIndex(of: pane)! }
        if !window.isVisible { window.center() }
        updateLevel()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func tab(for pane: SettingsPane) -> NSTabViewItem {
        let view = Group {
            switch pane {
            case .general: GeneralPane(dictation: dictation)
            case .permissions: PermissionsPane(dictation: dictation)
            case .dictionary: DictionaryPane()
            }
        }
        .onChange(of: dictation.hasAllPermissions) { [weak self] in self?.updateLevel() }
        let controller = NSHostingController(rootView: view)
        controller.sizingOptions = .preferredContentSize
        controller.title = pane.title
        let item = NSTabViewItem(viewController: controller)
        item.image = NSImage(systemSymbolName: pane.symbolName, accessibilityDescription: pane.title)
        return item
    }

    /// Stay above other apps' windows while a permission is missing, because the user opens
    /// System Settings while this window is open.
    private func updateLevel() {
        window.level = dictation.hasAllPermissions ? .normal : .floating
    }
}

private struct GeneralPane: View {
    let dictation: Dictation
    @State private var opensAtLogin = LoginItem.isEnabled

    var body: some View {
        Form {
            Toggle("Open at Login", isOn: $opensAtLogin)
                .onChange(of: opensAtLogin) { _, isOn in LoginItem.set(isOn) }
            Section("Speech Model") {
                Picker("Model", selection: Binding(get: { dictation.speechModel }, set: dictation.select)) {
                    ForEach(SpeechModel.allCases) { Text($0.title) }
                }
                // One model loads at a time.
                .disabled(dictation.modelProgress != nil || dictation.isDictating)
                ModelStatus(dictation: dictation)
                if let seconds = dictation.lastTranscriptionSeconds {
                    Text("Last transcription: \(seconds.formatted(.number.precision(.fractionLength(2)))) s")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct PermissionsPane: View {
    let dictation: Dictation

    var body: some View {
        Form {
            Section {
                PermissionRow(title: "Microphone", isGiven: dictation.hasMicrophone) {
                    Task { await Permissions.requestMicrophone() }
                }
                PermissionRow(
                    title: "Accessibility",
                    note: "Turn on Stenographer in System Settings › Privacy & Security › Accessibility.",
                    isGiven: dictation.hasAccessibility
                ) {
                    Permissions.requestAccessibility()
                }
            } header: {
                Text("Hold right ⌥ to dictate. Stenographer needs this access:")
            }
            Section {
                ModelStatus(dictation: dictation)
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The progress of the speech model download, and its result.
private struct ModelStatus: View {
    let dictation: Dictation

    var body: some View {
        if let progress = dictation.modelProgress {
            ProgressView(value: progress)
        }
        Text(dictation.status)
            .foregroundStyle(.secondary)
        if dictation.modelFailed {
            Button("Try Again") { dictation.loadModel() }
        }
    }
}

private struct PermissionRow: View {
    let title: String
    var note: String?
    let isGiven: Bool
    let allow: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Image(systemName: isGiven ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(isGiven ? .green : .secondary)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                if let note, !isGiven {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if !isGiven {
                Button("Allow…", action: allow)
            }
        }
    }
}

/// Where the user adds their own words and the wrong forms that Stenographer writes.
private struct DictionaryPane: View {
    @State private var entries = PersonalDictionary.load()

    var body: some View {
        Form {
            Section {
                ForEach($entries) { $entry in
                    HStack {
                        TextField("Word", text: $entry.word, prompt: Text("Word"))
                        TextField("Heard as", text: $entry.heardAs, prompt: Text("Heard as (optional)"))
                        Button {
                            entries.removeAll { $0.id == entry.id }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Remove")
                    }
                    .labelsHidden()
                }
                Button("Add Word") { entries.append(PersonalDictionary.Entry()) }
            } footer: {
                Text("Add the words that Stenographer writes incorrectly, such as names. If it writes a different word, put that word in “Heard as”. For example: Kris, heard as Chris.")
            }
        }
        .formStyle(.grouped)
        // The list of words can be long: the form scrolls when it is higher than this.
        .frame(width: 500)
        .frame(maxHeight: 400)
        .fixedSize(horizontal: false, vertical: true)
        .textFieldStyle(.roundedBorder)
        .onChange(of: entries) { _, entries in PersonalDictionary.save(entries) }
    }
}
