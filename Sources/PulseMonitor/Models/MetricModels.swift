import Foundation
import AppKit

enum MonitorTab: String, CaseIterable, Identifiable { case cpu = "CPU", memory = "Mem", network = "Net", disk = "Disk", stats = "Stats"; var id: String { rawValue } }
struct CPUReading { var user = 0.0; var system = 0.0; var perCore: [Double] = []; var perCoreHistory: [[Double]] = []; var history: [Double] = []; var eCoreCount = 0; var pCoreCount = 0 }
struct ThermalReading { var cpu = 0.0; var gpu = 0.0; var cpuAvailable = false; var gpuAvailable = false; var thermalState = "Nominal"; var cpuHistory: [Double] = []; var gpuHistory: [Double] = [] }
struct MemoryReading {
    /// All memory values are GiB (2^30 bytes), matching Activity Monitor's binary display.
    var used = 0.0
    var total = 16.0
    var app = 0.0
    var wired = 0.0
    var active = 0.0
    var compressed = 0.0
    var cached = 0.0
    var swapUsed = 0.0
    var swapTotal = 0.0
    var pressureLevel: Int32 = 1
    var pressurePercent = 0.0
    var history: [Double] = []
}
struct NetworkReading { var upload = 0.0; var download = 0.0; var uploadTotal = 0.0; var downloadTotal = 0.0; var percent = 0.0; var interfaceName = "en0"; var ipAddress = "—"; var uploadHistory: [Double] = []; var downloadHistory: [Double] = [] }
struct DiskReading { var read = 0.0; var write = 0.0; var used = 0.0; var capacity = 1.0; var storagePercent = 0.0; var ioBusyPercent = 0.0; var readHistory: [Double] = []; var writeHistory: [Double] = [] }
struct ProcessRow: Identifiable {
    let id: Int32
    let name: String
    let cpu: Double
    let memory: Double
    let children: Int
    let childNames: [String]
    let icon: NSImage?
}

extension Array where Element == Double {
    func appending(_ value: Double, limit: Int = 60) -> [Double] { Array((self + [value]).suffix(limit)) }
    var average: Double { isEmpty ? 0 : reduce(0, +) / Double(count) }
    var maximum: Double { self.max() ?? 0 }
}
