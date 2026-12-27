#!/usr/bin/env swift
// Release-only verification against the public key embedded by build-dmg.sh.
// This helper never reads the signing secret. Sparkle separately verifies the
// feed using the same signing key source used by generate_appcast.
import CryptoKit
import Foundation

enum VerificationFailure: Error, CustomStringConvertible {
    case invalid(String)
    var description: String {
        switch self { case .invalid(let message): return message }
    }
}

func require(_ condition: Bool, _ message: String) throws {
    guard condition else { throw VerificationFailure.invalid(message) }
}

func secureURL(_ value: String) -> URL? {
    guard let url = URL(string: value), url.scheme == "https",
          let host = url.host, !host.isEmpty,
          url.user == nil, url.password == nil, url.fragment == nil else { return nil }
    return url
}

let signatureNamespace = "http://www.andymatuschak.org/xml-namespaces/sparkle"

// build-dmg.sh permits one to three numeric CFBundleVersion components.
// Compare these as numbers and treat aliases such as 1.2 and 1.2.0 alike.
func buildNumber(_ text: String?) throws -> [UInt64] {
    guard let value = text?.trimmingCharacters(in: .whitespacesAndNewlines),
          value.range(of: #"\A[0-9]+(\.[0-9]+){0,2}\z"#, options: .regularExpression) != nil else {
        throw VerificationFailure.invalid("A delta requires a numeric deltaFrom and target build version")
    }
    let parts = value.split(separator: ".")
    let numbers = parts.compactMap { UInt64($0) }
    try require(numbers.count == parts.count, "Delta build version exceeds the supported range")
    return numbers + Array(repeating: 0, count: 3 - numbers.count)
}

func verify(_ enclosure: XMLElement, delta: Bool, directory: URL, prefix: URL,
            publicKey: Curve25519.Signing.PublicKey) throws {
    guard let source = enclosure.attribute(forName: "url")?.stringValue,
          let remoteURL = secureURL(source), remoteURL.query == nil else {
        throw VerificationFailure.invalid("Archive URL must use HTTPS without credentials, query or a fragment")
    }
    let name = remoteURL.lastPathComponent
    try require(!name.isEmpty && name != "." && name != ".." && !name.contains("/") &&
                !name.contains("\\") && !name.contains("%") && name.rangeOfCharacter(from: .controlCharacters) == nil,
                "Invalid archive filename")
    let extensions = delta ? ["delta"] : ["dmg", "zip"]
    try require(extensions.contains(remoteURL.pathExtension.lowercased()), "Unsupported archive extension")
    let expectedURL = prefix.appendingPathComponent(name)
    try require(remoteURL == expectedURL, "Archive URL does not match the configured download prefix")
    let archiveURL = directory.appendingPathComponent(name)
    try require(archiveURL.resolvingSymlinksInPath().path == archiveURL.path &&
                archiveURL.deletingLastPathComponent() == directory, "Archive is outside the release directory")
    let resource = try archiveURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
    try require(resource.isRegularFile == true && resource.isSymbolicLink != true, "Archive is not a regular file")
    let archive = try Data(contentsOf: archiveURL, options: .mappedIfSafe)
    guard let lengthText = enclosure.attribute(forName: "length")?.stringValue,
          let length = UInt64(lengthText), length > 0, length == UInt64(archive.count) else {
        throw VerificationFailure.invalid("Archive length must be positive and match the file exactly")
    }
    guard let encodedSignature = enclosure.attribute(forLocalName: "edSignature", uri: signatureNamespace)?.stringValue,
          let signature = Data(base64Encoded: encodedSignature), signature.count == 64 else {
        throw VerificationFailure.invalid("Every archive needs a valid base64 Ed25519 signature of exactly 64 bytes")
    }
    try require(publicKey.isValidSignature(signature, for: archive), "Archive signature does not match the configured public key or archive bytes")
}

do {
    let args = CommandLine.arguments
    try require(args.count == 5, "Expected feed, archive directory, public key and HTTPS download prefix")
    guard let keyData = Data(base64Encoded: args[3]), keyData.count == 32 else {
        throw VerificationFailure.invalid("Configured public key must decode to exactly 32 bytes")
    }
    let publicKey = try Curve25519.Signing.PublicKey(rawRepresentation: keyData)
    guard let prefix = secureURL(args[4]), prefix.query == nil else {
        throw VerificationFailure.invalid("Download prefix must be HTTPS without credentials, query or fragment")
    }
    let archiveDirectory = URL(fileURLWithPath: args[2], isDirectory: true).resolvingSymlinksInPath()
    let xml = try XMLDocument(contentsOf: URL(fileURLWithPath: args[1]), options: .nodeLoadExternalEntitiesNever)
    let items = try xml.nodes(forXPath: "/rss/channel/item")
    try require(!items.isEmpty, "Generated feed contains no update items")
    for item in items {
        let enclosures = try item.nodes(forXPath: "enclosure")
        guard enclosures.count == 1, let archive = enclosures[0] as? XMLElement else {
            throw VerificationFailure.invalid("Each update must contain exactly one archive enclosure")
        }
        try verify(archive, delta: false, directory: archiveDirectory, prefix: prefix, publicKey: publicKey)

        let containers = try item.nodes(forXPath: "*[local-name()='deltas']")
        guard !containers.isEmpty else { continue }
        guard containers.count == 1, let deltas = containers[0] as? XMLElement,
              deltas.uri == signatureNamespace, let entry = item as? XMLElement else {
            throw VerificationFailure.invalid("Expected a single sparkle:deltas element")
        }
        let versions = entry.elements(forLocalName: "version", uri: signatureNamespace)
        try require(versions.count == 1, "Delta target requires exactly one sparkle:version")
        let target = try buildNumber(versions[0].stringValue)
        let patches = try deltas.nodes(forXPath: "*")
        try require(!patches.isEmpty, "Empty sparkle:deltas element")
        var sources = Set<[UInt64]>()
        for child in patches {
            guard let patch = child as? XMLElement, patch.name == "enclosure", (patch.uri ?? "").isEmpty else {
                throw VerificationFailure.invalid("Expected enclosure inside sparkle:deltas")
            }
            let from = try buildNumber(patch.attribute(forLocalName: "deltaFrom", uri: signatureNamespace)?.stringValue)
            try require(from.lexicographicallyPrecedes(target), "Delta source must precede the target build")
            try require(sources.insert(from).inserted, "Duplicate deltaFrom for the same update")
            try verify(patch, delta: true, directory: archiveDirectory, prefix: prefix, publicKey: publicKey)
        }
    }
} catch {
    FileHandle.standardError.write(Data("ERROR: update feed verification failed: \(error)\n".utf8))
    exit(1)
}
