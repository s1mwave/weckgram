import Foundation
import Postbox

/// A word or phrase whose messages Weckgram dims.
public struct WeckKeywordRule: Codable, Equatable {
    public let id: Int64
    public let text: String
    public var wholeWord: Bool

    public init(id: Int64, text: String, wholeWord: Bool) {
        self.id = id
        self.text = text
        self.wholeWord = wholeWord
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: StringCodingKey.self)
        self.id = try container.decode(Int64.self, forKey: "id")
        self.text = try container.decode(String.self, forKey: "text")
        self.wholeWord = try container.decode(Int32.self, forKey: "wholeWord") != 0
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: StringCodingKey.self)
        try container.encode(self.id, forKey: "id")
        try container.encode(self.text, forKey: "text")
        try container.encode((self.wholeWord ? 1 : 0) as Int32, forKey: "wholeWord")
    }

    func matches(_ string: String) -> Bool {
        if self.text.isEmpty {
            return false
        }
        var searchRange = string.startIndex ..< string.endIndex
        while let range = string.range(of: self.text, options: [.caseInsensitive, .diacriticInsensitive], range: searchRange) {
            if !self.wholeWord {
                return true
            }
            let startsWord = range.lowerBound == string.startIndex || !isWordCharacter(string[string.index(before: range.lowerBound)])
            let endsWord = range.upperBound == string.endIndex || !isWordCharacter(string[range.upperBound])
            if startsWord && endsWord {
                return true
            }
            if range.lowerBound == string.endIndex {
                return false
            }
            searchRange = string.index(after: range.lowerBound) ..< string.endIndex
        }
        return false
    }
}

private func isWordCharacter(_ character: Character) -> Bool {
    return character.isLetter || character.isNumber || character == "_"
}

public extension WeckSettings {
    static let maxKeywordRuleCount: Int = 100

    func keywordFilterMatches(_ text: String) -> Bool {
        if !self.keywordFilterEnabled || text.isEmpty {
            return false
        }
        return self.keywordRules.contains(where: { $0.matches(text) })
    }
}
