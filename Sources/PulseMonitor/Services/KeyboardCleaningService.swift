import AppKit
import ApplicationServices
import CoreGraphics
import SwiftUI

@MainActor final class KeyboardCleaningService: ObservableObject {
    @Published private(set) var isCleaning = false
    @Published private(set) var statusMessage = "Off"

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var safetyTimeout: DispatchWorkItem?
    private var escapeTimeout: DispatchWorkItem?
    private var overlay: FloatingPanel?

    @discardableResult
    func start(unlockAfter seconds: TimeInterval = 300) -> Bool {
        stop()
        guard AXIsProcessTrusted(), CGPreflightPostEventAccess() else {
            statusMessage = "Accessibility and input monitoring permission required"
            log("tapCreate skipped because required permissions are missing")
            return false
        }

        let mask = (CGEventMask(1) << CGEventType.keyDown.rawValue) |
            (CGEventMask(1) << CGEventType.keyUp.rawValue) |
            (CGEventMask(1) << CGEventType.flagsChanged.rawValue)
        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: KeyboardCleaningService.eventTapCallback,
            userInfo: userInfo
        ) else {
            statusMessage = "Could not create keyboard event tap"
            log("tapCreate == nil; Accessibility/Device Control & Data Access may be missing")
            return false
        }
        eventTap = tap
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        if let runLoopSource {
            CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        CGEvent.tapEnable(tap: tap, enable: true)
        isCleaning = true
        statusMessage = "Keyboard locked — hold Esc for 2s or click Unlock"
        showOverlay()

        let timeout = DispatchWorkItem { [weak self] in
            Task { @MainActor in self?.stop() }
        }
        safetyTimeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: timeout)
        return true
    }

    func stop() {
        safetyTimeout?.cancel()
        escapeTimeout?.cancel()
        safetyTimeout = nil
        escapeTimeout = nil
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
        }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        runLoopSource = nil
        eventTap = nil
        overlay?.orderOut(nil)
        overlay = nil
        isCleaning = false
        statusMessage = "Off"
    }

    private func showOverlay() {
        let panel = FloatingPanel(size: NSSize(width: 350, height: 72))
        panel.contentView = NSHostingView(rootView: KeyboardLockOverlayView { [weak self] in self?.stop() })
        guard let screen = NSScreen.main else { return }
        let frame = screen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: frame.midX - panel.frame.width / 2, y: frame.maxY - panel.frame.height - 44))
        panel.orderFrontRegardless()
        overlay = panel
    }

    private func beginEscapeHold() {
        escapeTimeout?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in self?.stop() }
        }
        escapeTimeout = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    private func endEscapeHold() {
        escapeTimeout?.cancel()
        escapeTimeout = nil
    }

    private static let eventTapCallback: CGEventTapCallBack = { _, type, event, userInfo in
        guard let userInfo else { return nil }
        let service = Unmanaged<KeyboardCleaningService>.fromOpaque(userInfo).takeUnretainedValue()
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = service.eventTap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        if type == .keyDown, keyCode == 53 {
            Task { @MainActor in service.beginEscapeHold() }
        } else if type == .keyUp, keyCode == 53 {
            Task { @MainActor in service.endEscapeHold() }
        }
        return nil
    }

    private func log(_ message: String) {
        FileHandle.standardError.write(Data("Pulse Keyboard Cleaning: (message)\n".utf8))
    }

    deinit {
        safetyTimeout?.cancel()
        escapeTimeout?.cancel()
        if let eventTap { CGEvent.tapEnable(tap: eventTap, enable: false) }
    }
}

private struct KeyboardLockOverlayView: View {
    let unlock: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "keyboard.fill").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Keyboard Locked").font(.system(size: 12, weight: .semibold, design: .rounded))
                Text("Hold Esc for 2s or click Unlock").font(.system(size: 10, design: .rounded)).foregroundStyle(.white.opacity(0.65))
            }
            Spacer()
            Button("Unlock", action: unlock).buttonStyle(.borderedProminent).controlSize(.small)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .pulseGlass(cornerRadius: 18, interactive: true)
        .preferredColorScheme(.dark)
    }
}
