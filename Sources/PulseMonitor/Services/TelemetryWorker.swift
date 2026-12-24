import Foundation

enum MonitorPollingMode {
    case quick
    case detail(MonitorTab)
}

struct TelemetryUpdate {
    var cpu: CPUReading?
    var thermal: ThermalReading?
    var memory: MemoryReading?
    var network: NetworkReading?
    var disk: DiskReading?
    var processes: [ProcessRow]?
    var gpuPercent: Double? = nil
}

final class TelemetryEngine {
    private var cpu = CPUReading()
    private var thermal = ThermalReading()
    private var memory = MemoryReading()
    private var network = NetworkReading()
    private var disk = DiskReading()
    private var previousCPU: (user: UInt64, system: UInt64, idle: UInt64, total: UInt64)?
    private var previousPerCore: [(user: UInt64, system: UInt64, idle: UInt64, total: UInt64)] = []
    private var previousAggregateCPU: (user: UInt64, system: UInt64, idle: UInt64, total: UInt64)?
    private var previousNet: (in: UInt64, out: UInt64, date: Date)?
    private var previousDisk: (read: UInt64, write: UInt64, readTime: UInt64, writeTime: UInt64, date: UInt64)?
    var internetPlanMbps = 100.0

    init() {
        ThermalService.initialize()
    }

    deinit {
        ThermalService.shutdown()
    }

    func sample(_ mode: MonitorPollingMode) -> TelemetryUpdate {
        autoreleasepool {
            switch mode {
            case .quick:
                cpu = CPUService.readAggregate(previous: &previousAggregateCPU, old: cpu)
                memory = MemoryService.read(old: memory)
                disk = DiskService.read(previous: &previousDisk, old: disk)
                network = NetworkService.read(previous: &previousNet, old: network, maxBitsPerSecond: internetPlanMbps * 1_000_000)
                let gpu = GPUService.read()
                return TelemetryUpdate(cpu: cpu, memory: memory, network: network, disk: disk, gpuPercent: gpu)
            case .detail(let tab):
                switch tab {
                case .cpu:
                    cpu = CPUService.readAggregate(previous: &previousAggregateCPU, old: cpu)
                    return TelemetryUpdate(cpu: cpu, processes: ProcessCollector.read())
                case .memory:
                    memory = MemoryService.read(old: memory)
                    return TelemetryUpdate(memory: memory, processes: ProcessCollector.readMemory())
                case .network:
                    network = NetworkService.read(previous: &previousNet, old: network)
                    return TelemetryUpdate(network: network)
                case .disk:
                    disk = DiskService.read(previous: &previousDisk, old: disk)
                    return TelemetryUpdate(disk: disk)
                case .stats:
                    cpu = CPUService.read(previous: &previousCPU, previousPerCore: &previousPerCore, old: cpu)
                    thermal = ThermalService.read(old: thermal)
                    return TelemetryUpdate(cpu: cpu, thermal: thermal, gpuPercent: GPUService.read())
                }
            }
        }
    }
}
