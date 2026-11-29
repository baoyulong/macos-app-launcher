import Foundation

public struct SearchTerms: Codable, Equatable, Sendable {
    private let names: [String]
    private let aliases: [String]

    public init(names: [String]) {
        self.names = Self.unique(names.map(Self.normalize))
        var aliases: [String] = []
        for name in names {
            guard let latin = name.applyingTransform(.toLatin, reverse: false), latin != name else { continue }
            aliases.append(Self.normalize(latin))
            let initials = latin.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).compactMap(\.first)
            if initials.count > 1 { aliases.append(Self.normalize(String(initials))) }
        }
        self.aliases = Self.unique(aliases)
    }

    public static func normalize(_ text: String) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
        return String(folded.filter { $0.isLetter || $0.isNumber })
    }

    public func rank(for normalizedQuery: String) -> Int? {
        guard !normalizedQuery.isEmpty else { return nil }
        if names.contains(normalizedQuery) { return 0 }
        if names.contains(where: { $0.hasPrefix(normalizedQuery) }) { return 1 }
        if aliases.contains(normalizedQuery) { return 2 }
        if aliases.contains(where: { $0.hasPrefix(normalizedQuery) }) { return 3 }
        if names.contains(where: { $0.contains(normalizedQuery) }) { return 4 }
        if aliases.contains(where: { $0.contains(normalizedQuery) }) { return 5 }
        return nil
    }

    private static func unique(_ input: [String]) -> [String] {
        var seen = Set<String>()
        return input.filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}
