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
        var heartbeat = ContinuousClock.now
    }

    private let queue = DispatchQueue(label: LidBridge.service)
    private var clients = Set<UUID>()
    private var lease: Lease?
    private var shuttingDown = false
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
           LidPower.safePower, LidPower.disabled == true { return }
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
            if self.lease?.id == id { self.checkPower() }
        }
    }

    func handle(_ raw: Int, id: UUID, uid: uid_t) -> LidAnswer {
        queue.sync {
            guard let action = LidAction(rawValue: raw), !shuttingDown,
                  clients.contains(id), consoleUser(uid) else { return .failed }
            if lease != nil { checkPower() }
            if let current = lease {
                guard current.id == id else { return .busy }
                switch action {
                case .stop:
                    lease = nil
                    checkPower()
                    return LidPower.owned ? .restoring : .ready
                case .renew: lease?.heartbeat = .now
                case .start, .status: break
                }
                return .running
            }
            guard !LidPower.owned else { return .restoring }
            guard action == .start else { return .ready }
            guard LidPower.safePower else { return .unsafe }
            guard LidPower.disabled == false else { return .busy }
            guard LidPower.start() else {
                checkPower()
                return LidPower.owned ? .restoring : .failed
            }
            lease = Lease(id: id, uid: uid)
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
