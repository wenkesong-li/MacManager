import Foundation
import LidBridge

private func consoleUser(_ uid: uid_t) -> Bool {
    var info = stat()
    return uid != 0 && stat("/dev/console", &info) == 0 && uid == info.st_uid
}

// One session per machine. All mutations, including invalidation and watchdog
// cleanup, run on this queue. A second client cannot renew or end the lease.
private final class PowerService: NSObject, NSXPCListenerDelegate, @unchecked Sendable {
    private struct Lease {
        let id: UUID
        let uid: uid_t
        let end = ContinuousClock.now.advanced(by: .seconds(LidBridge.limit))
        let protected: Bool
        var heartbeat = ContinuousClock.now
        var corrected = false
        var lastRepair: ContinuousClock.Instant?
    }

    private let queue = DispatchQueue(label: LidBridge.service)
    private var clients = Set<UUID>()
    private var lease: Lease?
    private var shuttingDown = false
    private var interrupted: UUID?
    private lazy var watchdog = DispatchSource.makeTimerSource(queue: queue)

    func begin() {
        queue.sync {
            watchdog.setEventHandler { [weak self] in self?.checkPower() }
            watchdog.resume()
            checkPower()
        }
    }

    private func checkPower() {
        if let lease, clients.contains(lease.id), consoleUser(lease.uid),
           .now < lease.end, .now < lease.heartbeat.advanced(by: .seconds(30)),
           LidPower.safePower {
            if LidPower.disabled == true { return }
            // Never fight a second writer in a tight loop. A second conflict
            // within five seconds ends this lease with normal sleep restored.
            if lease.protected, LidPower.disabled == false,
               lease.lastRepair.map({ $0.duration(to: .now) >= .seconds(5) }) ?? true,
               LidPower.reassertLease() {
                self.lease?.lastRepair = .now
                self.lease?.corrected = true
                return
            }
            interrupted = lease.id
        }
        lease = nil
        if LidPower.owned, !LidPower.restore() {
            watchdog.schedule(deadline: .now() + 5)
        } else {
            watchdog.schedule(deadline: .distantFuture)
        }
    }

    func shutdown() {
        queue.sync {
            shuttingDown = true
            lease = nil
            checkPower()
            exit(LidPower.owned ? EXIT_FAILURE : EXIT_SUCCESS)
        }
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        let uid = connection.effectiveUserIdentifier
        guard consoleUser(uid) else { return false }
        let id = UUID()
        _ = queue.sync { clients.insert(id) }
        connection.exportedInterface = NSXPCInterface(with: LidProtocol.self)
        connection.exportedObject = Client(id: id, uid: uid, service: self)
        connection.interruptionHandler = { [weak self] in self?.revoke(id) }
        connection.invalidationHandler = { [weak self] in self?.revoke(id) }
        connection.resume()
        return true
    }

    private func revoke(_ id: UUID) {
        queue.async {
            self.clients.remove(id)
            if self.interrupted == id { self.interrupted = nil }
            if self.lease?.id == id { self.checkPower() }
        }
    }

    func handle(_ raw: Int, id: UUID, uid: uid_t) -> LidAnswer {
        queue.sync {
            guard let action = LidAction(rawValue: raw), !shuttingDown,
                  clients.contains(id), consoleUser(uid) else { return .failed }
            if action == .protectionSupport { return .supported }
            if action == .stop, lease?.id == id {
                // A stop always wins over repairing a concurrent change.
                lease = nil
                checkPower()
                return LidPower.owned ? .restoring : .ready
            }
            if lease != nil { checkPower() }
            if let current = lease {
                guard current.id == id, action != .allowSleep else { return .busy }
                if action == .renew {
                    lease?.heartbeat = .now
                    if current.corrected {
                        lease?.corrected = false
                        return .renewedAfterCorrection
                    }
                }
                return .running
            }
            guard !LidPower.owned else { return .restoring }
            if action == .allowSleep {
                if LidPower.disabled == false { return .ready }
                return LidPower.allowSleep() ? .corrected : .failed
            }
            if action == .renew && interrupted == id {
                interrupted = nil
                return .conflict
            }
            guard action == .start || action == .startProtected else { return .ready }
            interrupted = nil
            guard LidPower.safePower else { return .unsafe }
            guard LidPower.disabled == false else { return .busy }
            guard LidPower.start() else {
                checkPower()
                return LidPower.owned ? .restoring : .failed
            }
            lease = Lease(id: id, uid: uid, protected: action == .startProtected)
            watchdog.schedule(deadline: .now() + 2, repeating: 2, leeway: .milliseconds(200))
            return .running
        }
    }
}

private final class Client: NSObject, LidProtocol {
    let id: UUID
    let uid: uid_t
    let service: PowerService

    init(id: UUID, uid: uid_t, service: PowerService) {
        self.id = id
        self.uid = uid
        self.service = service
    }

    func perform(_ action: Int, reply: @escaping (Int) -> Void) {
        reply(service.handle(action, id: id, uid: uid).rawValue)
    }
}

@main
private enum LidDaemon {
    static func main() {
        guard geteuid() == 0, let rule = LidBridge.requirement(forHelper: false) else { exit(EXIT_FAILURE) }
        let service = PowerService()
        let listener = NSXPCListener(machServiceName: LidBridge.service)
        listener.setConnectionCodeSigningRequirement(rule)
        listener.delegate = service
        signal(SIGTERM, SIG_IGN)
        let termination = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global())
        termination.setEventHandler { service.shutdown() }
        termination.resume()
        service.begin()
        listener.resume()
        withExtendedLifetime((listener, termination, service)) { dispatchMain() }
    }
}
