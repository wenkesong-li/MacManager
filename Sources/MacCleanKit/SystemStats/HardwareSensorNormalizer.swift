import Foundation

public enum HardwareSensorNormalizer {
    public static let gpuUtilizationKeys = ["Device Utilization %", "GPU Activity(%)", "Renderer Utilization %"]
    public static let batteryTemperatureKeys = ["Temperature", "VirtualTemperature"]
    public static let batteryTemperatureServiceClasses = ["AppleSmartBattery", "AppleSmartBatteryPack"]

    public static func gpuUsageFraction(from samples: [[String: NSNumber]]) -> Double? {
        let values = samples.lazy.flatMap { record in
            gpuUtilizationKeys.compactMap { record[$0]?.doubleValue }
        }
        guard let peak = values.filter({ $0.isFinite }).max() else { return nil }
        return min(1, max(0, peak / 100))
    }

    private static func temperature(_ value: Double) -> Double? {
        value.isFinite && value > 0 && value <= 120 ? value : nil
    }

    public static func batteryTemperatureCelsius(fromRawValue rawValue: NSNumber) -> Double? {
        let raw = rawValue.doubleValue
        switch raw {
        case 1_000...: return temperature(raw / 100)
        case ...120: return temperature(raw)
        default: return temperature(raw / 10)
        }
    }

    private static func reading(_ fields: [String: Any], pack: Bool) -> Double? {
        for key in batteryTemperatureKeys {
            guard let number = fields[key] as? NSNumber else { continue }
            // Nested BatteryData always uses centidegrees, including cold packs.
            let degrees = pack ? temperature(number.doubleValue / 100) : batteryTemperatureCelsius(fromRawValue: number)
            if let degrees { return degrees }
        }
        return nil
    }

    public static func batteryTemperatureCelsius(from properties: [String: NSNumber]) -> Double? {
        reading(properties, pack: false)
    }

    public static func readBatteryTemperature(loadProperties: (String) -> [[String: Any]]) -> Double? {
        for source in batteryTemperatureServiceClasses {
            for entry in loadProperties(source) {
                if let live = reading(entry, pack: false) { return live }
                if let nested = entry["BatteryData"] as? [String: Any],
                   let live = reading(nested, pack: true) { return live }
            }
        }
        return nil
    }
}
