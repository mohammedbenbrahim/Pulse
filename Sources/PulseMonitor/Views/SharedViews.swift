import SwiftUI
import AppKit

func pulseLogoImage(size: CGFloat = 24) -> NSImage? {
    guard let url = Bundle.main.url(forResource: "pulse-logo", withExtension: "svg"),
          let image = NSImage(contentsOf: url) else { return nil }
    image.size = NSSize(width: size, height: size)
    image.isTemplate = false
    return image
}

struct PulseLogoView: View {
    var size: CGFloat = 24

    var body: some View {
        Group {
            if let image = pulseLogoImage(size: size) {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: "waveform.path.ecg")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .padding(size * 0.18)
                    .foregroundStyle(.blue)
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Pulse")
    }
}

func formatBinaryBytes(_ bytes: Double) -> String {
    let units = ["B", "KB", "MB", "GB", "TB"]
    var value = max(0, bytes)
    var index = 0
    while value >= 1024 && index < units.count - 1 { value /= 1024; index += 1 }
    return index == 0 ? String(format: "%.0f %@", value, units[index]) : String(format: "%.2f %@", value, units[index])
}

func formatRate(_ bytesPerSecond: Double) -> String { formatBinaryBytes(bytesPerSecond) + "/s" }

struct VisualEffectView: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = 20
        view.layer?.masksToBounds = true
        view.layer?.backgroundColor = NSColor.clear.cgColor
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = .active
        nsView.wantsLayer = true
        nsView.layer?.cornerRadius = 20
        nsView.layer?.masksToBounds = true
        nsView.layer?.backgroundColor = NSColor.clear.cgColor
    }
}

struct PulseGlassModifier: ViewModifier {
    let cornerRadius: CGFloat
    let interactive: Bool
    let tint: Color?
    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    VisualEffectView(material: .hudWindow, blendingMode: .behindWindow)
                    if let tint { tint.opacity(0.07) }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 0.5))
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

extension View {
    func pulseGlass(cornerRadius: CGFloat = 18, interactive: Bool = false, tint: Color? = nil) -> some View {
        modifier(PulseGlassModifier(cornerRadius: cornerRadius, interactive: interactive, tint: tint))
    }
}

struct PulseGlassEffectContainer<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: Content
    init(spacing: CGFloat = 10, @ViewBuilder content: () -> Content) { self.spacing = spacing; self.content = content() }
    var body: some View { VStack(spacing: spacing) { content } }
}

struct GlassCard<Content: View>: View {
    let title: String?
    @ViewBuilder let content: Content

    init(title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Text(title.uppercased())
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(0.7)
                    .foregroundStyle(.white.opacity(0.5))
            }
            content
        }
        .padding(12)
        .pulseGlass(cornerRadius: 14)
    }
}

struct CardHeader: View {
    let icon: String
    let title: String
    let detail: String
    var tint: Color = .white

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 17)
            Text(title)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.86))
            Spacer()
            Text(detail)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(.white.opacity(0.72))
                .monospacedDigit()
        }
    }
}

struct BarChartView: View {
    let values: [Double]
    var color: Color = .cyan
    var secondary: [Double]? = nil
    var secondaryColor: Color = .blue
    var scaleLimit: Double? = nil

    private var samples: [Double] { Array(Array(repeating: 0.0, count: max(0, 60 - values.count)) + values.suffix(60)) }
    private var secondarySamples: [Double] { Array(Array(repeating: 0.0, count: max(0, 60 - (secondary?.count ?? 0))) + (secondary ?? []).suffix(60)) }
    private var scale: Double { max(scaleLimit ?? max(samples.max() ?? 1, secondarySamples.max() ?? 1), 1) }

    var body: some View {
        GeometryReader { geo in
            Canvas { context, size in
                for row in 1...4 {
                    let y = size.height * CGFloat(row) / 5
                    var line = Path(); line.move(to: CGPoint(x: 0, y: y)); line.addLine(to: CGPoint(x: size.width, y: y))
                    context.stroke(line, with: .color(Color.white.opacity(0.08)), style: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
                }
                let gap: CGFloat = 1.7
                let width = max(1.5, (size.width - gap * CGFloat(samples.count - 1)) / CGFloat(samples.count))
                for (index, value) in samples.enumerated() {
                    let secondaryValue = secondary == nil ? 0 : secondarySamples[index]
                    let lower = max(0, min(value, scale)); let upper = max(0, min(secondaryValue, scale - lower))
                    let opacity = 0.35 + (value / scale) * 0.65
                    let x = CGFloat(index) * (width + gap)
                    let lowerHeight = max(1.5, size.height * lower / scale)
                    let upperHeight = max(1.5, size.height * upper / scale)
                    if secondary != nil {
                        let upperRect = CGRect(x: x, y: size.height - lowerHeight - upperHeight, width: width, height: upperHeight)
                        context.fill(Path(roundedRect: upperRect, cornerRadius: 1.5), with: .color(color.opacity(opacity)))
                    }
                    let lowerRect = CGRect(x: x, y: size.height - lowerHeight, width: width, height: lowerHeight)
                    context.fill(Path(roundedRect: lowerRect, cornerRadius: 1.5), with: .color((secondary == nil ? color : secondaryColor).opacity(opacity)))
                }
            }
        }
        .frame(height: 66)
    }
}

struct ScaleLabels: View {
    let peak: Double
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach([1.0, 0.75, 0.5, 0.25], id: \.self) { fraction in
                Text(String(format: "%.2f%%", peak * fraction))
                    .font(.system(size: 8, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.42))
            }
        }
        .frame(width: 36, alignment: .leading)
    }
}

struct MetricHeader: View {
    let label: String
    let value: String
    var color: Color = .white
    var body: some View {
        HStack {
            Text(label).foregroundStyle(.white.opacity(0.55))
            Spacer()
            Text(value).foregroundStyle(color)
        }
        .font(.system(size: 11, weight: .medium, design: .monospaced))
        .monospacedDigit()
    }
}

struct MetricStrip: View {
    @ObservedObject var monitor: SystemMonitor
    var showsLiveValues = true
    private var cpu: Double { min(100, max(0, monitor.cpu.user + monitor.cpu.system)) }
    private var ram: Double { min(100, max(0, monitor.memory.used / max(monitor.memory.total, 1) * 100)) }
    var body: some View {
        HStack(spacing: 0) {
            metric("CPU", showsLiveValues ? String(format: "%.0f%%", cpu) : "—", .green)
            metric("GPU", showsLiveValues ? (monitor.gpuPercent.map { String(format: "%.0f%%", $0) } ?? "—") : "—", .green)
            metric("RAM", showsLiveValues ? String(format: "%.0f%%", ram) : "—", .green)
            metric("NET", showsLiveValues ? String(format: "%.0f%%", monitor.network.percent) : "—", .blue)
            metric("DISK", showsLiveValues ? String(format: "%.0f%%", monitor.disk.storagePercent) : "—", .blue)
        }
        .padding(.vertical, 7)
        .background(Color.white.opacity(0.06), in: Capsule(style: .continuous))
    }
    private func metric(_ label: String, _ value: String, _ color: Color) -> some View { VStack(spacing: 2) { Text(value).font(.system(size: 11, weight: .semibold, design: .monospaced)).monospacedDigit().foregroundStyle(color); Text(label).font(.system(size: 8, weight: .bold, design: .rounded)).foregroundStyle(.white.opacity(0.45)) }.frame(maxWidth: .infinity) }
}

struct SegmentedTabBar: View {
    @ObservedObject var monitor: SystemMonitor
    @Namespace private var tabAnimation

    var body: some View {
        HStack(spacing: 2) {
            ForEach(MonitorTab.allCases) { tab in
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) { monitor.selectedTab = tab }
                } label: {
                    Text(tab.rawValue)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(monitor.selectedTab == tab ? .white : Color.white.opacity(0.75))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background {
                            if monitor.selectedTab == tab {
                                Capsule(style: .continuous)
                                    .fill(LinearGradient(colors: [Color(red: 0.04, green: 0.40, blue: 1.0), Color(red: 0, green: 0.32, blue: 0.88)], startPoint: .top, endPoint: .bottom))
                                    .matchedGeometryEffect(id: "active-tab", in: tabAnimation)
                            }
                        }
                }
                .buttonStyle(.plain)
                .focusable(false)
            }
        }
        .padding(3)
        .background(Color.white.opacity(0.07), in: Capsule(style: .continuous))
        .overlay(Capsule(style: .continuous).stroke(Color.white.opacity(0.09), lineWidth: 0.5))
    }
}

struct SearchCapsule: View {
    @Binding var text: String
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.42))
            TextField("Search process", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 11, design: .rounded))
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .pulseGlass(cornerRadius: 22, interactive: true)
    }
}
