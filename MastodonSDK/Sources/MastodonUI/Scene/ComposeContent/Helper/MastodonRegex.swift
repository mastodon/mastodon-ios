//
//  MastodonRegex.swift
//  Mastodon
//
//  Created by MainasuK Cirno on 2021-5-14.
//

import Foundation

public enum MastodonRegex {
    /// mention,  hashtag.
    /// @...
    /// #...
    public static let highlightPattern = "(?:@([a-zA-Z0-9_]+)(@[a-zA-Z0-9_.-]+)?|#([^\\s.]+))"
    /// emoji
    /// :shortcode:
    /// accept ^\B: or \s: but not accept \B: to force user input a space to make emoji take effect
    /// precondition :\B with following space
    public static let emojiPattern = "(?:(^\\B:|\\s:)([a-zA-Z0-9_]+)(:\\B(?=\\s)))"
    /// mention, hashtag, emoji
    /// @…
    /// #…
    /// :…
    public static let autoCompletePattern = "(?:\(autoCompleteMention)|\(autoCompleteHashtag)|\(autoCompleteEmoji))"
    
    private static let autoCompleteMention = #"@([a-zA-Z0-9_]+)(@[\p{L}0-9_.-]+)?"# // the domain can contain non-ascii characters, the username cannot
    
    private static let autoCompleteHashtag = #"#([^\s.]+)"#
    
    private static let autoCompleteEmoji = #"(^\B:|\s:)([a-zA-Z0-9_]+)"#
    
    public static func autoCompleteRange(in text: String, before cursor: String.Index) -> Range<String.Index>? {
        
        func expandedAutocompleteRangeStillIncludingCursor(from start: String.Index) -> Range<String.Index>? {
            guard let result = text.firstMatch(pattern: autoCompletePattern, range: NSRange(start..<text.endIndex, in: text)), let range = Range(result.range, in: text), range.lowerBound == start, range.upperBound >= cursor else { return nil }
            return range
        }
        
        guard let mostRecentStartSymbolIndex = text[..<cursor].lastIndex(where: { $0 == "@" || $0 == "#" || $0 == ":" }) else { return nil }
        if text[mostRecentStartSymbolIndex] == "@", let earlierIndex = text[..<mostRecentStartSymbolIndex].lastIndex(of: "@"), let range = expandedAutocompleteRangeStillIncludingCursor(from: earlierIndex) {
            // usernames can have the domain included, which adds a second "@"
            return range
        }
        return expandedAutocompleteRangeStillIncludingCursor(from: mostRecentStartSymbolIndex)
    }

    public enum Search {
        public static let username = "^@?[a-z0-9_-]+(@[\\S]+)?$"

        /// See: https://github.com/mastodon/mastodon/blob/main/app/javascript/mastodon/utils/hashtags.ts
        public static var hashtag: String {
            let word = "\\p{L}\\p{M}\\p{N}\\p{Pc}"
            let alpha = "\\p{L}\\p{M}"
            let hashtag_separators = "_\\u00b7\\u200c"

            return "^(([\(word)_][\(word)\(hashtag_separators)]*[\(alpha)\(hashtag_separators)][\(word)\(hashtag_separators)]*[\(word)_])|([\(word)_]*[\(alpha)][\(word)_]*))$"
        }
    }
}

