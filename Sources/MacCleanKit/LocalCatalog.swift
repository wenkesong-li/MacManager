import Foundation

/// The signed app and its nested menu extra share one offline resource tree.
package enum ManagerResources {
    package static let root: URL? = {
        let bundle = Bundle.main
        var roots = [bundle.resourceURL].compactMap { $0 }
        if bundle.bundleURL.deletingLastPathComponent().lastPathComponent == "LoginItems" {
            let contents = bundle.bundleURL.deletingLastPathComponent()
                .deletingLastPathComponent().deletingLastPathComponent()
            roots.append(contents.appendingPathComponent("Resources"))
        }
        #if DEBUG
        let tree = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        roots.append(tree.appendingPathComponent("Resources"))
        #endif
        return roots.first {
            FileManager.default.fileExists(atPath: $0.appendingPathComponent("Lucide/symbols.json").path)
        }
    }()
}

/// Keep the source template stable when names, counts or paths change.
/// Interpolated values are opaque and never become part of a format string.
public struct LocalPattern: ExpressibleByStringInterpolation {
    fileprivate let template: String
    fileprivate let arguments: [String]

    public struct StringInterpolation: StringInterpolationProtocol {
        fileprivate var text = ""
        fileprivate var values: [String] = []

        public init(literalCapacity: Int, interpolationCount: Int) {
            text.reserveCapacity(literalCapacity)
            values.reserveCapacity(interpolationCount)
        }

        public mutating func appendLiteral(_ value: String) { text += value }

        public mutating func appendInterpolation<Value>(_ value: Value) {
            text += "{\(values.count)}"
            values.append(String(describing: value))
        }
    }

    public init(stringLiteral value: String) {
        template = value
        arguments = []
    }

    public init(stringInterpolation value: StringInterpolation) {
        template = value.text
        arguments = value.values
    }

    fileprivate func render(_ translated: String) -> String? {
        var result = ""
        var used = Set<Int>()
        var rest = translated[...]
        while let brace = rest.firstIndex(of: "{") {
            result += rest[..<brace]
            let index = rest.index(after: brace)
            guard let end = rest[index...].firstIndex(of: "}"),
                  let slot = Int(rest[index..<end]), arguments.indices.contains(slot) else { return nil }
            result += arguments[slot]
            used.insert(slot)
            rest = rest[rest.index(after: end)...]
        }
        guard used.count == arguments.count else { return nil }
        return result + rest
    }
}

enum LocalCatalog {
    private final class Tables: @unchecked Sendable {
        let cache = NSCache<NSString, NSDictionary>()
        init() { cache.countLimit = 3 }
    }
    private static let tables = Tables()

    static func lookup(_ key: String, language: AppLanguage) -> String? {
        guard language != .zhHans, language != .en, language != .system else { return nil }
        let locale = language.rawValue as NSString
        if let cached = tables.cache.object(forKey: locale) { return cached[key] as? String }
        guard let url = ManagerResources.root?.appendingPathComponent("Translations/\(locale).json"),
              let data = try? Data(contentsOf: url),
              let values = try? JSONDecoder().decode([String: String].self, from: data) else { return nil }
        let table = values as NSDictionary
        tables.cache.setObject(table, forKey: locale)
        return table[key] as? String
    }
}

extension L10n {
    public static func format(_ source: LocalPattern,
                              _ english: @autoclosure () -> String,
                              _ russian: @autoclosure () -> String? = nil) -> String {
        let language = AppLanguage.current.resolved
        if language == .ru, let translated = russian() { return translated }
        if language == .zhHans { return source.render(source.template) ?? english() }
        if let text = LocalCatalog.lookup(source.template, language: language),
           let rendered = source.render(text) { return rendered }
        return english()
    }
}
