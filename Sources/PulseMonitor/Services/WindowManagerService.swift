import AppKit
import ApplicationServices
import Carbon.HIToolbox

@MainActor final class WindowManagerService: ObservableObject {
    @Published private(set) var isEnabled = false
    @Published private(set) var statusMessage = "Off"
    var accessibilityGranted: Bool { AXIsProcessTrusted() }

    private static weak var current: WindowManagerService?
    private let signature: OSType = 0x50554C53 // PULS
    private var eventHandler: EventHandlerRef?
    private var hotKeys: [EventHotKeyRef] = []

    private enum Action: UInt32 {
        case left = 1
        case right
        case top
        case bottom
        case maximize
        case center
    }

    init() {
        Self.current = self
    }

    @discardableResult
    func setEnabled(_ enabled: Bool) -> Bool {
        guard enabled else {
            unregisterHotKeys()
            isEnabled = false
            statusMessage = "Off"
            return true
        }
        guard AXIsProcessTrusted() else {
            isEnabled = false
            statusMessage = "Accessibility permission required"
            requestAccessibility()
            return false
        }
        isEnabled = true
        statusMessage = "Active"
        registerHotKeys()
        return true
    }

    func requestAccessibility() {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        if let url { NSWorkspace.shared.open(url) }
    }

    func snapLeft() { moveFocusedWindow(mode: .left) }
    func snapRight() { moveFocusedWindow(mode: .right) }
    func snapTop() { moveFocusedWindow(mode: .top) }
    func snapBottom() { moveFocusedWindow(mode: .bottom) }
    func maximize() { moveFocusedWindow(mode: .maximize) }
    func center() { moveFocusedWindow(mode: .center) }

    private func registerHotKeys() {
        guard eventHandler == nil else { return }
        var eventSpec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let installResult = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, _ in
                var hotKeyID = EventHotKeyID()
                var actualSize = 0
                let result = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, &actualSize, &hotKeyID)
                if result == noErr {
                    Task { @MainActor in WindowManagerService.current?.handleHotKey(hotKeyID.id) }
                }
                return noErr
            },
            1,
            &eventSpec,
            nil,
            &eventHandler
        )
        guard installResult == noErr else { return }

        let modifiers = UInt32(controlKey | optionKey)
        register(keyCode: 123, modifiers: modifiers, action: .left)
        register(keyCode: 124, modifiers: modifiers, action: .right)
        register(keyCode: 126, modifiers: modifiers, action: .top)
        register(keyCode: 125, modifiers: modifiers, action: .bottom)
        register(keyCode: 36, modifiers: modifiers, action: .maximize)
        register(keyCode: 8, modifiers: modifiers, action: .center)
    }

    private func register(keyCode: UInt32, modifiers: UInt32, action: Action) {
        var reference: EventHotKeyRef?
        let id = EventHotKeyID(signature: signature, id: action.rawValue)
        guard RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &reference) == noErr, let reference else { return }
        hotKeys.append(reference)
    }

    private func unregisterHotKeys() {
        for hotKey in hotKeys { UnregisterEventHotKey(hotKey) }
        hotKeys.removeAll()
        if let eventHandler {
            RemoveEventHandler(eventHandler)
            self.eventHandler = nil
        }
    }

    private func handleHotKey(_ id: UInt32) {
        guard let action = Action(rawValue: id) else { return }
        switch action {
        case .left: snapLeft()
        case .right: snapRight()
        case .top: snapTop()
        case .bottom: snapBottom()
        case .maximize: maximize()
        case .center: center()
        }
    }

    private func moveFocusedWindow(mode: Action) {
        guard isEnabled, let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
        let app = AXUIElementCreateApplication(pid)
        var rawWindow: CFTypeRef?
        let copyResult = AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &rawWindow)
        guard copyResult == .success, let rawWindow else {
            logAXFailure(copyResult, operation: "focused window")
            return
        }
        let window = rawWindow as! AXUIElement
        guard let current = frame(of: window) else { return }
        let screen = screenForWindow(current)
        let target = targetFrame(for: screen.visibleFrame, mode: mode)
        set(frame: target, for: window)
    }

    private func frame(of window: AXUIElement) -> CGRect? {
        var rawPosition: CFTypeRef?
        var rawSize: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &rawPosition) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &rawSize) == .success,
              let rawPosition, let rawSize else { return nil }
        var position = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(rawPosition as! AXValue, .cgPoint, &position), AXValueGetValue(rawSize as! AXValue, .cgSize, &size) else { return nil }
        let top = NSScreen.screens.map(\.frame.maxY).max() ?? NSScreen.main?.frame.maxY ?? 0
        return CGRect(x: position.x, y: top - position.y - size.height, width: size.width, height: size.height)
    }

    private func set(frame: CGRect, for window: AXUIElement) {
        var settable = DarwinBoolean(false)
        guard AXUIElementIsAttributeSettable(window, kAXPositionAttribute as CFString, &settable) == .success, settable.boolValue else { return }
        let top = NSScreen.screens.map(\.frame.maxY).max() ?? NSScreen.main?.frame.maxY ?? 0
        var position = CGPoint(x: frame.minX, y: top - frame.maxY)
        var size = frame.size
        guard let positionValue = AXValueCreate(.cgPoint, &position), let sizeValue = AXValueCreate(.cgSize, &size) else { return }
        let positionResult = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, positionValue)
        let sizeResult = AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeValue)
        if positionResult != .success { logAXFailure(positionResult, operation: "set position") }
        if sizeResult != .success { logAXFailure(sizeResult, operation: "set size") }
    }

    private func screenForWindow(_ frame: CGRect) -> NSScreen {
        NSScreen.screens.first(where: { $0.frame.intersects(frame) }) ?? NSScreen.main ?? NSScreen.screens[0]
    }

    private func targetFrame(for visible: CGRect, mode: Action) -> CGRect {
        switch mode {
        case .left: return CGRect(x: visible.minX, y: visible.minY, width: visible.width / 2, height: visible.height)
        case .right: return CGRect(x: visible.midX, y: visible.minY, width: visible.width / 2, height: visible.height)
        case .top: return CGRect(x: visible.minX, y: visible.midY, width: visible.width, height: visible.height / 2)
        case .bottom: return CGRect(x: visible.minX, y: visible.minY, width: visible.width, height: visible.height / 2)
        case .maximize: return visible
        case .center:
            let width = visible.width * 0.75
            let height = visible.height * 0.80
            return CGRect(x: visible.midX - width / 2, y: visible.midY - height / 2, width: width, height: height)
        }
    }

    private func logAXFailure(_ error: AXError, operation: String) {
        guard error == .cannotComplete else { return }
        FileHandle.standardError.write(Data("Pulse Window Manager: AXUIElement (operation) returned kAXErrorCannotComplete (-25204)\n".utf8))
    }

}
