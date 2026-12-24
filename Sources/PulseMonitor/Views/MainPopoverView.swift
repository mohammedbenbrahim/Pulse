import SwiftUI

struct MainPopoverView: View {
    @ObservedObject var monitor: SystemMonitor

    var body: some View {
        ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                        Image(systemName: "waveform.path.ecg")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.blue)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Pulse")
                                .font(.system(size: 17, weight: .bold, design: .rounded))
                            Text(monitor.chipName)
                                .font(.system(size: 10, weight: .medium, design: .rounded))
                                .foregroundStyle(.white.opacity(0.48))
                        }
                        Spacer()
                        Button { NSApplication.shared.terminate(nil) } label: {
                            Image(systemName: "power")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.45))
                                .padding(7)
                                .background(Color.black.opacity(0.2), in: Circle())
                        }
                        .buttonStyle(.plain)
                        }
                        MetricStrip(monitor: monitor)
                        SegmentedTabBar(monitor: monitor)
                    }
                    .padding(12)
                    .pulseGlass(cornerRadius: 22)

                    Group {
                        switch monitor.selectedTab {
                        case .stats: StatsView(monitor: monitor)
                        case .cpu: CPUProcessView(monitor: monitor)
                        case .memory: MemView(monitor: monitor)
                        case .network: NetView(monitor: monitor)
                        case .disk: DiskView(monitor: monitor)
                        }
                    }

                    HStack {
                        Circle().fill(monitor.isPolling ? .green : .gray).frame(width: 5, height: 5)
                        Text(monitor.isPolling ? "Live monitoring" : "Paused")
                        Spacer()
                        Button("Quit") { NSApplication.shared.terminate(nil) }
                            .buttonStyle(.plain)
                    }
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.38))
                    .padding(.top, 2)
                }
                .padding(12)
            }
            .scrollIndicators(.hidden)
        .background(Color.clear)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .preferredColorScheme(.dark)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: monitor.selectedTab) { _, newTab in monitor.setDetailTab(newTab) }
    }
}

struct StatsView: View {
    @ObservedObject var monitor: SystemMonitor

    private var eCoreCount: Int { monitor.cpu.eCoreCount > 0 ? monitor.cpu.eCoreCount : min(4, monitor.cpu.perCore.count) }
    private var pCoreCount: Int { monitor.cpu.pCoreCount > 0 ? monitor.cpu.pCoreCount : max(0, monitor.cpu.perCore.count - eCoreCount) }
    private var cpuAverage: Double { monitor.cpu.history.average }
    private var cpuMaximum: Double { max(monitor.cpu.history.maximum, 25) }

    var body: some View {
        VStack(spacing: 10) {
            GlassCard {
                CardHeader(icon: "cpu", title: monitor.chipName, detail: "OVERVIEW", tint: .blue)
                MetricHeader(label: "Usage", value: String(format: "Sys: %d%%  |  Usr: %d%%", Int(monitor.cpu.system), Int(monitor.cpu.user)), color: .white)
                HStack(spacing: 5) {
                    ScaleLabels(peak: cpuMaximum)
                    BarChartView(values: monitor.cpu.history.map { $0 * max(monitor.cpu.user, 1) / max(monitor.cpu.user + monitor.cpu.system, 1) }, color: .blue, secondary: monitor.cpu.history.map { $0 * max(monitor.cpu.system, 1) / max(monitor.cpu.user + monitor.cpu.system, 1) }, secondaryColor: Color(red: 0.12, green: 0.56, blue: 1))
                }
                HStack {
                    Text("System").foregroundStyle(.blue)
                    Text("User").foregroundStyle(Color(red: 0.12, green: 0.56, blue: 1))
                    Spacer()
                    Text(String(format: "Avg %.1f%%", cpuAverage)).foregroundStyle(.white.opacity(0.42))
                }.font(.system(size: 9, design: .monospaced)).monospacedDigit()
            }

            GlassCard {
                CardHeader(icon: "thermometer.medium", title: "Temperature", detail: monitor.thermal.cpuAvailable ? String(format: "Avg: %.1f°C  |  Max: %.1f°C", monitor.thermal.cpuHistory.average, monitor.thermal.cpuHistory.maximum) : "Temp unavailable", tint: .orange)
                if monitor.thermal.cpuAvailable { BarChartView(values: monitor.thermal.cpuHistory, color: Color(red: 0.77, green: 0.32, blue: 0), secondaryColor: .orange) }
                else { Text("Temp unavailable · Thermal pressure: \(monitor.thermal.thermalState)").font(.system(size: 10, design: .monospaced)).foregroundStyle(.white.opacity(0.55)).frame(height: 66, alignment: .center) }
            }

            GlassCard {
                HStack(spacing: 14) {
                    Label("E-cores: \(eCoreCount)", systemImage: "circle.fill").foregroundStyle(Color(red: 0, green: 0.83, blue: 0.67))
                    Label("P-cores: \(pCoreCount)", systemImage: "circle.fill").foregroundStyle(Color(red: 0.42, green: 0.39, blue: 1))
                }.font(.system(size: 10, weight: .semibold, design: .rounded))
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(Array(monitor.cpu.perCore.enumerated()), id: \.offset) { index, value in
                        let isECore = index < eCoreCount
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(isECore ? "E\(index + 1)" : "P\(index - eCoreCount + 1)")
                                Spacer()
                                Text(String(format: "%.0f%%", value)).monospacedDigit()
                            }.font(.system(size: 10, weight: .bold, design: .monospaced))
                            BarChartView(values: index < monitor.cpu.perCoreHistory.count ? monitor.cpu.perCoreHistory[index] : [], color: isECore ? .teal : .purple)
                        }
                        .padding(8)
                        .background(Color.black.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                }
            }

            GlassCard {
                CardHeader(icon: "cube", title: "GPU", detail: "TEMPERATURE", tint: .purple)
                MetricHeader(label: "GPU", value: monitor.thermal.gpuAvailable ? String(format: "%.1f°C / %.1f°C", monitor.thermal.gpuHistory.average, monitor.thermal.gpuHistory.maximum) : "—", color: .orange)
                if monitor.thermal.gpuAvailable { BarChartView(values: monitor.thermal.gpuHistory, color: .orange) }
                else { Text("Temp unavailable · Thermal pressure: \(monitor.thermal.thermalState)").font(.system(size: 10, design: .monospaced)).foregroundStyle(.white.opacity(0.55)).frame(height: 66, alignment: .center) }
            }
        }
    }
}
