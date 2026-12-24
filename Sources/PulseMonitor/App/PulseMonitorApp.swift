import SwiftUI
import AppKit
import Combine

@main final class PulseMonitorApp: NSObject {
    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.run()
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem!
    private var quickPanel: FloatingPanel!
    private var detailPanel: FloatingPanel!
    private var clipboardPanel: FloatingPanel?
    private var outsideMonitor: Any?
    private var escapeMonitor: Any?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var preferencesWindowController: NSWindowController?
    private let monitor = SystemMonitor()
    private let preferences = PreferencesModel()
    private let powerService = PowerManagementService()
    private let ringInteraction = RingInteractionState()
    private let windowManagerService = WindowManagerService()
    private let clipboardHistoryService = ClipboardHistoryService()
    private let keyboardCleaningService = KeyboardCleaningService()
    private let brightnessService = BrightnessService()
    private let permissionManager = PermissionManager()
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Pulse is an LSUIElement menu-bar utility, so it normally has no
        // ordinary application window for AppKit's automatic-termination
        // heuristic to count. Keep the process alive for its status item.
        ProcessInfo.processInfo.automaticTerminationSupportEnabled = true
        ProcessInfo.processInfo.disableAutomaticTermination("Pulse menu-bar status item")
        NSApp.setActivationPolicy(.accessory); statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.isVisible = true
        statusItem.button?.image = pulseLogoImage(size: 18) ?? NSImage(systemSymbolName: "waveform.path.ecg", accessibilityDescription: "Pulse Monitor")
        statusItem.button?.image?.isTemplate = true
        statusItem.button?.toolTip = "Pulse"
        statusItem.button?.setAccessibilityLabel("Pulse system monitor")
        statusItem.button?.target = self
        statusItem.button?.action = #selector(toggle)
        quickPanel = FloatingPanel(size: NSSize(width: 300, height: 540))
        quickPanel.contentView = clearHostingView(QuickPopoverView(monitor: monitor, preferences: preferences, powerService: powerService, ringInteraction: ringInteraction, permissionManager: permissionManager, showDetail: { [weak self] in self?.showDetail() }, showPreferences: { [weak self] in self?.showPreferences() }))
        detailPanel = FloatingPanel(size: NSSize(width: 340, height: 540))
        detailPanel.contentView = clearHostingView(MainPopoverView(monitor: monitor))
        bindServices()
        permissionManager.refresh()
        brightnessService.refreshDisplayAvailability()
        installAutoHideObservers()
        // A menu-bar-only app has no Dock icon or ordinary window. Show the
        // quick controls once the status-item window has been installed so a
        // launch from Finder/DMG has an immediate, visible result.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.showPanel(self.quickPanel)
        }
    }
    @objc private func toggle() { if quickPanel.isVisible { closePanels() } else { detailPanel.orderOut(nil); if preferences.systemMonitoringEnabled { monitor.setPollingMode(.quick) }; showPanel(quickPanel) } }
    private func showDetail() { guard preferences.systemMonitoringEnabled else { return }; quickPanel.orderOut(nil); monitor.setPollingMode(.detail(monitor.selectedTab)); showPanel(detailPanel) }
    private func showPreferences() { closePanels(); monitor.stop(); NSApp.setActivationPolicy(.regular); monitor.setInternetPlanMbps(preferences.internetPlanMbps); if preferencesWindowController == nil { let controller = clearHosting(PreferencesView(preferences: preferences, monitor: monitor, windowManager: windowManagerService, clipboard: clipboardHistoryService, keyboard: keyboardCleaningService, power: powerService, brightness: brightnessService, permissions: permissionManager)); let window = NSWindow(contentViewController: controller); window.title = "Pulse Preferences"; window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]; window.titlebarAppearsTransparent = true; window.titleVisibility = .hidden; window.delegate = self; window.isOpaque = false; window.backgroundColor = .clear; window.isReleasedWhenClosed = false; window.setContentSize(NSSize(width: 740, height: 520)); window.minSize = NSSize(width: 700, height: 480); window.center(); controller.view.wantsLayer = true; controller.view.layer?.backgroundColor = NSColor.clear.cgColor; preferencesWindowController = NSWindowController(window: window) }; NSApp.activate(ignoringOtherApps: true); preferencesWindowController?.window?.makeKeyAndOrderFront(nil) }
    private func showPanel(_ panel: FloatingPanel) {
        if panel === quickPanel { permissionManager.startMonitoring() } else { permissionManager.refresh() }
        panel.setContentSize(panel.frame.size)

        let fallbackScreen = NSScreen.main ?? NSScreen.screens.first
        let screen = statusItem.button?.window?.screen ?? fallbackScreen
        guard let screen else { return }
        let visible = screen.visibleFrame
        let anchor: NSRect
        if let button = statusItem.button, let buttonWindow = button.window {
            anchor = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        } else {
            // The status-item window can be created one run-loop turn after
            // applicationDidFinishLaunching. Keep launch robust if it is not
            // available yet by anchoring to the top-right menu-bar area.
            anchor = NSRect(x: visible.maxX - 24, y: visible.maxY, width: 24, height: 24)
        }
        let x = min(max(anchor.midX - panel.frame.width / 2, visible.minX + 8), visible.maxX - panel.frame.width - 8)
        let y = max(visible.minY + 8, anchor.minY - panel.frame.height - 6)
        panel.setFrameOrigin(NSPoint(x: x, y: y))
        panel.orderFrontRegardless()
        installDismissMonitors(for: panel)
    }
    private func closePanels() { quickPanel.orderOut(nil); detailPanel.orderOut(nil); clipboardPanel?.orderOut(nil); removeDismissMonitors(); monitor.stop(); ringInteraction.reset(); permissionManager.stopMonitoring() }
    private func installDismissMonitors(for panel: FloatingPanel) { removeDismissMonitors(); outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self, weak panel] event in guard let self, let panel else { return }; let point = NSEvent.mouseLocation; let statusRect = self.statusItem.button?.window.flatMap { $0.convertToScreen(self.statusItem.button!.convert(self.statusItem.button!.bounds, to: nil)) }; if !panel.frame.contains(point) && !(statusRect?.contains(point) ?? false) { self.closePanels() } }; escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in if event.keyCode == 53 && panel.isVisible { self?.closePanels(); return nil }; return event } }
    private func removeDismissMonitors() { if let outsideMonitor { NSEvent.removeMonitor(outsideMonitor) }; if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }; outsideMonitor = nil; escapeMonitor = nil }
    private func installAutoHideObservers() {
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(workspaceCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let self, let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            if app.processIdentifier != ProcessInfo.processInfo.processIdentifier { Task { @MainActor [weak self] in self?.closePanels() } }
        })
        workspaceObservers.append(workspaceCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in Task { @MainActor [weak self] in self?.closePanels() } })
        workspaceObservers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in Task { @MainActor [weak self] in self?.brightnessService.refreshDisplayAvailability(); self?.closePanels() } })
        workspaceObservers.append(NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in Task { @MainActor [weak self] in self?.permissionManager.refresh() } })
    }
    private func bindServices() {
        monitor.setInternetPlanMbps(preferences.internetPlanMbps)
        clipboardHistoryService.configure(limit: preferences.clipboardItemLimit, ignoredBundleIDs: [])
        clipboardHistoryService.onRequestPicker = { [weak self] in self?.showClipboardPicker() }
        preferences.$systemMonitoringEnabled.sink { [weak self] enabled in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if enabled, self.quickPanel?.isVisible == true { self.monitor.start() }
                if !enabled { self.monitor.stop() }
            }
        }.store(in: &cancellables)
        preferences.$windowManagerEnabled.sink { [weak self] enabled in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if !self.windowManagerService.setEnabled(enabled) && enabled { self.preferences.windowManagerEnabled = false }
            }
        }.store(in: &cancellables)
        preferences.$clipboardHistoryEnabled.sink { [weak self] enabled in
            Task { @MainActor [weak self] in
                guard let self else { return }
                enabled ? self.clipboardHistoryService.start() : self.clipboardHistoryService.stop()
            }
        }.store(in: &cancellables)
        preferences.$keyboardCleaningEnabled.sink { [weak self] enabled in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if enabled && !self.keyboardCleaningService.start() { self.preferences.keyboardCleaningEnabled = false }
                if !enabled { self.keyboardCleaningService.stop() }
            }
        }.store(in: &cancellables)
        preferences.$preventSleepEnabled.sink { [weak self] enabled in
            Task { @MainActor [weak self] in self?.powerService.setPreventSleep(enabled) }
        }.store(in: &cancellables)
        preferences.$brightness.sink { [weak self] value in
            Task { @MainActor [weak self] in self?.brightnessService.value = value }
        }.store(in: &cancellables)
        preferences.$updateFrequency.sink { [weak self] value in
            Task { @MainActor [weak self] in self?.monitor.setUpdateFrequency(value) }
        }.store(in: &cancellables)
        if preferences.windowManagerEnabled && !windowManagerService.setEnabled(true) { preferences.windowManagerEnabled = false }
        if preferences.clipboardHistoryEnabled { clipboardHistoryService.start() }
        if preferences.preventSleepEnabled { powerService.setPreventSleep(true) }
        if preferences.keyboardCleaningEnabled && !keyboardCleaningService.start() { preferences.keyboardCleaningEnabled = false }
    }
    private func showClipboardPicker() {
        guard clipboardHistoryService.isEnabled else { return }
        if clipboardPanel == nil {
            clipboardPanel = FloatingPanel(size: NSSize(width: 300, height: 360))
            clipboardPanel?.contentView = clearHostingView(ClipboardPickerView(service: clipboardHistoryService, close: { [weak self] in self?.clipboardPanel?.orderOut(nil) }))
        }
        if let clipboardPanel { showPanel(clipboardPanel) }
    }
    func applicationWillTerminate(_ notification: Notification) { removeDismissMonitors(); permissionManager.stopMonitoring(); monitor.stop(); windowManagerService.setEnabled(false); clipboardHistoryService.stop(); keyboardCleaningService.stop(); powerService.setPreventSleep(false); for observer in workspaceObservers { NotificationCenter.default.removeObserver(observer); NSWorkspace.shared.notificationCenter.removeObserver(observer) }; workspaceObservers.removeAll() }
    private func clearHosting<Content: View>(_ root: Content) -> NSHostingController<Content> { let controller = NSHostingController(rootView: root); controller.view.wantsLayer = true; controller.view.layer?.backgroundColor = NSColor.clear.cgColor; return controller }
    private func clearHostingView<Content: View>(_ root: Content) -> NSHostingView<Content> { let view = NSHostingView(rootView: root); view.wantsLayer = true; view.layer?.backgroundColor = NSColor.clear.cgColor; return view }
    func windowWillClose(_ notification: Notification) { if (notification.object as? NSWindow) === preferencesWindowController?.window { NSApp.setActivationPolicy(.accessory) } }
}
