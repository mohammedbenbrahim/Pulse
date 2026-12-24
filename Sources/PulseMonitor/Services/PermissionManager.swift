import AppKit
import ApplicationServices
import CoreGraphics

@MainActor final class PermissionManager: ObservableObject {
    @Published private(set) var accessibilityGranted = false
    @Published private(set) var postEventGranted = false
    @Published private(set) var grantAttempted = false

    private var timer: DispatchSourceTimer?

    var allRequiredPermissionsGranted: Bool { accessibilityGranted && postEventGranted }
    var bannerVisible: Bool { !allRequiredPermissionsGranted }

    func refresh() {
        accessibilityGranted = AXIsProcessTrusted()
        postEventGranted = CGPreflightPostEventAccess()
        if allRequiredPermissionsGranted { stopMonitoring() }
    }

    func startMonitoring() {
        refresh()
        guard timer == nil, bannerVisible else { return }
        let source = DispatchSource.makeTimerSource(queue: .main)
        source.schedule(deadline: .now(), repeating: .seconds(2), leeway: .milliseconds(300))
        source.setEventHandler { [weak self] in
            Task { @MainActor [weak self] in self?.refresh() }
        }
        timer = source
        source.resume()
    }

    func stopMonitoring() {
        timer?.cancel()
        timer = nil
    }

    func requestPermissions() {
        grantAttempted = true
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        if !postEventGranted { _ = CGRequestPostEventAccess() }
        openPrivacySettings()
        refresh()
    }

    func relaunchPulse() {
        let executable = Bundle.main.bundleURL
        NSWorkspace.shared.open(executable)
        NSApp.terminate(nil)
    }

    func openPrivacySettings() {
        let modern = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurityExtension")
        let legacy = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        if let modern, NSWorkspace.shared.open(modern) { return }
        if let legacy { NSWorkspace.shared.open(legacy) }
    }

    func logAXFailure(_ error: AXError, operation: String) {
        guard error == .cannotComplete else { return }
        FileHandle.standardError.write(Data("Pulse permission: AXUIElement (operation) returned kAXErrorCannotComplete (-25204)\n".utf8))
    }

    deinit { timer?.cancel() }
}
