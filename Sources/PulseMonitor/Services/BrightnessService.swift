import AppKit
import CoreGraphics
import Darwin
import IOKit

private typealias IOAVServiceRef = CFTypeRef

@_silgen_name("IOAVServiceCreateWithService")
private func pulseIOAVServiceCreateWithService(_ allocator: CFAllocator?, _ service: io_service_t) -> Unmanaged<CFTypeRef>?

@_silgen_name("IOAVServiceReadI2C")
private func pulseIOAVServiceReadI2C(_ service: IOAVServiceRef, _ chipAddress: UInt32, _ offset: UInt32, _ outputBuffer: UnsafeMutableRawPointer, _ outputBufferSize: UInt32) -> IOReturn

@_silgen_name("IOAVServiceWriteI2C")
private func pulseIOAVServiceWriteI2C(_ service: IOAVServiceRef, _ chipAddress: UInt32, _ dataAddress: UInt32, _ inputBuffer: UnsafeRawPointer, _ inputBufferSize: UInt32) -> IOReturn

private final class DisplayBrightnessBackend: @unchecked Sendable {
    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightness = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private var get: GetBrightness?
    private var set: SetBrightness?

    init() {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY) else { return }
        if let symbol = dlsym(handle, "DisplayServicesGetBrightness") { get = unsafeBitCast(symbol, to: GetBrightness.self) }
        if let symbol = dlsym(handle, "DisplayServicesSetBrightness") { set = unsafeBitCast(symbol, to: SetBrightness.self) }
    }

    func read() -> Double? {
        guard let get else { return nil }
        var brightness: Float = 0
        guard get(CGMainDisplayID(), &brightness) == 0, brightness.isFinite else { return nil }
        return min(1, max(0, Double(brightness)))
    }

    func write(_ value: Double) -> Bool {
        guard let set else { return false }
        return set(CGMainDisplayID(), Float(min(1, max(0, value)))) == 0
    }
}

private final class ExternalDDCBrightnessBackend: @unchecked Sendable {
    private var service: IOAVServiceRef?

    deinit { service = nil }

    func refresh() -> Bool {
        service = nil
        guard let matching = IOServiceMatching("DCPAVServiceProxy") else { return false }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == kIOReturnSuccess else { return false }
        defer { IOObjectRelease(iterator) }
        while true {
            let candidate = IOIteratorNext(iterator)
            if candidate == 0 { break }
            defer { IOObjectRelease(candidate) }
            let locationProperty = IORegistryEntrySearchCFProperty(candidate, kIOServicePlane, "Location" as CFString, kCFAllocatorDefault, IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents))
            let location = locationProperty as? String
            guard location?.caseInsensitiveCompare("External") == .orderedSame else { continue }
            if let created = pulseIOAVServiceCreateWithService(kCFAllocatorDefault, candidate)?.takeRetainedValue() {
                service = created
                return true
            }
        }
        return false
    }

    func read() -> Double? {
        guard let service else { return nil }
        var request: [UInt8] = [0x82, 0x01, 0x10, 0]
        request[3] = checksum(request)
        _ = request.withUnsafeBufferPointer { pulseIOAVServiceWriteI2C(service, 0x37, 0x51, $0.baseAddress!, UInt32($0.count)) }
        usleep(50_000)
        var response = [UInt8](repeating: 0, count: 16)
        let result = response.withUnsafeMutableBufferPointer { pulseIOAVServiceReadI2C(service, 0x37, 0x50, $0.baseAddress!, UInt32($0.count)) }
        guard result == kIOReturnSuccess, response.count >= 8 else { return nil }
        let maximum = UInt16(response[6]) << 8 | UInt16(response[7])
        let current = UInt16(response[8]) << 8 | UInt16(response[9])
        guard maximum > 0 else { return nil }
        return min(1, max(0, Double(current) / Double(maximum)))
    }

    func write(_ value: Double) -> Bool {
        guard let service else { return false }
        let target = UInt16(min(100, max(0, value * 100)))
        var payload: [UInt8] = [0x84, 0x03, 0x10, UInt8(target >> 8), UInt8(target & 0xff), 0]
        payload[5] = checksum(payload)
        var success = false
        for _ in 0..<2 {
            let result = payload.withUnsafeBufferPointer { pulseIOAVServiceWriteI2C(service, 0x37, 0x51, $0.baseAddress!, UInt32($0.count)) }
            success = success || result == kIOReturnSuccess
            usleep(50_000)
        }
        return success
    }

    private func checksum(_ bytes: [UInt8]) -> UInt8 {
        var value: UInt8 = 0x6E ^ 0x51
        for byte in bytes.dropLast() { value ^= byte }
        return value
    }
}

@MainActor final class BrightnessService: ObservableObject {
    @Published private(set) var isAvailable = false
    @Published private(set) var usesExternalDisplay = false
    @Published private(set) var displayLabel = "Display Brightness"
    @Published var value = 0.65 {
        didSet { queueWrite(value) }
    }

    private let builtIn = DisplayBrightnessBackend()
    private let external = ExternalDDCBrightnessBackend()
    private let ioQueue = DispatchQueue(label: "com.pulse.brightness.ddc", qos: .utility)
    private var pendingValue: Double?
    private var writeInFlight = false

    func refreshDisplayAvailability() {
        if external.refresh(), let current = external.read() {
            usesExternalDisplay = true
            displayLabel = "External Monitor Brightness"
            isAvailable = true
            value = current
        } else if let current = builtIn.read() {
            usesExternalDisplay = false
            displayLabel = "Display Brightness"
            isAvailable = true
            value = current
        } else {
            usesExternalDisplay = false
            displayLabel = "No DDC display"
            isAvailable = false
        }
    }

    private func queueWrite(_ value: Double) {
        guard isAvailable else { return }
        pendingValue = min(1, max(0, value))
        guard !writeInFlight else { return }
        writeInFlight = true
        let useExternal = usesExternalDisplay
        let external = self.external
        let builtIn = self.builtIn
        ioQueue.async { [weak self] in
            while true {
                usleep(50_000)
                let next: Double? = DispatchQueue.main.sync {
                    let value = self?.pendingValue
                    self?.pendingValue = nil
                    return value
                }
                guard let next else { break }
                _ = useExternal ? external.write(next) : builtIn.write(next)
                let hasMore = DispatchQueue.main.sync { self?.pendingValue != nil }
                if !hasMore { break }
            }
            DispatchQueue.main.async { [weak self] in self?.writeInFlight = false }
        }
    }
}
