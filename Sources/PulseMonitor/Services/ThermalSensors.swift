import Foundation
import AppKit
import Darwin
import IOKit

private struct SMCVersion {
    var major: UInt8 = 0
    var minor: UInt8 = 0
    var build: UInt8 = 0
    var reserved: UInt8 = 0
    var release: UInt16 = 0
}

private struct SMCPLimitData {
    var version: UInt16 = 0
    var length: UInt16 = 0
    var cpuPLimit: UInt32 = 0
    var gpuPLimit: UInt32 = 0
    var memPLimit: UInt32 = 0
}

private struct SMCKeyInfoData {
    var dataSize: IOByteCount = 0
    var dataType: UInt32 = 0
    var dataAttributes: UInt8 = 0
}

private typealias SMCBytes = (
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
)

private struct SMCParamStruct {
    var key: UInt32 = 0
    var vers = SMCVersion()
    var pLimitData = SMCPLimitData()
    var keyInfo = SMCKeyInfoData()
    var padding: UInt16 = 0
    var result: UInt8 = 0
    var status: UInt8 = 0
    var data8: UInt8 = 0
    var data32: UInt32 = 0
    var bytes: SMCBytes = (
        0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0
    )
}

private final class AppleSMCGPUReader {
    private var connection: io_connect_t = 0
    private var keyInfoCache: [String: SMCKeyInfoData] = [:]
    private var unavailableKeys = Set<String>()

    init() {
        open()
    }

    deinit {
        close()
    }

    func close() {
        if connection != 0 {
            IOServiceClose(connection)
            connection = 0
        }
        keyInfoCache.removeAll()
        unavailableKeys.removeAll()
    }

    func read(keys: [String]) -> [(key: String, value: Double)] {
        guard connection != 0, MemoryLayout<SMCParamStruct>.stride == 80 else { return [] }
        var readings: [(key: String, value: Double)] = []
        for key in keys where !unavailableKeys.contains(key) {
            if let value = read(key: key), value.isFinite, value > 0, value < 110 {
                readings.append((key, value))
            }
        }
        return readings
    }

    private func open() {
        guard let matching = IOServiceMatching("AppleSMC") else { return }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == kIOReturnSuccess else {
            connection = 0
            return
        }
    }

    private func call(_ input: inout SMCParamStruct) -> SMCParamStruct? {
        guard connection != 0 else { return nil }
        var output = SMCParamStruct()
        var outputSize = MemoryLayout<SMCParamStruct>.stride
        let result = IOConnectCallStructMethod(
            connection,
            2,
            &input,
            MemoryLayout<SMCParamStruct>.stride,
            &output,
            &outputSize
        )
        guard result == kIOReturnSuccess, output.result == 0 else { return nil }
        return output
    }

    private func read(key: String) -> Double? {
        let code = fourCC(key)
        var input = SMCParamStruct()
        input.key = code

        let info: SMCKeyInfoData
        if let cached = keyInfoCache[key] {
            info = cached
        } else {
            input.data8 = 9 // kSMCGetKeyInfo
            guard let output = call(&input) else {
                unavailableKeys.insert(key)
                return nil
            }
            info = output.keyInfo
            keyInfoCache[key] = info
        }

        input.keyInfo = info
        input.data8 = 5 // kSMCReadKey
        guard let output = call(&input) else { return nil }
        let bytes = withUnsafeBytes(of: output.bytes) { Array($0) }
        return decode(bytes: bytes, type: info.dataType)
    }

    private func decode(bytes: [UInt8], type: UInt32) -> Double? {
        let typeBytes = [
            UInt8((type >> 24) & 0xff), UInt8((type >> 16) & 0xff),
            UInt8((type >> 8) & 0xff), UInt8(type & 0xff)
        ]
        let dataType = String(bytes: typeBytes, encoding: .ascii) ?? ""
        switch dataType {
        case "flt ":
            guard bytes.count >= 4 else { return nil }
            let bits = UInt32(bytes[0]) | (UInt32(bytes[1]) << 8) | (UInt32(bytes[2]) << 16) | (UInt32(bytes[3]) << 24)
            return Double(Float(bitPattern: bits))
        case "sp78":
            guard bytes.count >= 2 else { return nil }
            let raw = (UInt16(bytes[0]) << 8) | UInt16(bytes[1])
            return Double(Int16(bitPattern: raw)) / 256.0
        default:
            return nil
        }
    }

    private func fourCC(_ value: String) -> UInt32 {
        let bytes = Array(value.utf8)
        guard bytes.count == 4 else { return 0 }
        return (UInt32(bytes[0]) << 24) | (UInt32(bytes[1]) << 16) | (UInt32(bytes[2]) << 8) | UInt32(bytes[3])
    }
}

private final class IOHIDTemperatureReader {
    private typealias Client = AnyObject
    private typealias Create = @convention(c) (CFAllocator?) -> Unmanaged<Client>?
    private typealias SetMatching = @convention(c) (Client?, CFDictionary?) -> Void
    private typealias CopyServices = @convention(c) (Client?) -> Unmanaged<CFArray>?
    private typealias CopyProperty = @convention(c) (Client?, CFString?) -> Unmanaged<AnyObject>?
    private typealias CopyEvent = @convention(c) (Client?, Int64, Int32, Int64) -> Unmanaged<AnyObject>?
    private typealias GetFloatValue = @convention(c) (Client?, UInt32) -> Double

    private struct Functions {
        let create: Create
        let setMatching: SetMatching
        let copyServices: CopyServices
        let copyProperty: CopyProperty
        let copyEvent: CopyEvent
        let getFloatValue: GetFloatValue
    }

    private var functions: Functions?
    private var cachedServices: [Client] = []
    private var discoveredProducts: [String] = []
    private var lastRefresh: Date?

    func read() -> (temperature: Double?, products: [String]) {
        refreshIfNeeded()
        guard let functions else { return (nil, discoveredProducts) }
        let values = cachedServices.compactMap { service -> Double? in
            guard let event = functions.copyEvent(service, 15, 0, 0)?.takeRetainedValue() else { return nil }
            let value = functions.getFloatValue(event, 15 << 16)
            return value.isFinite && value > 0 && value < 110 ? value : nil
        }
        return (values.isEmpty ? nil : values.reduce(0, +) / Double(values.count), discoveredProducts)
    }

    func close() {
        cachedServices.removeAll()
        discoveredProducts.removeAll()
        lastRefresh = nil
        functions = nil
    }

    private func refreshIfNeeded() {
        if let lastRefresh, Date().timeIntervalSince(lastRefresh) < 60 { return }
        lastRefresh = Date()
        cachedServices.removeAll()
        discoveredProducts.removeAll()
        guard let functions = loadFunctions(), let client = functions.create(kCFAllocatorDefault)?.takeRetainedValue() else {
            self.functions = nil
            return
        }
        self.functions = functions
        functions.setMatching(client, ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary)
        guard let services = functions.copyServices(client)?.takeRetainedValue() else { return }

        for index in 0..<CFArrayGetCount(services) {
            guard let raw = CFArrayGetValueAtIndex(services, index) else { continue }
            let service = Unmanaged<Client>.fromOpaque(raw).takeUnretainedValue()
            let productObject = functions.copyProperty(service, "Product" as CFString)?.takeRetainedValue()
            let product = (productObject as? String) ?? ""
            if !product.isEmpty { discoveredProducts.append(product) }
            let normalized = product.lowercased()
            if normalized.contains("gpu mtr temp") || (normalized.hasPrefix("pmu tp") && normalized.hasSuffix("g")) {
                cachedServices.append(service)
            }
        }
    }

    private func loadFunctions() -> Functions? {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY) else { return nil }
        func symbol<T>(_ name: String, as type: T.Type) -> T? {
            guard let pointer = name.withCString({ dlsym(handle, $0) }) else { return nil }
            return unsafeBitCast(pointer, to: type)
        }
        guard let create = symbol("IOHIDEventSystemClientCreate", as: Create.self),
              let setMatching = symbol("IOHIDEventSystemClientSetMatching", as: SetMatching.self),
              let copyServices = symbol("IOHIDEventSystemClientCopyServices", as: CopyServices.self),
              let copyProperty = symbol("IOHIDServiceClientCopyProperty", as: CopyProperty.self),
              let copyEvent = symbol("IOHIDServiceClientCopyEvent", as: CopyEvent.self),
              let getFloatValue = symbol("IOHIDEventGetFloatValue", as: GetFloatValue.self) else { return nil }
        return Functions(create: create, setMatching: setMatching, copyServices: copyServices, copyProperty: copyProperty, copyEvent: copyEvent, getFloatValue: getFloatValue)
    }
}

enum ThermalService {
    private static let smc = AppleSMCGPUReader()
    private static let hid = IOHIDTemperatureReader()
    private static var didLogSource = false

    static func initialize() {
        _ = gpuTemperature()
    }

    static func shutdown() {
        smc.close()
        hid.close()
    }

    static func read(old: ThermalReading) -> ThermalReading {
        let state: String
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: state = "Nominal"
        case .fair: state = "Fair"
        case .serious: state = "Serious"
        case .critical: state = "Critical"
        @unknown default: state = "Unknown"
        }

        if let temperature = gpuTemperature() {
            return ThermalReading(
                cpu: 0,
                gpu: temperature,
                cpuAvailable: false,
                gpuAvailable: true,
                thermalState: state,
                cpuHistory: [],
                gpuHistory: old.gpuHistory.appending(temperature)
            )
        }
        return ThermalReading(cpu: 0, gpu: 0, cpuAvailable: false, gpuAvailable: false, thermalState: state, cpuHistory: [], gpuHistory: old.gpuHistory)
    }

    private static func gpuTemperature() -> Double? {
        let keys = gpuKeys(for: CPUService.chipName)
        let smcReadings = smc.read(keys: keys)
        if !smcReadings.isEmpty {
            if !didLogSource {
                didLogSource = true
                log("GPU temperature source: AppleSMC keys \(smcReadings.map(\.key).joined(separator: ", "))")
            }
            return smcReadings.map(\.value).reduce(0, +) / Double(smcReadings.count)
        }

        if !didLogSource {
            didLogSource = true
            // Some macOS releases expose IOHID temperature symbols with ABI
            // differences. Calling those private symbols during app startup
            // can terminate a menu-bar process before it creates its status
            // item. AppleSMC is the safe source here; the UI already reports
            // an unavailable temperature and the live thermal pressure state
            // when no valid GPU key is present.
            log("No GPU temperature sensor responded; thermal pressure state remains available")
        }
        return nil
    }

    private static func gpuKeys(for brand: String) -> [String] {
        let value = brand.lowercased()
        if value.contains("m1") { return ["Tg05", "Tg0D", "Tg0L", "Tg0T", "Tg1b", "Tg4b"] }
        if value.contains("m2") { return ["Tg0f", "Tg0j"] }
        if value.contains("m3") { return ["Tg0D", "Tg0P", "Tg0X", "Tg0b", "Tg0j"] }
        if value.contains("m5") { return ["Tg0U", "Tg0X", "Tg0d", "Tg0g", "Tg0j", "Tg1Y", "Tg1c", "Tg1g"] }
        if value.contains("intel") { return ["TG0D", "TG0H", "TG0P"] }
        return []
    }

    private static func log(_ message: String) {
        FileHandle.standardError.write(Data("Pulse thermal: \(message)\n".utf8))
    }
}
