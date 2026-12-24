import SwiftUI
import AppKit
import ApplicationServices

final class RingInteractionState: ObservableObject {
    @Published private(set) var hoveredMetric: MonitorTab?
    private var cursorMetrics = Set<MonitorTab>()

    func setHover(_ metric: MonitorTab, inside: Bool) {
        if inside {
            hoveredMetric = metric
            if cursorMetrics.insert(metric).inserted {
                NSCursor.pointingHand.push()
            }
        } else {
            endHover(metric)
        }
    }

    func endHover(_ metric: MonitorTab) {
        if cursorMetrics.remove(metric) != nil {
            NSCursor.pop()
        }
        if hoveredMetric == metric {
            hoveredMetric = nil
        }
    }

    func reset() {
        for _ in cursorMetrics {
            NSCursor.pop()
        }
        cursorMetrics.removeAll()
        hoveredMetric = nil
    }
}

struct RingGauge: View {
    let title: String
    let symbol: String
    let value: Double
    let tint: Color
    let metric: MonitorTab
    let action: () -> Void
    @ObservedObject var interaction: RingInteractionState
    var isEnabled = true

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                ZStack {
                    if interaction.hoveredMetric == metric {
                        Circle().fill(tint.opacity(0.10))
                    }
                    Circle().stroke(Color.white.opacity(0.16), lineWidth: 5)
                    Circle()
                        .trim(from: 0, to: min(max(value / 100, 0), 1))
                        .stroke(tint.opacity(interaction.hoveredMetric == metric ? 1.0 : 0.92), style: StrokeStyle(lineWidth: interaction.hoveredMetric == metric ? 6 : 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.spring(response: 0.45, dampingFraction: 0.82), value: value)
                    Group {
                        if interaction.hoveredMetric == metric {
                            Text(String(format: "%.0f%%", min(max(value, 0), 100)))
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                                .transition(.opacity.combined(with: .scale(scale: 0.78)))
                        } else {
                            Image(systemName: symbol)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.9))
                                .transition(.opacity.combined(with: .scale(scale: 0.78)))
                        }
                    }
                }
                .frame(width: 56, height: 56)
                .contentShape(Circle())
                Text(title).font(.system(size: 10, weight: .semibold, design: .rounded)).foregroundStyle(.white.opacity(0.68))
            }
        }
        .buttonStyle(.plain)
        .focusable(false)
        .focusEffectDisabled()
        .scaleEffect(interaction.hoveredMetric == metric ? 1.05 : 1.0)
        .animation(.spring(response: 0.22, dampingFraction: 0.80), value: interaction.hoveredMetric == metric)
        .opacity(isEnabled ? 1 : 0.42)
        .disabled(!isEnabled)
        .onHover { inside in
            interaction.setHover(metric, inside: inside)
        }
        .onDisappear { interaction.endHover(metric) }
        .help(String(format: "%.0f%%", value))
    }
}

struct QuickPopoverView: View {
    @ObservedObject var monitor: SystemMonitor
    @ObservedObject var preferences: PreferencesModel
    @ObservedObject var powerService: PowerManagementService
    @ObservedObject var ringInteraction: RingInteractionState
    @ObservedObject var permissionManager: PermissionManager
    let showDetail: () -> Void
    let showPreferences: () -> Void
    private var cpuPercent: Double { monitor.cpu.user + monitor.cpu.system }
    private var memoryPercent: Double { monitor.memory.used / max(monitor.memory.total, 1) * 100 }
    private var diskPercent: Double { monitor.disk.storagePercent }

    var body: some View {
        PulseGlassEffectContainer(spacing: 8) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) { PulseLogoView(size: 24); Text("Pulse").font(.system(size: 18, weight: .bold, design: .rounded)); Spacer(); Image(systemName: "waveform.path.ecg").foregroundStyle(.green) }
                HStack {
                    RingGauge(title: "CPU", symbol: "cpu", value: cpuPercent, tint: .green, metric: .cpu, action: { openMonitoring(tab: .cpu) }, interaction: ringInteraction, isEnabled: preferences.systemMonitoringEnabled)
                    Spacer()
                    RingGauge(title: "MEM", symbol: "memorychip", value: memoryPercent, tint: .green, metric: .memory, action: { openMonitoring(tab: .memory) }, interaction: ringInteraction, isEnabled: preferences.systemMonitoringEnabled)
                    Spacer()
                    RingGauge(title: "DISK", symbol: "server.rack", value: diskPercent, tint: .green, metric: .disk, action: { openMonitoring(tab: .disk) }, interaction: ringInteraction, isEnabled: preferences.systemMonitoringEnabled)
                }
                .padding(.horizontal, 7)
                MetricStrip(monitor: monitor, showsLiveValues: preferences.systemMonitoringEnabled)
                hairline
                VStack(spacing: 0) {
                    ToggleRow(title: "System Monitoring", icon: "", isOn: Binding(get: { preferences.systemMonitoringEnabled }, set: { preferences.systemMonitoringEnabled = $0; $0 ? monitor.start() : monitor.stop() }))
                    ToggleRow(title: "Window Manager", icon: "", isOn: Binding(get: { preferences.windowManagerEnabled }, set: { preferences.windowManagerEnabled = $0 }))
                    ToggleRow(title: "Clipboard History", icon: "", isOn: Binding(get: { preferences.clipboardHistoryEnabled }, set: { preferences.clipboardHistoryEnabled = $0 }))
                    ToggleRow(title: "Keyboard Cleaning", icon: "", isOn: Binding(get: { preferences.keyboardCleaningEnabled }, set: { preferences.keyboardCleaningEnabled = $0 }))
                    ToggleRow(title: "Prevent Sleep", icon: "", isOn: Binding(get: { preferences.preventSleepEnabled }, set: { preferences.preventSleepEnabled = $0; powerService.setPreventSleep($0) }))
                }
                HStack(spacing: 9) { Image(systemName: "moon.fill").foregroundStyle(.white.opacity(0.55)); Slider(value: $preferences.brightness); Image(systemName: "sun.max.fill").foregroundStyle(.white.opacity(0.75)) }.font(.system(size: 11))
                if permissionManager.bannerVisible {
                    hairline
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle").font(.system(size: 26)).foregroundStyle(.white.opacity(0.82))
                        VStack(alignment: .leading, spacing: 7) {
                            Text("Enable Accessibility + Device Control for Pulse.").font(.system(size: 10, design: .rounded)).foregroundStyle(.white.opacity(0.62))
                            Text("On macOS 27+: Privacy & Security → Device Control & Data Access, then relaunch Pulse.").font(.system(size: 9, design: .rounded)).foregroundStyle(.white.opacity(0.48)).lineLimit(2)
                            HStack(spacing: 6) {
                                Button("Grant Permission", action: permissionManager.requestPermissions).buttonStyle(.borderedProminent).tint(.blue).controlSize(.small)
                                if permissionManager.grantAttempted { Button("Relaunch", action: permissionManager.relaunchPulse).buttonStyle(.bordered).controlSize(.small) }
                            }
                        }
                    }
                }
            }
            .padding(14)
            .pulseGlass(cornerRadius: 26, interactive: true)
            HStack { Button(action: showPreferences) { Label("Preferences", systemImage: "gearshape") }.buttonStyle(.plain).focusable(false); Spacer(); Button("Quit") { NSApplication.shared.terminate(nil) }.buttonStyle(.plain).focusable(false) }.font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(.white.opacity(0.72)).padding(.horizontal, 16).frame(height: 46).pulseGlass(cornerRadius: 24, interactive: true)
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.clear)
        .preferredColorScheme(.dark)
        .onAppear { permissionManager.startMonitoring() }
        .onDisappear { ringInteraction.reset(); permissionManager.stopMonitoring() }
    }
    private func openMonitoring(tab: MonitorTab) {
        ringInteraction.reset()
        monitor.selectedTab = tab
        showDetail()
    }
    private var hairline: some View { Rectangle().fill(Color.white.opacity(0.09)).frame(height: 0.5) }
}

struct ToggleRow: View {
    let title: String; let icon: String; @Binding var isOn: Bool
    var body: some View { HStack { Text(title).font(.system(size: 11, design: .rounded)); Spacer(); Toggle("", isOn: $isOn).labelsHidden().toggleStyle(.switch).controlSize(.small) }.padding(.vertical, 6) }
}
