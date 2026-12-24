import SwiftUI
import AppKit
import Darwin
import IOKit
import IOKit.storage

@MainActor final class SystemMonitor: ObservableObject {
    @Published var cpu = CPUReading(); @Published var thermal = ThermalReading(); @Published var memory = MemoryReading()
    @Published var network = NetworkReading(); @Published var disk = DiskReading(); @Published var processes: [ProcessRow] = []; @Published var gpuPercent: Double?
    @Published var selectedTab: MonitorTab = .stats; @Published var processQuery = ""; @Published var expandedProcessIDs: Set<Int32> = []
    @Published var chipName = "Apple Silicon"; @Published var isPolling = false
    @Published private(set) var pollingMode: MonitorPollingMode?
    private let pollingQueue = DispatchQueue(label: "com.pulse.telemetry", qos: .utility)
    private let worker = TelemetryEngine()
    private var timer: DispatchSourceTimer?
    private var updateInterval: DispatchTimeInterval = .seconds(2)

    func setPollingMode(_ mode: MonitorPollingMode?) {
        timer?.setEventHandler {}
        timer?.cancel()
        timer = nil
        pollingMode = mode
        guard let mode else { isPolling = false; return }
        isPolling = true
        let source = DispatchSource.makeTimerSource(queue: pollingQueue)
        source.schedule(deadline: .now(), repeating: updateInterval, leeway: .milliseconds(300))
        source.setEventHandler { [weak self] in
            guard let self else { return }
            let update = self.worker.sample(mode)
            DispatchQueue.main.async { [weak self] in self?.apply(update) }
        }
        timer = source
        source.resume()
    }

    func start() { setPollingMode(.quick) }
    func stop() { setPollingMode(nil) }
    func setDetailTab(_ tab: MonitorTab) { if pollingMode != nil { setPollingMode(.detail(tab)) } }
    func setInternetPlanMbps(_ value: Double) { worker.internetPlanMbps = max(value, 0) }
    func setUpdateFrequency(_ value: String) {
        switch value {
        case "1s": updateInterval = .seconds(1)
        case "5s": updateInterval = .seconds(5)
        case "10s": updateInterval = .seconds(10)
        default: updateInterval = .seconds(2)
        }
        if let mode = pollingMode { setPollingMode(mode) }
    }

    private func apply(_ update: TelemetryUpdate) {
        if let cpu = update.cpu { self.cpu = cpu; chipName = CPUService.chipName }
        if let thermal = update.thermal { self.thermal = thermal }
        if let memory = update.memory { self.memory = memory; print(memory.debugSnapshot) }
        if let network = update.network { self.network = network }
        if let disk = update.disk { self.disk = disk }
        if let processes = update.processes { self.processes = processes }
        if let gpuPercent = update.gpuPercent { self.gpuPercent = gpuPercent }
    }
}

enum CPUService {
    static var chipName: String { sysctlString("machdep.cpu.brand_string") ?? sysctlString("hw.model") ?? "Mac CPU" }
    static var eCoreCount: Int { sysctlInt("hw.perflevel0.physicalcpu") ?? 0 }
    static var pCoreCount: Int { sysctlInt("hw.perflevel1.physicalcpu") ?? ProcessInfo.processInfo.activeProcessorCount }
    static func read(previous: inout (user: UInt64, system: UInt64, idle: UInt64, total: UInt64)?, previousPerCore: inout [(user: UInt64, system: UInt64, idle: UInt64, total: UInt64)], old: CPUReading) -> CPUReading {
        var stats = host_cpu_load_info(); var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { $0 }, &count) }
        guard result == KERN_SUCCESS else { return old }
        let u = UInt64(stats.cpu_ticks.0), s = UInt64(stats.cpu_ticks.1), i = UInt64(stats.cpu_ticks.2), total = u + s + i + UInt64(stats.cpu_ticks.3)
        let du = Double(u &- (previous?.user ?? u)), ds = Double(s &- (previous?.system ?? s)), di = Double(i &- (previous?.idle ?? i)), dt = max(du + ds + di, 1)
        previous = (u, s, i, total); let user = du / dt * 100, system = ds / dt * 100, combined = user + system
        let coreSamples = readPerCore(previous: &previousPerCore, old: old.perCoreHistory)
        return CPUReading(user: user, system: system, perCore: coreSamples.values, perCoreHistory: coreSamples.histories, history: old.history.appending(combined), eCoreCount: eCoreCount, pCoreCount: pCoreCount)
    }
    static func readAggregate(previous: inout (user: UInt64, system: UInt64, idle: UInt64, total: UInt64)?, old: CPUReading) -> CPUReading {
        var stats = host_cpu_load_info(); var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { $0 }, &count) }
        guard result == KERN_SUCCESS else { return old }
        let userTicks = UInt64(stats.cpu_ticks.0), systemTicks = UInt64(stats.cpu_ticks.1), idleTicks = UInt64(stats.cpu_ticks.2), total = userTicks + systemTicks + idleTicks + UInt64(stats.cpu_ticks.3)
        let user = Double(userTicks &- (previous?.user ?? userTicks)), system = Double(systemTicks &- (previous?.system ?? systemTicks)), idle = Double(idleTicks &- (previous?.idle ?? idleTicks))
        previous = (userTicks, systemTicks, idleTicks, total)
        let divisor = max(user + system + idle, 1)
        let userPercent = user / divisor * 100; let systemPercent = system / divisor * 100; let combined = userPercent + systemPercent
        return CPUReading(user: userPercent, system: systemPercent, perCore: old.perCore, perCoreHistory: old.perCoreHistory, history: old.history.appending(combined), eCoreCount: eCoreCount, pCoreCount: pCoreCount)
    }
    private static func sysctlInt(_ key: String) -> Int? { var value: Int32 = 0; var size = MemoryLayout<Int32>.size; guard sysctlbyname(key, &value, &size, nil, 0) == 0 else { return nil }; return Int(value) }
    private static func readPerCore(previous: inout [(user: UInt64, system: UInt64, idle: UInt64, total: UInt64)], old: [[Double]]) -> (values: [Double], histories: [[Double]]) {
        var processorInfo: processor_info_array_t?
        var processorCount: natural_t = 0
        var messageCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &processorCount, &processorInfo, &messageCount) == KERN_SUCCESS, let info = processorInfo else { return ([], old) }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(messageCount) * vm_size_t(MemoryLayout<integer_t>.size)) }
        var values: [Double] = []; var histories: [[Double]] = []
        for index in 0..<Int(processorCount) {
            let offset = index * Int(CPU_STATE_MAX)
            let user = UInt64(info[offset + Int(CPU_STATE_USER)])
            let system = UInt64(info[offset + Int(CPU_STATE_SYSTEM)])
            let idle = UInt64(info[offset + Int(CPU_STATE_IDLE)])
            let nice = UInt64(info[offset + Int(CPU_STATE_NICE)])
            let total = user + system + idle + nice
            let prior = index < previous.count ? previous[index] : (user: user, system: system, idle: idle, total: total)
            let deltaUser = user >= prior.user ? user - prior.user : 0
            let deltaSystem = system >= prior.system ? system - prior.system : 0
            let deltaIdle = idle >= prior.idle ? idle - prior.idle : 0
            let priorNice = prior.total >= prior.user + prior.system + prior.idle ? prior.total - prior.user - prior.system - prior.idle : 0
            let deltaNice = nice >= priorNice ? nice - priorNice : 0
            let deltaTotal = max(1, deltaUser + deltaSystem + deltaIdle + deltaNice)
            let value = Double(deltaUser + deltaSystem) / Double(deltaTotal) * 100
            values.append(value); histories.append((index < old.count ? old[index] : []).appending(value))
            if index < previous.count { previous[index] = (user, system, idle, total) } else { previous.append((user, system, idle, total)) }
        }
        return (values, histories)
    }
    private static func sysctlString(_ key: String) -> String? { var size = 0; guard sysctlbyname(key, nil, &size, nil, 0) == 0 else { return nil }; var value = [CChar](repeating: 0, count: size); guard sysctlbyname(key, &value, &size, nil, 0) == 0 else { return nil }; return String(cString: value) }
}

enum GPUService {
    static func read() -> Double? {
        for className in ["IOAccelerator", "AGXAccelerator", "IOGPU"] {
            guard let matching = IOServiceMatching(className) else { continue }
            var iterator: io_iterator_t = 0
            guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(iterator) }
            while true {
                let service = IOIteratorNext(iterator)
                if service == 0 { break }
                defer { IOObjectRelease(service) }
                guard let property = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any] else { continue }
                if let value = property["Device Utilization %"] as? NSNumber { return min(100, max(0, value.doubleValue)) }
                if let value = property["Renderer Utilization %"] as? NSNumber { return min(100, max(0, value.doubleValue)) }
            }
        }
        return nil
    }
}

enum MemoryService {
    private static let bytesPerGiB = 1_073_741_824.0
    private static var didPrintRawDiagnostic = false

    static func read(old: MemoryReading) -> MemoryReading {
        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return old }

        // Use the host's actual VM page size on both Apple Silicon and Intel.
        var hostPageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &hostPageSize)
        let pageSize = Double(hostPageSize > 0 ? hostPageSize : vm_kernel_page_size)
        let totalBytes = Double(ProcessInfo.processInfo.physicalMemory)
        let appBytes = max(0, Double(vm.internal_page_count) - Double(vm.purgeable_count)) * pageSize
        let wiredBytes = Double(vm.wire_count) * pageSize
        let compressedBytes = Double(vm.compressor_page_count) * pageSize
        let cachedBytes = (Double(vm.external_page_count) + Double(vm.purgeable_count)) * pageSize
        let usedBytes = appBytes + wiredBytes + compressedBytes
        let total = totalBytes / bytesPerGiB
        let used = usedBytes / bytesPerGiB

        var pressureLevel: Int32 = 1
        var pressureSize = MemoryLayout<Int32>.size
        let pressureResult = sysctlbyname("kern.memorystatus_vm_pressure_level", &pressureLevel, &pressureSize, nil, 0)
        if pressureResult != 0 || ![1, 2, 4].contains(pressureLevel) {
            pressureLevel = old.pressureLevel
        }

        var memoryStatusLevel: Int32 = 0
        var memoryStatusSize = MemoryLayout<Int32>.size
        let memoryStatusResult = sysctlbyname("kern.memorystatus_level", &memoryStatusLevel, &memoryStatusSize, nil, 0)
        let pressurePercent: Double
        if memoryStatusResult == 0, (0...100).contains(memoryStatusLevel) {
            // kern.memorystatus_level is available/free headroom; Activity Monitor's
            // pressure graph is its inverse.
            pressurePercent = min(100, max(0, 100 - Double(memoryStatusLevel)))
        } else {
            // Keep a valid prior sample if the kernel does not expose this sysctl.
            pressurePercent = min(100, max(0, old.pressurePercent))
        }

        if !didPrintRawDiagnostic {
            didPrintRawDiagnostic = true
            print("Pulse raw vm_statistics64 — internal_page_count=\(vm.internal_page_count), external_page_count=\(vm.external_page_count), purgeable_count=\(vm.purgeable_count), wire_count=\(vm.wire_count), compressor_page_count=\(vm.compressor_page_count), speculative_count=\(vm.speculative_count), free_count=\(vm.free_count), active_count=\(vm.active_count), inactive_count=\(vm.inactive_count), pageSize=\(Int(pageSize)), vm_kernel_page_size=\(vm_kernel_page_size), kern.memorystatus_level=\(memoryStatusLevel) [sysctl result \(memoryStatusResult)]")
        }
        let swap = readSwapUsage()
        return MemoryReading(
            used: used,
            total: total,
            app: appBytes / bytesPerGiB,
            wired: wiredBytes / bytesPerGiB,
            active: Double(vm.active_count) * pageSize / bytesPerGiB,
            compressed: compressedBytes / bytesPerGiB,
            cached: cachedBytes / bytesPerGiB,
            swapUsed: swap.used / bytesPerGiB,
            swapTotal: swap.total / bytesPerGiB,
            pressureLevel: pressureLevel,
            pressurePercent: pressurePercent,
            history: old.history.appending(pressurePercent)
        )
    }

    private static func readSwapUsage() -> (used: Double, total: Double) {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return (0, 0) }
        return (Double(usage.xsu_used), Double(usage.xsu_total))
    }
}

private extension MemoryReading {
    var debugSnapshot: String {
        let pressure = pressureLevel == 4 ? "Critical" : pressureLevel == 2 ? "Warning" : "Normal"
        return String(format: "Pulse memory snapshot — Physical: %.2f GB | Memory Used: %.2f GB | App: %.2f GB | Wired: %.2f GB | Compressed: %.2f GB | Cached: %.2f GB | Swap: %.2f / %.2f GB | Pressure: %@ (%.1f%%)", total, used, app, wired, compressed, cached, swapUsed, swapTotal, pressure, pressurePercent)
    }
}

enum NetworkService {
    static func read(previous: inout (in: UInt64, out: UInt64, date: Date)?, old: NetworkReading, maxBitsPerSecond: Double = 100_000_000) -> NetworkReading {
        let counters = interfaceByteCounts()
        let input = counters.input
        let output = counters.output
        let now = Date()
        let dt = max(now.timeIntervalSince(previous?.date ?? now), 1)
        let down = Double(input - (previous?.in ?? input)) / dt
        let up = Double(output - (previous?.out ?? output)) / dt
        previous = (input, output, now)
        let percent = min(100, max(0, ((down + up) * 8 / max(maxBitsPerSecond, 1)) * 100))
        return NetworkReading(upload: up, download: down, uploadTotal: Double(output), downloadTotal: Double(input), percent: percent, interfaceName: "en0", ipAddress: localIP() ?? "—", uploadHistory: old.uploadHistory.appending(up), downloadHistory: old.downloadHistory.appending(down))
    }

    private static func interfaceByteCounts() -> (input: UInt64, output: UInt64) {
        // NET_RT_IFLIST2 exposes if_data64 counters, avoiding the 32-bit wrap in if_data.
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, u_int(mib.count), nil, &length, nil, 0) == 0, length > 0 else { return legacyByteCounts() }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, u_int(mib.count), &buffer, &length, nil, 0) == 0 else { return legacyByteCounts() }
        var offset = 0
        var input: UInt64 = 0
        var output: UInt64 = 0
        while offset + MemoryLayout<if_msghdr2>.size <= length {
            let header = buffer.withUnsafeBytes { $0.load(fromByteOffset: offset, as: if_msghdr2.self) }
            guard header.ifm_msglen > 0 else { break }
            if header.ifm_type == UInt8(RTM_IFINFO2) {
                var nameBuffer = [CChar](repeating: 0, count: 32)
                if_indextoname(UInt32(header.ifm_index), &nameBuffer)
                let name = String(cString: nameBuffer)
                let physical = name.hasPrefix("en") || name.hasPrefix("pdp_ip") || name.hasPrefix("ppp")
                if physical {
                    input += header.ifm_data.ifi_ibytes
                    output += header.ifm_data.ifi_obytes
                }
            }
            offset += Int(header.ifm_msglen)
        }
        return (input, output)
    }

    private static func legacyByteCounts() -> (input: UInt64, output: UInt64) {
        var head: UnsafeMutablePointer<ifaddrs>?
        var input: UInt64 = 0
        var output: UInt64 = 0
        if getifaddrs(&head) == 0 {
            var current = head
            while let node = current {
                if let address = node.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_LINK), let dataPointer = node.pointee.ifa_data {
                    let data = dataPointer.assumingMemoryBound(to: if_data.self).pointee
                    input += UInt64(data.ifi_ibytes); output += UInt64(data.ifi_obytes)
                }
                current = node.pointee.ifa_next
            }
        }
        freeifaddrs(head)
        return (input, output)
    }

    private static func localIP() -> String? {
        var head: UnsafeMutablePointer<ifaddrs>?
        var result: String?
        if getifaddrs(&head) == 0 {
            var current = head
            while let node = current {
                if let address = node.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_INET) {
                    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
                    let value = String(cString: host)
                    if value != "127.0.0.1" { result = value; break }
                }
                current = node.pointee.ifa_next
            }
        }
        freeifaddrs(head)
        return result
    }
}

enum DiskService {
    static func read(previous: inout (read: UInt64, write: UInt64, readTime: UInt64, writeTime: UInt64, date: UInt64)?, old: DiskReading) -> DiskReading {
        let now = DispatchTime.now().uptimeNanoseconds
        let stats = blockStorageBytes()
        let elapsed = max(Double(now - (previous?.date ?? now)) / 1_000_000_000, 0.001)
        let readRate = Double(stats.read >= (previous?.read ?? stats.read) ? stats.read - (previous?.read ?? stats.read) : 0) / elapsed
        let writeRate = Double(stats.write >= (previous?.write ?? stats.write) ? stats.write - (previous?.write ?? stats.write) : 0) / elapsed
        let readTimeDelta = stats.readTime >= (previous?.readTime ?? stats.readTime) ? stats.readTime - (previous?.readTime ?? stats.readTime) : 0
        let writeTimeDelta = stats.writeTime >= (previous?.writeTime ?? stats.writeTime) ? stats.writeTime - (previous?.writeTime ?? stats.writeTime) : 0
        let busy = min(100, max(0, Double(readTimeDelta + writeTimeDelta) / max(Double(now - (previous?.date ?? now)), 1) * 100))
        previous = (stats.read, stats.write, stats.readTime, stats.writeTime, now)
        let values = volumeCapacity()
        let storagePercent = min(100, max(0, values.used / max(values.total, 1) * 100))
        return DiskReading(read: readRate, write: writeRate, used: values.used, capacity: values.total, storagePercent: storagePercent, ioBusyPercent: busy, readHistory: old.readHistory.appending(readRate), writeHistory: old.writeHistory.appending(writeRate))
    }

    private static func blockStorageBytes() -> (read: UInt64, write: UInt64, readTime: UInt64, writeTime: UInt64) {
        var iterator: io_iterator_t = 0
        var read: UInt64 = 0
        var write: UInt64 = 0; var readTime: UInt64 = 0; var writeTime: UInt64 = 0
        guard let matching = IOServiceMatching("IOBlockStorageDriver") else { return (0, 0, 0, 0) }
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return (0, 0, 0, 0) }
        while case let service = IOIteratorNext(iterator), service != 0 {
            if let property = IORegistryEntryCreateCFProperty(service, kIOBlockStorageDriverStatisticsKey as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any] {
                read += (property[kIOBlockStorageDriverStatisticsBytesReadKey as String] as? NSNumber)?.uint64Value ?? 0
                write += (property[kIOBlockStorageDriverStatisticsBytesWrittenKey as String] as? NSNumber)?.uint64Value ?? 0
                readTime += (property["Total Time (Read)"] as? NSNumber)?.uint64Value ?? 0
                writeTime += (property["Total Time (Write)"] as? NSNumber)?.uint64Value ?? 0
            }
            IOObjectRelease(service)
        }
        IOObjectRelease(iterator)
        return (read, write, readTime, writeTime)
    }

    private static func volumeCapacity() -> (used: Double, total: Double) {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys), let total = values.volumeTotalCapacity, let available = values.volumeAvailableCapacityForImportantUsage else { return (1, 1) }
        return (Double(total) - Double(available), Double(total))
    }
}

enum ProcessCollector {
    private static var previousCPU: [pid_t: UInt64] = [:]
    private static var previousWallNanos: UInt64?
    private static var metadata: [pid_t: (name: String, parent: pid_t, icon: NSImage?)] = [:]
    private static var processBuffer: [pid_t] = []
    private static var timebase: mach_timebase_info_data_t = {
        var value = mach_timebase_info_data_t()
        mach_timebase_info(&value)
        return value
    }()

    static func read() -> [ProcessRow] {
        var size = proc_listallpids(nil, 0)
        guard size > 0 else { return [] }
        if processBuffer.count < Int(size) { processBuffer = [pid_t](repeating: 0, count: Int(size)) }
        size = processBuffer.withUnsafeMutableBufferPointer { buffer in proc_listallpids(buffer.baseAddress, Int32(buffer.count * MemoryLayout<pid_t>.stride)) }
        let pids = Array(processBuffer.prefix(max(0, Int(size))))
        let livePIDs = Set(pids)
        metadata = metadata.filter { livePIDs.contains($0.key) }
        previousCPU = previousCPU.filter { livePIDs.contains($0.key) }
        let now = DispatchTime.now().uptimeNanoseconds
        let wallDelta = max(1, now - (previousWallNanos ?? now))
        previousWallNanos = now
        var samples: [(pid: pid_t, name: String, cpu: Double, memory: Double, parent: pid_t, icon: NSImage?)] = []
        var currentCPU: [pid_t: UInt64] = [:]

        for pid in pids where pid > 0 {
            var task = proc_taskinfo()
            let taskSize = Int32(MemoryLayout<proc_taskinfo>.stride)
            guard proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &task, taskSize) == taskSize else { continue }
            let ticks = task.pti_total_user + task.pti_total_system
            let nanos = UInt64(Double(ticks) * Double(timebase.numer) / Double(timebase.denom))
            currentCPU[pid] = nanos
            let delta = nanos >= (previousCPU[pid] ?? nanos) ? nanos - (previousCPU[pid] ?? nanos) : 0
            let percent = Double(delta) / Double(wallDelta) * 100
            let appInfo: (name: String, parent: pid_t, icon: NSImage?)
            if let cached = metadata[pid] {
                appInfo = cached
            } else {
                var bsd = proc_bsdinfo()
                let bsdSize = Int32(MemoryLayout<proc_bsdinfo>.stride)
                let parent = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, bsdSize) == bsdSize ? pid_t(bsd.pbi_ppid) : 0
                let info = processMetadata(pid: pid)
                appInfo = (info.name, parent, info.icon)
            }
            let memoryBytes = physicalFootprint(pid: pid) ?? UInt64(task.pti_resident_size)
            samples.append((pid, appInfo.name, percent, Double(memoryBytes) / 1_000_000, appInfo.parent, appInfo.icon))
        }
        previousCPU = currentCPU

        let byPID = Dictionary(uniqueKeysWithValues: samples.map { ($0.pid, $0) })
        var grouped: [pid_t: (root: (pid: pid_t, name: String, cpu: Double, memory: Double, parent: pid_t, icon: NSImage?), children: [(name: String, cpu: Double)])] = [:]
        for sample in samples {
            var root = sample
            var ancestor = sample.parent
            while let parent = byPID[ancestor] {
                if NSRunningApplication(processIdentifier: parent.pid) != nil { root = parent; break }
                ancestor = parent.parent
            }
            if grouped[root.pid] == nil { grouped[root.pid] = (root: root, children: []) }
            if sample.pid != root.pid { grouped[root.pid]?.children.append((sample.name, sample.cpu)) }
            else { grouped[root.pid]?.root = root }
        }
        let rows = grouped.values.map { group in
            ProcessRow(id: group.root.pid, name: group.root.name, cpu: group.root.cpu + group.children.reduce(0) { $0 + $1.cpu }, memory: group.root.memory, children: group.children.count, childNames: group.children.map(\.name), icon: group.root.icon)
        }.sorted { $0.cpu > $1.cpu }
        let active = rows.filter { $0.cpu > 0.01 }
        return Array((active.isEmpty ? rows : active).prefix(20))
    }

    static func readMemory() -> [ProcessRow] {
        var size = proc_listallpids(nil, 0)
        guard size > 0 else { return [] }
        if processBuffer.count < Int(size) { processBuffer = [pid_t](repeating: 0, count: Int(size)) }
        size = processBuffer.withUnsafeMutableBufferPointer { buffer in
            proc_listallpids(buffer.baseAddress, Int32(buffer.count * MemoryLayout<pid_t>.stride))
        }
        let pids = Array(processBuffer.prefix(max(0, Int(size))))
        let livePIDs = Set(pids)
        metadata = metadata.filter { livePIDs.contains($0.key) }
        var rows: [ProcessRow] = []

        for pid in pids where pid > 0 {
            var task = proc_taskinfo()
            let taskSize = Int32(MemoryLayout<proc_taskinfo>.stride)
            guard proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &task, taskSize) == taskSize else { continue }
            var bsd = proc_bsdinfo()
            let bsdSize = Int32(MemoryLayout<proc_bsdinfo>.stride)
            let parent = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, bsdSize) == bsdSize ? pid_t(bsd.pbi_ppid) : 0
            let info = processMetadata(pid: pid, parent: parent)
            let memoryBytes = physicalFootprint(pid: pid) ?? UInt64(task.pti_resident_size)
            rows.append(ProcessRow(id: pid, name: info.name, cpu: 0, memory: Double(memoryBytes) / 1_000_000, children: 0, childNames: [], icon: info.icon))
        }

        return Array(rows.sorted { $0.memory > $1.memory }.prefix(20))
    }

    private static func processMetadata(pid: pid_t, parent: pid_t? = nil) -> (name: String, parent: pid_t, icon: NSImage?) {
        if let cached = metadata[pid] {
            return cached
        }
        let resolvedParent: pid_t
        if let parent {
            resolvedParent = parent
        } else {
            var bsd = proc_bsdinfo()
            let bsdSize = Int32(MemoryLayout<proc_bsdinfo>.stride)
            resolvedParent = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, bsdSize) == bsdSize ? pid_t(bsd.pbi_ppid) : 0
        }
        let app = NSRunningApplication(processIdentifier: pid)
        var pathBuffer = [CChar](repeating: 0, count: 4096)
        let pathLength = proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count))
        let pathName = pathLength > 0 ? URL(fileURLWithPath: String(cString: pathBuffer)).deletingPathExtension().lastPathComponent : "Process \(pid)"
        let fallbackName = app?.localizedName ?? pathName
        let icon = app?.icon
        icon?.size = NSSize(width: 24, height: 24)
        let result = (fallbackName.isEmpty ? "Process \(pid)" : fallbackName, resolvedParent, icon)
        metadata[pid] = result
        return result
    }

    private static func physicalFootprint(pid: pid_t) -> UInt64? {
        var usage = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &usage) { pointer in
            let buffer = UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: rusage_info_t?.self)
            return proc_pid_rusage(pid, Int32(RUSAGE_INFO_V4), buffer)
        }
        return result == 0 ? usage.ri_phys_footprint : nil
    }
}
