import Foundation
import LidBridge

/// The helper ties its lease to this connection. Never reconnect implicitly
/// after interruption, as an expired session must not start again on its own.
@MainActor
final class LidConnection {
    private let connection: NSXPCConnection
    private var closed = false
    private var reply: CheckedContinuation<LidAnswer, Never>?
    private var requestID = UUID()

    init?() {
        guard let rule = LidBridge.requirement(forHelper: true) else { return nil }
        connection = NSXPCConnection(machServiceName: LidBridge.service, options: .privileged)
        connection.remoteObjectInterface = NSXPCInterface(with: LidProtocol.self)
        connection.setCodeSigningRequirement(rule)
        let lost: @Sendable () -> Void = { [weak self] in
            Task { @MainActor in self?.close() }
        }
        connection.interruptionHandler = lost
        connection.invalidationHandler = lost
        connection.resume()
    }

    func request(_ action: LidAction) async -> LidAnswer {
        guard !closed, reply == nil else { return .disconnected }
        let id = UUID()
        requestID = id
        return await withCheckedContinuation { continuation in
            reply = continuation
            let finish: @Sendable (LidAnswer) -> Void = { [weak self] result in
                Task { @MainActor in
                    guard let self, self.requestID == id, let reply = self.reply else { return }
                    self.reply = nil
                    if result == .disconnected { self.close() }
                    reply.resume(returning: result)
                }
            }
            let proxy = connection.remoteObjectProxyWithErrorHandler { @Sendable _ in finish(.disconnected) }
            guard let helper = proxy as? LidProtocol else { finish(.disconnected); return }
            helper.perform(action.rawValue) { @Sendable value in
                finish(LidAnswer(rawValue: value) ?? .disconnected)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + (action == .status ? 4 : 12)) {
                finish(.disconnected)
            }
        }
    }

    func close() {
        guard !closed else { return }
        closed = true
        connection.invalidate()
        reply?.resume(returning: .disconnected)
        reply = nil
    }
}
