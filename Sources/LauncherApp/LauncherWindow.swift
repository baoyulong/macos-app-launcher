import AppKit
import Carbon
import SwiftUI

@MainActor
final class LauncherWindow: NSWindow {
    private let model: LauncherModel

    init(model: LauncherModel) {
        self.model = model
        super.init(contentRect: NSRect(x: 0, y: 0, width: model.canvas.size.width, height: model.canvas.size.height),
                   styleMask: [.borderless], backing: .buffered, defer: false)
        title = "应用台"
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        level = .popUpMenu
        contentView = NSHostingView(rootView: LauncherView(model: model))
        acceptsMouseMovedEvents = true
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        guard model.visible else { return }
        let location = event.locationInWindow
        let point = CGPoint(x: location.x, y: (contentView?.bounds.height ?? frame.height) - location.y)
        switch event.type {
        case .leftMouseDown:
            if model.drag.begin(at: point, clickCount: event.clickCount, command: event.modifierFlags.contains(.command)) { return }
            if event.modifierFlags.intersection([.control, .option, .command, .shift]).isEmpty,
               model.drag.beginAppPress(at: point) { return }
        case .leftMouseDragged:
            if model.drag.move(to: point) { return }
        case .leftMouseUp:
            if model.drag.end(at: point) { return }
        case .scrollWheel:
            if model.paging.scroll(event, at: point) { return }
        case .swipe:
            if model.paging.swipe(event, at: point) { return }
        case .keyDown:
            if handleKey(event) { return }
        default: break
        }
        super.sendEvent(event)
    }

    @discardableResult
    func handleKey(_ event: NSEvent) -> Bool {
        let editor = firstResponder as? NSTextView
        guard editor?.hasMarkedText() != true else { return false }
        let key = Int(event.keyCode)
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let typing = model.searchFieldHasFocus && editor?.isFieldEditor == true
        if key == kVK_Escape {
            model.escape()
            return true
        }
        if key == kVK_Return || key == kVK_ANSI_KeypadEnter { return model.activateSelection() }
        if model.renameID != nil { return false }
        if flags.contains(.command) {
            if key == kVK_ANSI_F && !model.editing {
                model.focusRequest += 1
                return true
            }
            if key == kVK_ANSI_Z && model.editing {
                model.undo()
                return true
            }
            if key == kVK_ANSI_A && model.editing {
                model.selectVisibleApps()
                return true
            }
            guard model.expandedFolder == nil, !typing || !model.searching else { return false }
            if key == kVK_LeftArrow || key == kVK_RightArrow {
                model.changePage(to: model.visiblePage + (key == kVK_LeftArrow ? -1 : 1))
                return true
            }
            return false
        }
        guard flags.intersection([.control, .option, .shift]).isEmpty else { return false }
        if typing {
            if key == kVK_DownArrow || key == kVK_Tab {
                model.focusGrid()
                return true
            }
            return false
        }
        let vector: (Int, Int)
        switch key {
        case kVK_LeftArrow: vector = (-1, 0)
        case kVK_RightArrow: vector = (1, 0)
        case kVK_UpArrow: vector = (0, -1)
        case kVK_DownArrow: vector = (0, 1)
        default: return false
        }
        if !model.moveFocusedFolder(dx: vector.0, dy: vector.1) {
            model.navigate(dx: CGFloat(vector.0), dy: CGFloat(vector.1))
        }
        return true
    }
}
