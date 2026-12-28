import CryptoKit
import Foundation
import Security

// No file names, shell commands, sleep durations or settings cross this boundary.
@objc(MacManagerLidProtocol) public protocol LidProtocol {
    func perform(_ action: Int, reply: @escaping (Int) -> Void)
}

public enum LidAction: Int, Sendable {
    // Append only. A previous helper must reject the new requests.
    case status = 1, start, renew, stop
    case protectionSupport, allowSleep, startProtected
}
public enum LidAnswer: Int, Sendable {
    case ready = 1, running, busy, unsafe, failed, restoring, disconnected
    case supported, corrected, renewedAfterCorrection, conflict
}

public enum LidBridge {
    public static let appID = "com.wenkesongli.MacManager"
    public static let service = appID + ".LidHelper"
    public static let limit = 8 * 3600

    // Mirror the local certificate pin used by the host's designated requirement.
    // Ad hoc builds have no trustworthy peer identity and cannot enable lid mode.
    public static func requirement(forHelper: Bool) -> String? {
        var code: SecCode?
        var target: SecStaticCode?
        var info: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &target) == errSecSuccess, let target,
              SecCodeCopySigningInformation(target, .init(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let certificates = (info as? [CFString: Any])?[kSecCodeInfoCertificates] as? [SecCertificate],
              let leaf = certificates.first else { return nil }
        let fingerprint = Insecure.SHA1.hash(data: SecCertificateCopyData(leaf) as Data)
            .map { String(format: "%02x", $0) }.joined()
        let id = forHelper ? service : appID
        let rule = "identifier \"\(id)\" and certificate leaf = H\"\(fingerprint)\" and !entitlement[\"com.apple.security.get-task-allow\"]"
        var validated: SecRequirement?
        guard SecRequirementCreateWithString(rule as CFString, [], &validated) == errSecSuccess else { return nil }
        return rule
    }
}
