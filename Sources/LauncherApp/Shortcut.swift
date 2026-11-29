import AppKit
import Carbon
import Observation
import SwiftUI

struct Shortcut: Codable, Equatable {
    let keyCode: UInt32
    let modifiers: UInt32
    let title: String

    static let suggested = Shortcut(keyCode: UInt32(kVK_ANSI_L), modifiers: UInt32(controlKey | shiftKey), title: "⌃⇧L")

    init(keyCode: UInt32, modifiers: UInt32, title: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.title = title
    }

    init?(event: NSEvent) {
        let flags = event.modifierFlags
        guard !flags.intersection([.command, .control, .option]).isEmpty,
              let key = event.charactersIgnoringModifiers?.uppercased(),
              key.count == 1, key.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) }) else { return nil }
        let options: [(NSEvent.ModifierFlags, Int, String)] = [
            (.control, controlKey, "⌃"), (.option, optionKey, "⌥"),
            (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘")
        ]
        let selected = options.filter { flags.contains($0.0) }
        keyCode = UInt32(event.keyCode)
        modifiers = selected.reduce(0) { $0 | UInt32($1.1) }
        title = selected.map(\.2).joined() + key
    }
}

@MainActor
final class GlobalShortcut {
    private static let signature: OSType = 0x4C504144
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    var onPress: (() -> Void)?

    func register(_ shortcut: Shortcut) -> Bool {
        if handler == nil {
            var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                var received = EventHotKeyID()
                let result = GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                    MemoryLayout<EventHotKeyID>.size, nil, &received
                )
                guard result == noErr, received.signature == 0x4C504144 else { return OSStatus(eventNotHandledErr) }
                let owner = Unmanaged<GlobalShortcut>.fromOpaque(context).takeUnretainedValue()
                Task { @MainActor in owner.onPress?() }
                return noErr
            }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), &handler)
            guard result == noErr else { return false }
        }
        unregister()
        let id = EventHotKeyID(signature: Self.signature, id: 1)
        return RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, id, GetApplicationEventTarget(), 0, &hotKey) == noErr
    }

    func unregister() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
    }

    func stop() {
        unregister()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }
}

@MainActor @Observable
final class ShortcutPreferences {
    private(set) var enabled: Bool
    private(set) var shortcut: Shortcut
    var recording = false
    private(set) var message: String?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let global: GlobalShortcut

    init(global: GlobalShortcut, defaults: UserDefaults = .standard) {
        self.global = global
        self.defaults = defaults
        shortcut = defaults.data(forKey: "shortcut").flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .suggested
        enabled = defaults.bool(forKey: "shortcutEnabled")
        if enabled && !global.register(shortcut) {
            enabled = false
            message = "快捷键已被占用，请换一个组合。"
        }
    }

    func setEnabled(_ enabled: Bool) {
        if enabled {
            guard global.register(shortcut) else {
                message = "快捷键已被占用，请换一个组合。"
                return
            }
        } else { global.unregister() }
        self.enabled = enabled
        message = nil
        defaults.set(enabled, forKey: "shortcutEnabled")
    }

    func capture(_ event: NSEvent) -> Bool {
        guard recording else { return false }
        if event.keyCode == kVK_Escape {
            recording = false
            message = nil
            return true
        }
        guard let new = Shortcut(event: event) else {
            message = "请使用修饰键加字母或数字。"
            return true
        }
        if enabled && !global.register(new) {
            if !global.register(shortcut) {
                enabled = false
                defaults.set(false, forKey: "shortcutEnabled")
            }
            message = "这个快捷键已被占用，请换一个组合。"
            return true
        }
        shortcut = new
        if let data = try? JSONEncoder().encode(new) { defaults.set(data, forKey: "shortcut") }
        recording = false
        message = nil
        return true
    }
}

@MainActor
final class PreferencesWindow: NSWindow {
    private let preferences: ShortcutPreferences

    init(preferences: ShortcutPreferences, model: LauncherModel) {
        self.preferences = preferences
        super.init(contentRect: NSRect(x: 0, y: 0, width: 485, height: 285),
                   styleMask: [.titled, .closable], backing: .buffered, defer: false)
        title = "应用台设置"
        isReleasedWhenClosed = false
        contentView = NSHostingView(rootView: PreferencesView(preferences: preferences, model: model))
        center()
    }

    override func keyDown(with event: NSEvent) {
        if !preferences.capture(event) { super.keyDown(with: event) }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown && preferences.capture(event) { return true }
        return super.performKeyEquivalent(with: event)
    }

    override func close() {
        preferences.recording = false
        super.close()
    }
}

@MainActor
private struct PreferencesView: View {
    @Bindable var preferences: ShortcutPreferences
    @Bindable var model: LauncherModel

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("唤出方式").font(.title2.weight(.semibold))
            Toggle("启用全局快捷键", isOn: Binding(
                get: { preferences.enabled }, set: { preferences.setEnabled($0) }
            ))
            HStack {
                Text("快捷键")
                Spacer()
                Button(preferences.recording ? "按下新的组合键…" : preferences.shortcut.title) {
                    preferences.recording.toggle()
                }
                .monospaced()
            }
            if let message = preferences.message {
                Text(message).foregroundStyle(.orange).font(.callout)
            } else {
                Text("应用台运行时可用。也可以从程序坞打开。")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            }
            Divider()
            Text("网格密度")
                .font(.headline)
            Picker("网格密度", selection: Binding(get: { model.density }, set: { model.setDensity($0) })) {
                ForEach(GridDensity.allCases, id: \.self) { density in
                    Text("\(density.title) \(density.grid.columns)×\(density.grid.rows)")
                        .tag(density)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Text("根据显示器可用空间调整网格。")
                .foregroundStyle(.secondary)
                .font(.callout)
            Spacer(minLength: 0)
        }
        .padding(22)
        .frame(minWidth: 402, minHeight: 188, alignment: .topLeading)
    }
}
