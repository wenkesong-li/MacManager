import Foundation

/// The kernel's CPU load records arrive as groups of four unsigned 32-bit words.
public struct CPUTicks: Equatable, Sendable {
    public static let statesPerCPU = 4
    public let user, system, idle, nice: UInt64

    public init(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64) {
        self.user = user
        self.system = system
        self.idle = idle
        self.nice = nice
    }

    public static func summed(rawLoadInfo: [Int32], cpuCount: Int) -> CPUTicks {
        rawLoadInfo.withUnsafeBufferPointer { read($0, processors: cpuCount) }
    }

    static func read(_ words: UnsafeBufferPointer<Int32>, processors: Int) -> CPUTicks {
        let complete = min(max(processors, 0), words.count / statesPerCPU)
        var sums = SIMD4<UInt64>.zero
        for base in stride(from: 0, to: complete * statesPerCPU, by: statesPerCPU) {
            for offset in 0..<statesPerCPU {
                let value = UInt32(bitPattern: words[base + offset])
                sums[offset] += UInt64(value)
            }
        }
        return CPUTicks(user: sums.x, system: sums.y, idle: sums.z, nice: sums.w)
    }
}

public struct CPUUsage: Equatable, Sendable {
    public let userFraction, systemFraction, idleFraction, niceFraction: Double

    public var totalActiveFraction: Double { userFraction + systemFraction + niceFraction }

    public init?(previous: CPUTicks, current: CPUTicks) {
        // Subtract in integers to preserve small intervals. Converting each
        // delta separately avoids overflowing the sum of all processor ticks.
        func delta(_ new: UInt64, _ old: UInt64) -> Double? {
            new >= old ? Double(new - old) : nil
        }
        guard let user = delta(current.user, previous.user),
              let kernel = delta(current.system, previous.system),
              let idle = delta(current.idle, previous.idle),
              let nice = delta(current.nice, previous.nice) else { return nil }
        let duration = user + kernel + idle + nice
        guard duration > 0 else { return nil }
        self.init(userFraction: user / duration, systemFraction: kernel / duration,
                  idleFraction: idle / duration, niceFraction: nice / duration)
    }

    public init(userFraction: Double, systemFraction: Double, idleFraction: Double, niceFraction: Double) {
        self.userFraction = userFraction
        self.systemFraction = systemFraction
        self.idleFraction = idleFraction
        self.niceFraction = niceFraction
    }
}
