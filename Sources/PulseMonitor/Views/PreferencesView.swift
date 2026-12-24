import SwiftUI
import AppKit
import ServiceManagement

private let preferenceSections = ["General", "Window Manager", "Clipboard History", "Keyboard Shortcuts", "System Monitoring", "Power Management", "Zapp", "Disk Clean", "Appearance", "Help & Feedback", "Developer"]

struct PreferencesView: View {
    @ObservedObject var preferences: PreferencesModel
    @ObservedObject var monitor: SystemMonitor
    @ObservedObject var windowManager: WindowManagerService
    @ObservedObject var clipboard: ClipboardHistoryService
    @ObservedObject var keyboard: KeyboardCleaningService
    @ObservedObject var power: PowerManagementService
    @ObservedObject var brightness: BrightnessService
    @ObservedObject var permissions: PermissionManager

    var body: some View {
        HStack(spacing: 0) {
            ZStack {
                Rectangle().fill(Color.black.opacity(0.20))
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("PULSE").font(.system(size: 11, weight: .bold, design: .rounded)).tracking(1.2).foregroundStyle(.white.opacity(0.45)).padding(.horizontal, 12).padding(.top, 44).padding(.bottom, 8)
                        ForEach(preferenceSections, id: \.self) { section in
                            Button { preferences.selectedSection = section } label: {
                                HStack(spacing: 9) {
                                    Image(systemName: icon(for: section)).frame(width: 18).foregroundStyle(.blue)
                                    Text(section).lineLimit(1).font(.system(size: 12, weight: preferences.selectedSection == section ? .semibold : .regular, design: .rounded)).foregroundStyle(preferences.selectedSection == section ? .white : .white.opacity(0.72))
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 10).padding(.vertical, 8)
                                .background { if preferences.selectedSection == section { Capsule(style: .continuous).fill(Color.white.opacity(0.10)) } }
                            }
                            .buttonStyle(.plain).focusable(false)
                        }
                    }
                    .padding(.horizontal, 9).padding(.bottom, 16)
                }
            }
            .frame(width: 220)
            Rectangle().fill(Color.white.opacity(0.10)).frame(width: 1)
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Color.white.opacity(0.035))
                PreferenceDetailView(section: preferences.selectedSection.isEmpty ? "General" : preferences.selectedSection, preferences: preferences, monitor: monitor, windowManager: windowManager, clipboard: clipboard, keyboard: keyboard, power: power, brightness: brightness, permissions: permissions)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(minWidth: 700, minHeight: 480)
        .pulseGlass(cornerRadius: 20)
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
    }

    private func icon(for section: String) -> String {
        switch section { case "General": return "gearshape"; case "Window Manager": return "rectangle.3.group"; case "Clipboard History": return "doc.on.clipboard"; case "Keyboard Shortcuts": return "command"; case "System Monitoring": return "waveform.path.ecg"; case "Power Management": return "bolt"; case "Zapp": return "xmark.bin"; case "Disk Clean": return "trash"; case "Appearance": return "paintbrush"; case "Help & Feedback": return "questionmark.circle"; default: return "hammer" }
    }
}

struct PreferenceDetailView: View {
    let section: String
    @ObservedObject var preferences: PreferencesModel
    @ObservedObject var monitor: SystemMonitor
    @ObservedObject var windowManager: WindowManagerService
    @ObservedObject var clipboard: ClipboardHistoryService
    @ObservedObject var keyboard: KeyboardCleaningService
    @ObservedObject var power: PowerManagementService
    @ObservedObject var brightness: BrightnessService
    @ObservedObject var permissions: PermissionManager
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(section).font(.system(size: 24, weight: .bold, design: .rounded))
                switch section {
                case "General": general
                case "Window Manager": windowManagerSettings
                case "Clipboard History": clipboardSettings
                case "Keyboard Shortcuts": shortcuts
                case "System Monitoring": monitoring
                case "Power Management": powerSettings
                case "Zapp": simpleList("Apps to quit", placeholder: "No apps selected")
                case "Disk Clean": diskClean
                case "Appearance": appearance
                case "Help & Feedback": help
                default: developer
                }
            }
            .padding(28)
            .frame(maxWidth: 620, alignment: .leading)
        }
        .scrollIndicators(.hidden)
    }

    private var general: some View { VStack(alignment: .leading, spacing: 16) { Text("Pulse Monitor · macOS \(ProcessInfo.processInfo.operatingSystemVersion.majorVersion)").foregroundStyle(.secondary); settingToggle("Launch on start", "Start Pulse when you log in", Binding(get: { preferences.launchOnStart }, set: { preferences.launchOnStart = $0; if $0 { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() } })); settingToggle("Automatic updates", "Keep Pulse up to date automatically", $preferences.automaticUpdates) } }
    private var windowManagerSettings: some View { VStack(alignment: .leading, spacing: 12) { settingToggle("Window snapping", "Snap the focused window with global shortcuts", $preferences.windowManagerEnabled); Text(windowManager.statusMessage).font(.caption).foregroundStyle(windowManager.isEnabled ? .green : .secondary); if !windowManager.accessibilityGranted { Button("Grant Accessibility") { windowManager.requestAccessibility() }.buttonStyle(.borderedProminent) }; HStack { Button("Snap Left") { windowManager.snapLeft() }; Button("Snap Right") { windowManager.snapRight() }; Button("Maximize") { windowManager.maximize() }; Button("Center") { windowManager.center() } }.buttonStyle(.bordered).controlSize(.small); shortcutRow("Left / Right half", "⌃⌥← / →"); shortcutRow("Top / Bottom half", "⌃⌥↑ / ↓"); shortcutRow("Maximize / Center", "⌃⌥↩ / C") } }
    private var clipboardSettings: some View { VStack(alignment: .leading, spacing: 14) { HStack { Text("Number of items to keep in history"); Spacer(); TextField("100", text: Binding(get: { String(preferences.clipboardItemLimit) }, set: { preferences.clipboardItemLimit = max(1, Int($0) ?? preferences.clipboardItemLimit); clipboard.configure(limit: preferences.clipboardItemLimit, ignoredBundleIDs: []) })).textFieldStyle(.roundedBorder).frame(width: 80) }; Toggle("Enable Clipboard History", isOn: $preferences.clipboardHistoryEnabled).toggleStyle(.switch).controlSize(.small); Button("Clear all history") { clipboard.clear() }.buttonStyle(.bordered); if clipboard.entries.isEmpty { Text("No captured entries").foregroundStyle(.secondary) } else { ForEach(Array(clipboard.entries.prefix(5)), id: \.self) { Text($0).lineLimit(1).font(.caption) } } } }
    private var shortcuts: some View { VStack(spacing: 10) { shortcutRow("Toggle Pulse popover", "⌥ Space"); shortcutRow("Clipboard History", "⇧⌘V"); shortcutRow("Window Manager", "⌃⌥ arrows"); shortcutRow("Keyboard Cleaning", "Hold Esc") } }
    private var monitoring: some View { VStack(alignment: .leading, spacing: 12) { Picker("Update frequency", selection: $preferences.updateFrequency) { Text("1s").tag("1s"); Text("2s").tag("2s"); Text("5s").tag("5s"); Text("10s").tag("10s") }.pickerStyle(.menu); HStack { Text("Internet plan speed (Mbps)"); Spacer(); TextField("100", value: $preferences.internetPlanMbps, format: .number).textFieldStyle(.roundedBorder).frame(width: 90) }.onChange(of: preferences.internetPlanMbps) { _, value in monitor.setInternetPlanMbps(value) }; Toggle("Auto-detect link speed", isOn: $preferences.internetAutoDetect).toggleStyle(.switch).controlSize(.small); Text("Choosing a longer update frequency period improves energy usage on the Mac. Polling for updates frequently is a costly operation.").font(.caption).foregroundStyle(.secondary) } }
    private var powerSettings: some View { VStack(alignment: .leading, spacing: 10) { settingToggle("Prevent Sleep", "Keep the Mac awake while enabled", $preferences.preventSleepEnabled); Text(power.isPreventingSleep ? "Active — display & idle sleep blocked" : "Inactive").font(.caption).foregroundStyle(power.isPreventingSleep ? .green : .secondary) } }
    private var diskClean: some View { VStack(alignment: .leading, spacing: 12) { Label("Warning, this is an advanced feature. Please enter only file and folder paths which can be safely deleted.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.caption); simpleList("Custom Cleanup Targets", placeholder: "No cleanup targets"); Button("Clean selected targets") {}.buttonStyle(.borderedProminent) } }
    private var appearance: some View { VStack(alignment: .leading, spacing: 12) { Picker("Animation speed", selection: $preferences.animationSpeed) { Text("Regular").tag("Regular"); Text("Fast").tag("Fast"); Text("Off").tag("Off") }.pickerStyle(.menu); Picker("Window Switcher · List width", selection: $preferences.listWidth) { Text("Regular").tag("Regular"); Text("Wide").tag("Wide"); Text("Compact").tag("Compact") }.pickerStyle(.menu); Picker("Clipboard History · Item preview size", selection: $preferences.itemPreviewSize) { Text("Full").tag("Full"); Text("Compact").tag("Compact") }.pickerStyle(.menu); HStack { Text(brightness.displayLabel); Spacer(); Slider(value: $preferences.brightness).disabled(!brightness.isAvailable); Text(brightness.isAvailable ? String(format: "%.0f%%", preferences.brightness * 100) : "Unavailable").monospacedDigit() }; HStack { Text("Pulse menubar icon"); Spacer(); Button("Select File") {} }; Divider(); HStack { Text("Menubar system monitoring widgets"); Spacer(); Button("+ Add") {} } } }
    private var help: some View { VStack(alignment: .leading, spacing: 12) { HStack { Text("Support"); Spacer(); Text("support@pulse.local"); Button { NSPasteboard.general.clearContents(); NSPasteboard.general.setString("support@pulse.local", forType: .string) } label: { Image(systemName: "doc.on.doc") }.buttonStyle(.plain) }; HStack { Text("Documentation"); Spacer(); Text("Pulse Help").foregroundStyle(.blue) } } }
    private var developer: some View { VStack(alignment: .leading, spacing: 12) { settingToggle("Window Manager Diagnostics", "Log layout decisions", $preferences.developerDiagnostics); settingToggle("Event Tap Logging", "Log global input events", $preferences.eventTapLogging) } }
    private func settingToggle(_ title: String, _ detail: String, _ value: Binding<Bool>) -> some View { HStack { VStack(alignment: .leading) { Text(title); Text(detail).font(.caption).foregroundStyle(.secondary) }; Spacer(); Toggle("", isOn: value).toggleStyle(.switch).controlSize(.small).labelsHidden() }.padding(14).background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10)) }
    private func simpleSettings(_ title: String, _ detail: String, _ value: Binding<Bool>) -> some View { settingToggle(title, detail, value) }
    private func shortcutRow(_ title: String, _ shortcut: String) -> some View { HStack { Text(title); Spacer(); Text(shortcut).foregroundStyle(.secondary).padding(6).background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 6)) }.padding(12).background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10)) }
    private func simpleList(_ title: String, placeholder: String) -> some View { VStack(alignment: .leading, spacing: 8) { HStack { Text(title).font(.headline); Spacer(); Button("+") {}; Button("−") {} }; Text(placeholder).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(14).background(Color.black.opacity(0.18), in: RoundedRectangle(cornerRadius: 8)) } }
}
