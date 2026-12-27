import AppKit
import Observation
import MacCleanKit
@preconcurrency import ScreenCaptureKit

/// Passive checks must never ask macOS to display a consent dialog. A real
/// ScreenCaptureKit request is made only for a user-initiated check or capture.
@MainActor
@Observable
final class CapturePermission {
    static let shared = CapturePermission()

    private(set) var granted = false
    private(set) var denied = false
    private(set) var checking = false
    private(set) var failure: String?
    private var lastPreflight: Bool?

    private init() {}

    func refresh() async {
        guard !checking else { return }
        let current = CGPreflightScreenCaptureAccess()
        // A negative preflight alone is inconclusive. Keep a verified result
        // until the preflight changes, or an actual capture reports a denial.
        guard current != lastPreflight else { return }
        lastPreflight = current
        granted = current
        if current { denied = false }
        failure = nil
    }

    func request() async {
        guard !checking else { return }
        _ = try? await content(recheck: true)
    }

    /// Return the same content we verified to the screenshot operation. Don't
    /// retain window lists or copy them into application settings.
    func content(recheck: Bool = false) async throws -> SCShareableContent {
        await refresh()
        guard !checking else { throw CancellationError() }
        guard !denied || recheck else { throw AccessDenied() }
        checking = true
        defer { checking = false }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            lastPreflight = CGPreflightScreenCaptureAccess()
            granted = true
            denied = false
            failure = nil
            return content
        } catch {
            if recordDenial(error) { throw AccessDenied() }
            if Self.isCancelled(error) { throw CancellationError() }
            denied = false
            failure = error.localizedDescription
            throw error
        }
    }

    struct AccessDenied: Error {}

    static func isCancelled(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        let reason = error as NSError
        return (reason.domain == SCStreamErrorDomain && reason.code == SCStreamError.Code.userStopped.rawValue)
            || (reason.domain == NSCocoaErrorDomain && reason.code == NSUserCancelledError)
    }

    func recordDenial(_ error: Error) -> Bool {
        if error is AccessDenied { return true }
        let reason = error as NSError
        guard reason.domain == SCStreamErrorDomain,
              reason.code == SCStreamError.Code.userDeclined.rawValue else { return false }
        granted = false
        denied = true
        failure = nil
        return true
    }
}
