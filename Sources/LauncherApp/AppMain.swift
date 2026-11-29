import AppKit

@main
struct AppMain {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = LauncherDelegate()
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        app.run()
        withExtendedLifetime(delegate) {}
    }
}

@MainActor
final class LauncherDelegate: NSObject, NSApplicationDelegate {
    let model: LauncherModel
    private let shortcut = GlobalShortcut()
    private lazy var shortcutPreferences = ShortcutPreferences(global: shortcut)
    private lazy var window = LauncherWindow(model: model)
    private var preferencesWindow: PreferencesWindow?
    private var watcher: CatalogWatcher?
    private var lastOtherApp: NSRunningApplication?
    private var returnApp: NSRunningApplication?
    private var hideTask: Task<Void, Never>?

    init(storage: LauncherStorage = LauncherStorage()) {
        model = LauncherModel(storage: storage)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMenu()
        lastOtherApp = NSWorkspace.shared.frontmostApplication
        model.dismiss = { [weak self] in self?.hide(restoreFocus: true) }
        model.didLaunchApp = { [weak self] in self?.hide(restoreFocus: false) }
        shortcut.onPress = { [weak self] in self?.toggle() }
        _ = shortcutPreferences
        watcher = CatalogWatcher { [weak self] in self?.model.refreshSoon() }
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(accessibilityChanged), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        center.addObserver(self, selector: #selector(applicationActivated(_:)), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(refreshCatalog), name: NSWorkspace.didWakeNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil
        )
        show()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(item("显示应用台", #selector(show), ""))
        menu.addItem(item("设置…", #selector(showPreferences), ""))
        return menu
    }

    func applicationDidResignActive(_ notification: Notification) {
        if model.visible { hide(restoreFocus: false) }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if model.visible { model.finishPresentation() }
        model.stop()
        shortcut.stop()
        watcher?.stop()
    }

    @objc private func toggle() {
        if model.visible { hide(restoreFocus: true) }
        else { show() }
    }

    @objc func show() {
        if model.visible {
            window.makeKeyAndOrderFront(nil)
            model.focusRequest += 1
            return
        }
        hideTask?.cancel()
        let frontmost = NSWorkspace.shared.frontmostApplication
        returnApp = isOtherApplication(frontmost) ? frontmost : lastOtherApp
        applyScreen()
        model.preparePresentation()
        window.ignoresMouseEvents = false
        window.orderFrontRegardless()
        NSApplication.shared.activate()
        window.makeKeyAndOrderFront(nil)
        model.animate(LauncherMotion.show) { model.visible = true }
    }

    private func hide(restoreFocus: Bool, animated: Bool = true) {
        guard model.visible else { return }
        model.finishPresentation()
        window.ignoresMouseEvents = true
        if animated {
            model.animate(LauncherMotion.close) { model.visible = false }
            hideTask?.cancel()
            hideTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(165))
                if !Task.isCancelled { self?.finishHiding(restoreFocus: restoreFocus) }
            }
        } else {
            model.visible = false
            finishHiding(restoreFocus: restoreFocus)
        }
    }

    private func finishHiding(restoreFocus: Bool) {
        guard !model.visible else { return }
        window.orderOut(nil)
        if restoreFocus && NSApplication.shared.isActive, let app = returnApp, isOtherApplication(app) {
            NSApplication.shared.yieldActivation(to: app)
            app.activate()
        }
    }

    private func applyScreen() {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        model.setCanvas(screen.frame.size)
        window.setFrame(screen.frame, display: true)
    }

    private func isOtherApplication(_ app: NSRunningApplication?) -> Bool {
        guard let app else { return false }
        return !app.isTerminated && app.processIdentifier != ProcessInfo.processInfo.processIdentifier && app.activationPolicy == .regular
    }

    @objc private func applicationActivated(_ notification: Notification) {
        let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        if isOtherApplication(app) { lastOtherApp = app }
    }

    @objc private func accessibilityChanged() { model.refreshAccessibility() }
    @objc private func refreshCatalog() { model.refreshSoon() }
    @objc private func screensChanged() {
        if model.visible { applyScreen() }
    }

    @objc private func showPreferences() {
        hide(restoreFocus: false, animated: false)
        if preferencesWindow == nil { preferencesWindow = PreferencesWindow(preferences: shortcutPreferences, model: model) }
        NSApplication.shared.activate()
        preferencesWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func undo() {
        if model.visible && model.editing && model.renameID == nil { model.undo() }
        else { NSApplication.shared.keyWindow?.firstResponder?.undoManager?.undo() }
    }

    @objc private func selectAll() {
        if model.visible && model.editing && model.renameID == nil { model.selectVisibleApps() }
        else { NSApplication.shared.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil) }
    }

    private func installMenu() {
        let main = NSMenu()
        let app = NSMenu(title: "应用台")
        main.addItem(NSMenuItem(title: "应用台", action: nil, keyEquivalent: ""))
        main.items[0].submenu = app
        app.addItem(item("显示应用台", #selector(show), "l"))
        app.addItem(item("设置…", #selector(showPreferences), ","))
        app.addItem(.separator())
        app.addItem(NSMenuItem(title: "退出应用台", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

        let edit = NSMenu(title: "编辑")
        main.addItem(NSMenuItem(title: "编辑", action: nil, keyEquivalent: ""))
        main.items[1].submenu = edit
        edit.addItem(item("撤销", #selector(undo), "z"))
        edit.addItem(.separator())
        let commands = [("剪切", #selector(NSText.cut(_:)), "x"), ("拷贝", #selector(NSText.copy(_:)), "c"),
                        ("粘贴", #selector(NSText.paste(_:)), "v")]
        for (name, selector, key) in commands { edit.addItem(NSMenuItem(title: name, action: selector, keyEquivalent: key)) }
        edit.addItem(item("全选", #selector(selectAll), "a"))
        NSApplication.shared.mainMenu = main
    }

    private func item(_ name: String, _ action: Selector, _ key: String) -> NSMenuItem {
        let item = NSMenuItem(title: name, action: action, keyEquivalent: key)
        item.target = self
        return item
    }
}
