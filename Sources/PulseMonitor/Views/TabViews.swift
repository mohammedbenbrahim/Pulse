import SwiftUI

struct CPUProcessView: View {
    @ObservedObject var monitor: SystemMonitor
    var body: some View {
        VStack(spacing: 10) {
            GlassCard {
                CardHeader(icon: "chart.bar.fill", title: "CPU usage", detail: String(format: "Peak %.1f%%", monitor.cpu.history.maximum), tint: .blue)
                HStack(spacing: 5) {
                    ScaleLabels(peak: max(monitor.cpu.history.maximum, 25))
                    BarChartView(values: monitor.cpu.history, color: Color(red: 0.10, green: 0.56, blue: 1))
                }
            }
            SearchCapsule(text: Binding(get: { monitor.processQuery }, set: { monitor.processQuery = $0 }))
            GlassCard(title: "Running processes") {
                ForEach(Array(filteredProcesses.enumerated()), id: \.element.id) { index, process in
                    HStack(spacing: 8) {
                        Button {
                            if process.children > 0 { if monitor.expandedProcessIDs.contains(process.id) { monitor.expandedProcessIDs.remove(process.id) } else { monitor.expandedProcessIDs.insert(process.id) } }
                        } label: {
                            Image(systemName: process.children > 0 ? (monitor.expandedProcessIDs.contains(process.id) ? "chevron.down" : "chevron.right") : "circle.fill")
                            .font(.system(size: process.children > 0 ? 9 : 4, weight: .bold))
                            .foregroundStyle(.white.opacity(0.38))
                            .frame(width: 11)
                        }.buttonStyle(.plain)
                        processIcon(process)
                        Text(process.name).lineLimit(1)
                        if process.children > 0 {
                            Text("+ \(process.children)")
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.55))
                                .padding(.horizontal, 5).padding(.vertical, 3)
                                .background(Color.black.opacity(0.24), in: Capsule())
                        }
                        Spacer()
                        Text(String(format: "%.2f %%", process.cpu))
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.82))
                            .monospacedDigit()
                    }
                    .font(.system(size: 11, design: .rounded))
                    .padding(.vertical, 6)
                    if index < filteredProcesses.count - 1 { Divider().overlay(Color.white.opacity(0.06)) }
                    if monitor.expandedProcessIDs.contains(process.id) {
                        ForEach(process.childNames, id: \.self) { child in
                            HStack { Spacer().frame(width: 28); Image(systemName: "arrow.turn.down.right").foregroundStyle(.white.opacity(0.3)); Text(child).foregroundStyle(.white.opacity(0.5)); Spacer() }.font(.system(size: 10, design: .rounded)).padding(.vertical, 3)
                        }
                    }
                }
            }
        }
    }
    private var filteredProcesses: [ProcessRow] {
        monitor.processes.filter { monitor.processQuery.isEmpty || $0.name.localizedCaseInsensitiveContains(monitor.processQuery) }
    }
    private func processIcon(_ process: ProcessRow) -> some View {
        let icon = process.name.localizedCaseInsensitiveContains("Pulse") ? NSApp.applicationIconImage : process.icon
        return Group { if let icon { Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit) } else { Image(systemName: "app.fill").foregroundStyle(.blue) } }
            .frame(width: 20, height: 20).background(Color.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 5)).clipShape(RoundedRectangle(cornerRadius: 5))
    }
}

struct MemView: View {
    @ObservedObject var monitor: SystemMonitor
    var body: some View {
        VStack(spacing: 10) {
            GlassCard {
                CardHeader(icon: "memorychip", title: "Memory pressure", detail: String(format: "Physical: %.2f / %.2f GB", monitor.memory.used, monitor.memory.total), tint: pressureColor)
                HStack(spacing: 5) {
                    ScaleLabels(peak: 100)
                    BarChartView(values: monitor.memory.history, color: pressureColor, scaleLimit: 100)
                }
                ProgressView(value: monitor.memory.pressurePercent, total: 100).tint(pressureColor)
                HStack { Text(pressureLabel); Spacer(); Text(String(format: "Pressure %.0f%%", monitor.memory.pressurePercent)).monospacedDigit() }.font(.system(size: 10, design: .monospaced)).foregroundStyle(pressureColor)
            }
            GlassCard(title: "Memory breakdown") {
                breakdown("App", monitor.memory.app, .blue)
                breakdown("Wired", monitor.memory.wired, .pink)
                breakdown("Compressed", monitor.memory.compressed, .orange)
                breakdown("Cached", monitor.memory.cached, .teal)
                breakdown("Swap Used", monitor.memory.swapUsed, .purple)
            }
            GlassCard(title: "Top memory processes") {
                if topMemoryProcesses.isEmpty {
                    Text("Collecting process memory…")
                        .font(.system(size: 10, design: .rounded))
                        .foregroundStyle(.white.opacity(0.45))
                } else {
                    ForEach(topMemoryProcesses) { process in
                        HStack { processIcon(process, color: .teal); Text(process.name).lineLimit(1); Spacer(); Text(String(format: "%.0f MB", process.memory)).monospacedDigit().foregroundStyle(.white.opacity(0.7)) }.font(.system(size: 11, design: .rounded)).padding(.vertical, 4)
                    }
                }
            }
        }
    }
    private var topMemoryProcesses: [ProcessRow] { Array(monitor.processes.sorted { $0.memory > $1.memory }.prefix(5)) }
    private func breakdown(_ name: String, _ value: Double, _ color: Color) -> some View {
        HStack { Circle().fill(color).frame(width: 6); Text(name); Spacer(); Text(String(format: "%.2f GB", value)).monospacedDigit().foregroundStyle(.white.opacity(0.65)) }.font(.system(size: 11, design: .rounded)).padding(.vertical, 3)
    }
    private var pressureLabel: String { switch monitor.memory.pressureLevel { case 4: return "Critical"; case 2: return "Warning"; default: return "Normal" } }
    private var pressureColor: Color { switch monitor.memory.pressureLevel { case 4: return .red; case 2: return .yellow; default: return .green } }
    private func processIcon(_ process: ProcessRow, color: Color) -> some View {
        Group { if let icon = process.icon { Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit) } else { Image(systemName: "app.fill").foregroundStyle(color) } }
            .frame(width: 16, height: 16).clipShape(RoundedRectangle(cornerRadius: 4))
    }
}

struct NetView: View {
    @ObservedObject var monitor: SystemMonitor
    var body: some View {
        VStack(spacing: 10) {
            GlassCard {
                CardHeader(icon: "network", title: "Network", detail: monitor.network.interfaceName, tint: .cyan)
                HStack { Label(formatRate(monitor.network.download), systemImage: "arrow.down").foregroundStyle(.cyan); Spacer(); Text(String(format: "%.0f%%", monitor.network.percent)).foregroundStyle(.white.opacity(0.65)); Spacer(); Label(formatRate(monitor.network.upload), systemImage: "arrow.up").foregroundStyle(.orange) }.font(.system(size: 10, design: .monospaced)).monospacedDigit()
                BarChartView(values: monitor.network.downloadHistory, color: .cyan, secondary: monitor.network.uploadHistory, secondaryColor: .orange)
            }
            GlassCard {
                CardHeader(icon: "wifi", title: "Active interface", detail: monitor.network.ipAddress, tint: .cyan)
                HStack { Text("Downloaded"); Spacer(); Text(formatBinaryBytes(monitor.network.downloadTotal)).monospacedDigit() }.font(.system(size: 11, design: .rounded)).foregroundStyle(.white.opacity(0.65))
                HStack { Text("Uploaded"); Spacer(); Text(formatBinaryBytes(monitor.network.uploadTotal)).monospacedDigit() }.font(.system(size: 11, design: .rounded)).foregroundStyle(.white.opacity(0.65))
            }
        }
    }
}

struct DiskView: View {
    @ObservedObject var monitor: SystemMonitor
    var body: some View {
        VStack(spacing: 10) {
            GlassCard {
                CardHeader(icon: "internaldrive", title: "Disk I/O", detail: "READ / WRITE", tint: .orange)
                HStack { Text("Read " + formatRate(monitor.disk.read)).foregroundStyle(.cyan); Spacer(); Text("Write " + formatRate(monitor.disk.write)).foregroundStyle(.orange) }.font(.system(size: 10, design: .monospaced)).monospacedDigit()
                BarChartView(values: monitor.disk.readHistory, color: .cyan, secondary: monitor.disk.writeHistory, secondaryColor: .orange)
            }
            GlassCard {
                CardHeader(icon: "internaldrive.fill", title: "Internal storage", detail: "CAPACITY", tint: .orange)
                let usedGB = monitor.disk.used / 1e9
                let capacityGB = monitor.disk.capacity / 1e9
                HStack { Text("Used"); Spacer(); Text(String(format: "%.0f / %.0f GB", usedGB, capacityGB)).monospacedDigit() }.font(.system(size: 11, design: .rounded)).foregroundStyle(.white.opacity(0.7))
                HStack { Text("Storage"); Spacer(); Text(String(format: "%.1f%%", monitor.disk.storagePercent)).monospacedDigit() }.font(.system(size: 10, design: .monospaced)).foregroundStyle(.white.opacity(0.55))
                ProgressView(value: monitor.disk.used, total: max(monitor.disk.capacity, 1)).tint(.orange)
                HStack { Text("I/O Busy"); Spacer(); Text(String(format: "%.1f%%", monitor.disk.ioBusyPercent)).monospacedDigit() }.font(.system(size: 10, design: .monospaced)).foregroundStyle(.white.opacity(0.55))
            }
            GlassCard(title: "Top I/O processes") {
                ForEach(monitor.processes.prefix(5)) { process in
                    HStack { Image(systemName: "app.fill").foregroundStyle(.orange); Text(process.name); Spacer(); Text("—").foregroundStyle(.white.opacity(0.4)) }.font(.system(size: 11, design: .rounded)).padding(.vertical, 4)
                }
            }
        }
    }
}
