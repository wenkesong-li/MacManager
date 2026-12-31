import Darwin
import Foundation
import IOKit

package struct ThermalSnapshot: Sendable {
    /// Arithmetic mean of readable CPU probes, never a substitute battery or case temperature.
    package let cpuCelsius: Double?
    /// Only valid tachometers. A stopped fan reports zero, missing telemetry stays empty.
    package let fanRPM: [Int]
    package let thermalState: ProcessInfo.ThermalState
}

/// Serialized by SystemStatsCollector. Cache the supported keys and their wire
/// formats for this connection instead of walking the registry during every poll.
final class ThermalSensors {
    private var connection: SMCReader?
    private var retryAfter = ContinuousClock.now
    private var probes: [SMCReader.Key] = []
    private var fans: [SMCReader.Key] = []

    func read() -> ThermalSnapshot {
        let now = ContinuousClock.now
        if connection == nil && now >= retryAfter {
            retryAfter = now.advanced(by: .seconds(60))
            if let reader = SMCReader() {
                let count = reader.key("FNum").flatMap(reader.number) ?? 0
                fans = (0..<Int(min(8, max(0, count)))).compactMap { reader.key("F\($0)Ac") }
                probes = Self.cpuKeys().compactMap(reader.key)
                if !fans.isEmpty || !probes.isEmpty { connection = reader }
            }
        }
        let temperatures = probes.compactMap { connection?.number($0) }.filter { (1...125).contains($0) }
        let speeds = fans.compactMap { connection?.number($0) }
            .filter { (0...30_000).contains($0) }.map { Int($0.rounded()) }
        if connection != nil && temperatures.isEmpty && speeds.isEmpty {
            connection = nil
            probes.removeAll()
            fans.removeAll()
            retryAfter = now.advanced(by: .seconds(15))
        }
        let mean = temperatures.isEmpty ? nil : temperatures.reduce(0, +) / Double(temperatures.count)
        return ThermalSnapshot(cpuCelsius: mean, fanRPM: speeds, thermalState: ProcessInfo.processInfo.thermalState)
    }

    // Probe only the CPU bank for a known family. Key names checked against
    // https://github.com/exelban/stats/blob/master/Modules/Sensors/values.swift
    // Variants within a family expose different subsets of these sensors.
    private static func cpuKeys() -> [String] {
        var name = [CChar](repeating: 0, count: 128)
        var length = name.count
        guard sysctlbyname("machdep.cpu.brand_string", &name, &length, nil, 0) == 0 else { return [] }
        let model = String(decoding: name.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        if model.hasPrefix("Intel") { return ["TC0D", "TC0E", "TC0F"] }
        guard model.hasPrefix("Apple ") else { return [] }
        func bank(_ prefix: String, _ suffixes: String) -> [String] {
            suffixes.map { prefix + String($0) }
        }
        switch model.split(separator: " ").dropFirst().first {
        case "M1": return bank("Tp0", "159DHLPTXb")
        case "M2": return bank("Tp0", "159DXbfj") + bank("Tp1", "hlpt")
        case "M3": return bank("Te0", "5LPS") + bank("Tf0", "49ABDE") + bank("Tf4", "49ABDE")
        case "M4": return bank("Te0", "59HS") + bank("Tp0", "159DVYbe")
        case "M5": return bank("Tp0", "048CGKORUXadgjmpuy")
        case "M6": return bank("Tp0", "579EGILbdgjm") + bank("Te0", "789chi")
        case "A18": return model == "Apple A18 Pro" ? ["Te05", "Te0S", "Tp05", "Tp0D"] : []
        default: return []
        }
    }
}

/// AppleSMC has no public Swift layout. Use a fixed-size byte buffer to keep
/// Swift ABI changes out of the wire format. Only key metadata and reads are supported.
private final class SMCReader {
    struct Key {
        let code: UInt32
        let format: UInt32
        let size: UInt32
    }

    private enum Query: UInt8 { case metadata = 9, value = 5 }
    private let port: io_connect_t

    init?() {
        guard let matching = IOServiceMatching("AppleSMC") else { return nil }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }
        var handle = io_connect_t()
        guard IOServiceOpen(service, mach_task_self_, 0, &handle) == KERN_SUCCESS else { return nil }
        port = handle
    }

    deinit { IOServiceClose(port) }

    func key(_ name: String) -> Key? {
        guard name.utf8.count == 4 else { return nil }
        let code = name.utf8.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        guard let reply = query(.metadata, code: code) else { return nil }
        return reply.withUnsafeBytes { bytes in
            let size = bytes.loadUnaligned(fromByteOffset: 28, as: UInt32.self)
            let format = bytes.loadUnaligned(fromByteOffset: 32, as: UInt32.self)
            guard (1...4).contains(size) else { return nil }
            return Key(code: code, format: format, size: size)
        }
    }

    func number(_ key: Key) -> Double? {
        guard let reply = query(.value, code: key.code, size: key.size) else { return nil }
        let raw = UInt16(reply[48]) << 8 | UInt16(reply[49])
        switch (key.format, key.size) {
        case (0x666C7420, 4): // flt
            let float = reply.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 48, as: Float.self) }
            return float.isFinite ? Double(float) : nil
        case (0x73703738, 2): return Double(Int16(bitPattern: raw)) / 256 // sp78
        case (0x66706532, 2): return Double(raw) / 4 // fpe2
        case (0x75693820, 1): return Double(reply[48]) // ui8
        case (0x75693136, 2): return Double(raw) // ui16
        default: return nil
        }
    }

    private func query(_ operation: Query, code: UInt32, size: UInt32 = 0) -> [UInt8]? {
        var request = [UInt8](repeating: 0, count: 80)
        request.withUnsafeMutableBytes { bytes in
            bytes.storeBytes(of: code, as: UInt32.self)
            bytes.storeBytes(of: size, toByteOffset: 28, as: UInt32.self)
            bytes[42] = operation.rawValue
        }
        var reply = [UInt8](repeating: 0, count: 80)
        var length = reply.count
        let result = request.withUnsafeBytes { input in
            reply.withUnsafeMutableBytes { output in
                IOConnectCallStructMethod(port, 2, input.baseAddress, input.count, output.baseAddress, &length)
            }
        }
        guard result == KERN_SUCCESS, length == reply.count, reply[40] == 0 else { return nil }
        return reply
    }
}
