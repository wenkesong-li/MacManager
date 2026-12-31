import Foundation
import IOKit
import IOKit.ps

/// Serializes CPU sampling while leaving slow disk-space estimation to the
/// independent PurgeableSpaceProbe. Only aggregate statistics leave this actor.
public actor SystemStatsCollector {
    public struct SystemStats: Sendable {
        public let cpuUsage: Double
        public let gpuUsage: Double?
        package let thermals: ThermalSnapshot
        public var cpuTemperature: Double? { thermals.cpuCelsius }
        public var fanRPM: [Int] { thermals.fanRPM }
        public let memoryTotal, memoryUsed: UInt64
        public let memoryPressure: Double
        public let swapUsed, diskTotal: UInt64
        public package(set) var diskFree: UInt64
        public let batteryLevel, batteryHealth: Double?
        public let batteryIsCharging: Bool
        public let batteryCycleCount: Int?
        public let batteryTemperature: Double?
        public let uptime: TimeInterval
    }

    private let sensors = ThermalSensors()
    private var baseline = CPUTicks(user: 0, system: 0, idle: 0, nice: 0)

    public init() {}

    public func collect() -> SystemStats {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let cpu = processorLoad(host: host)
        let ram = Self.memory(host: host)
        let disk = DiskUsage.startup()
        let power = Self.powerSource()
        let battery = Self.batteryReadings()
        return SystemStats(
            cpuUsage: cpu, gpuUsage: Self.graphics(), thermals: sensors.read(),
            memoryTotal: ram.total, memoryUsed: ram.used, memoryPressure: ram.pressure,
            swapUsed: ram.swapUsed, diskTotal: disk?.total ?? 0, diskFree: disk?.free ?? 0,
            batteryLevel: power.fraction, batteryHealth: nil, batteryIsCharging: power.charging,
            batteryCycleCount: battery.cycles, batteryTemperature: battery.temperature,
            uptime: ProcessInfo.processInfo.systemUptime
        )
    }

    private func processorLoad(host: host_t) -> Double {
        var processors: natural_t = 0
        var length: mach_msg_type_number_t = 0
        var storage: processor_info_array_t?
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &processors, &storage, &length) == KERN_SUCCESS,
              let storage else { return 0 }
        defer {
            let bytes = Int(length) * MemoryLayout<integer_t>.stride
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: storage), vm_size_t(bytes))
        }
        guard processors > 0, Int(length) / CPUTicks.statesPerCPU >= Int(processors) else { return 0 }
        let words = UnsafeBufferPointer(start: storage, count: Int(length))
        let snapshot = CPUTicks.read(words, processors: Int(processors))
        defer { baseline = snapshot }
        return CPUUsage(previous: baseline, current: snapshot)?.totalActiveFraction ?? 0
    }

    private static func memory(host: host_t) -> MemoryUsage {
        let capacity = ProcessInfo.processInfo.physicalMemory
        var statistics = vm_statistics64()
        let status = withUnsafeMutableBytes(of: &statistics) { bytes in
            let values = bytes.bindMemory(to: integer_t.self)
            var length = mach_msg_type_number_t(values.count)
            return host_statistics64(host, HOST_VM_INFO64, values.baseAddress!, &length)
        }
        guard status == KERN_SUCCESS else { return MemoryUsage(total: capacity, used: 0) }
        let pages = VMStatistics(
            activeCount: UInt64(statistics.active_count), inactiveCount: UInt64(statistics.inactive_count),
            wireCount: UInt64(statistics.wire_count), freeCount: UInt64(statistics.free_count),
            compressorPageCount: UInt64(statistics.compressor_page_count)
        )
        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        let available = sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0
        return MemoryUsage(physicalTotal: capacity, vmStats: pages, pageSize: UInt64(getpagesize()),
                           swapUsed: available ? swap.xsu_used : 0)
    }

    /// Read only fields needed by the current sensor. Never retain the
    /// registry service or a complete IORegistry property dictionary.
    private static func records(_ service: String, keys: [String]) -> [[String: Any]] {
        var iterator: io_iterator_t = 0
        guard let filter = IOServiceMatching(service),
              IOServiceGetMatchingServices(kIOMainPortDefault, filter, &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var result = [[String: Any]]()
        while true {
            let entry = IOIteratorNext(iterator)
            guard entry != 0 else { return result }
            defer { IOObjectRelease(entry) }
            var fields: [String: Any] = [:]
            for key in keys {
                if let object = IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0) {
                    fields[key] = object.takeRetainedValue()
                }
            }
            if !fields.isEmpty { result.append(fields) }
        }
    }

    private static func graphics() -> Double? {
        let records = records("IOAccelerator", keys: ["PerformanceStatistics"])
        let samples = records.compactMap { entry -> [String: NSNumber]? in
            guard let counters = entry["PerformanceStatistics"] as? [String: Any] else { return nil }
            return HardwareSensorNormalizer.gpuUtilizationKeys.reduce(into: [:]) { result, key in
                result[key] = counters[key] as? NSNumber
            }
        }
        return HardwareSensorNormalizer.gpuUsageFraction(from: samples)
    }

    private static func batteryReadings() -> (temperature: Double?, cycles: Int?) {
        var count: Int?
        let temperature = HardwareSensorNormalizer.readBatteryTemperature { service in
            let keys = HardwareSensorNormalizer.batteryTemperatureKeys + ["BatteryData", "CycleCount"]
            let entries = records(service, keys: keys)
            if count == nil {
                count = entries.compactMap { $0["CycleCount"] as? Int }.first { $0 >= 0 }
            }
            return entries
        }
        return (temperature, count)
    }

    private static func powerSource() -> (fraction: Double?, charging: Bool) {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [Any] else {
            return (nil, false)
        }
        var fallback: (Double?, Bool)?
        for source in sources {
            guard let raw = IOPSGetPowerSourceDescription(snapshot, source as CFTypeRef),
                  let record = raw.takeUnretainedValue() as? [String: Any] else { continue }
            let charging = record[kIOPSIsChargingKey] as? Bool ?? false
            let maximum = record[kIOPSMaxCapacityKey] as? Int ?? 100
            let current = record[kIOPSCurrentCapacityKey] as? Int
            let fraction = current.flatMap { value -> Double? in
                guard maximum > 0, value >= 0 else { return nil }
                return Double(min(maximum, value)) / Double(maximum)
            }
            if record[kIOPSTypeKey] as? String == kIOPSInternalBatteryType { return (fraction, charging) }
            if fallback == nil { fallback = (fraction, charging) }
        }
        return fallback ?? (nil, false)
    }
}
