import Darwin
import Foundation

public actor NetworkSpeedMonitor {
    public struct NetworkSpeed: Sendable {
        public let bytesIn, bytesOut: UInt64
        public let bytesInPerSecond, bytesOutPerSecond: Double

        public var formattedIn: String { NetworkRate.format(bytesInPerSecond) }
        public var formattedOut: String { NetworkRate.format(bytesOutPerSecond) }
    }

    private struct Counters {
        let incoming, outgoing: UInt64
    }

    private var baseline: (time: TimeInterval, links: [String: Counters])?

    public init() {}

    public func measure() -> NetworkSpeed {
        let links = Self.sampleLinks()
        let now = ProcessInfo.processInfo.systemUptime
        let seconds = now - (baseline?.time ?? now)
        var received: UInt64 = 0, sent: UInt64 = 0
        var down = 0.0, up = 0.0
        for (name, current) in links {
            received += current.incoming
            sent += current.outgoing
            // Joining or leaving a VPN must not invalidate the physical NIC's
            // delta, or count a newly attached adapter's entire lifetime.
            guard let prior = baseline?.links[name] else { continue }
            down += NetworkRate.bytesPerSecond(current: current.incoming, previous: prior.incoming, elapsed: seconds)
            up += NetworkRate.bytesPerSecond(current: current.outgoing, previous: prior.outgoing, elapsed: seconds)
        }
        baseline = (now, links)
        return NetworkSpeed(bytesIn: received, bytesOut: sent, bytesInPerSecond: down, bytesOutPerSecond: up)
    }

    private static func sampleLinks() -> [String: Counters] {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0, let first else { return [:] }
        defer { freeifaddrs(first) }

        var counters: [String: Counters] = [:]
        var next: UnsafeMutablePointer<ifaddrs>? = first
        while let link = next?.pointee {
            next = link.ifa_next
            guard link.ifa_addr?.pointee.sa_family == UInt8(AF_LINK),
                  let name = link.ifa_name, let raw = link.ifa_data else { continue }
            let key = String(cString: name)
            guard key.hasPrefix("en") || key.hasPrefix("pdp_ip") || key.hasPrefix("utun") else { continue }
            let data = raw.assumingMemoryBound(to: if_data.self).pointee
            counters[key] = Counters(incoming: UInt64(data.ifi_ibytes), outgoing: UInt64(data.ifi_obytes))
        }
        return counters
    }
}
