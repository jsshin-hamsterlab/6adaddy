import Foundation

struct HybridMergeResult: Equatable {
    let text: String
    let replacements: Int
}

enum TextPostProcessor {
    private struct WordParts {
        let prefix: String
        let core: String
        let suffix: String
    }

    private static let englishPattern = try! NSRegularExpression(
        pattern: "^[A-Za-z][A-Za-z0-9+_.#/-]*$",
        options: []
    )
    private static let builtinPhraseReplacements: [(source: String, target: String)] = [
        ("프로버전", "Pro version"),
        ("프로 버전", "Pro version"),
    ]

    static func normalizeForInsertion(_ text: String) -> String {
        text
            .precomposedStringWithCanonicalMapping
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func englishTokenRatio(in text: String) -> Double {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return 0 }
        let englishCount = words.reduce(into: 0) { partialResult, word in
            if let parts = splitWord(word), isEnglishToken(parts.core) {
                partialResult += 1
            }
        }
        return Double(englishCount) / Double(words.count)
    }

    static func containsAnyDictionaryWord(text: String, dictionary: [String]) -> Bool {
        let words = dictionaryEnglishWords(from: dictionary)
        guard !words.isEmpty else { return false }
        return words.contains { word in
            text.range(
                of: word,
                options: [.caseInsensitive, .diacriticInsensitive]
            ) != nil
        }
    }

    static func mergePrimaryWithFallback(
        primary: String,
        fallback: String,
        dictionary: [String]
    ) -> HybridMergeResult {
        let primaryWords = primary.split(whereSeparator: \.isWhitespace).map(String.init)
        let fallbackWords = fallback.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !primaryWords.isEmpty else {
            return HybridMergeResult(text: normalizeForInsertion(primary), replacements: 0)
        }

        let canonicalMap = dictionaryCanonicalMap(dictionary)
        var mergedWords = primaryWords
        var replacements = 0

        for index in 0..<min(primaryWords.count, fallbackWords.count) {
            guard let fallbackParts = splitWord(fallbackWords[index]),
                  isEnglishToken(fallbackParts.core)
            else {
                continue
            }

            let replacementCore =
                canonicalMap[fallbackParts.core.lowercased()] ?? fallbackParts.core

            if let primaryParts = splitWord(primaryWords[index]) {
                if !isEnglishToken(primaryParts.core)
                    || primaryParts.core.caseInsensitiveCompare(replacementCore) != .orderedSame
                {
                    mergedWords[index] = replaceCore(in: primaryWords[index], with: replacementCore)
                    replacements += 1
                } else if primaryParts.core != replacementCore {
                    mergedWords[index] = replaceCore(in: primaryWords[index], with: replacementCore)
                    replacements += 1
                }
            } else {
                mergedWords[index] = replacementCore
                replacements += 1
            }
        }

        let merged = mergedWords.joined(separator: " ")
        return HybridMergeResult(text: applySafeEnglishNormalization(merged, dictionary: dictionary), replacements: replacements)
    }

    static func applySafeEnglishNormalization(_ text: String, dictionary: [String]) -> String {
        let phraseReplacements = phraseReplacements(from: dictionary)
        let phraseNormalized = applyPhraseReplacements(text, replacements: phraseReplacements)
        let canonicalMap = dictionaryCanonicalMap(dictionary)
        guard !canonicalMap.isEmpty else {
            return normalizeForInsertion(phraseNormalized)
        }

        let words = phraseNormalized.split(whereSeparator: \.isWhitespace).map(String.init)
        let normalizedWords = words.map { word in
            guard let parts = splitWord(word), isEnglishToken(parts.core) else {
                return word
            }

            guard let canonical = canonicalMap[parts.core.lowercased()] else {
                return word
            }

            return parts.prefix + canonical + parts.suffix
        }

        return normalizeForInsertion(normalizedWords.joined(separator: " "))
    }

    private static func dictionaryCanonicalMap(_ dictionary: [String]) -> [String: String] {
        dictionary.reduce(into: [:]) { result, raw in
            let word = normalizeForInsertion(raw)
            guard !word.isEmpty else { return }
            guard !word.contains("=") else { return }
            result[word.lowercased()] = word
        }
    }

    private static func dictionaryEnglishWords(from dictionary: [String]) -> [String] {
        var words: [String] = []
        for entry in dictionary {
            let normalized = normalizeForInsertion(entry)
            guard !normalized.isEmpty else { continue }
            if normalized.contains("=") {
                let parts = normalized.split(separator: "=", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
                guard parts.count == 2 else { continue }
                words.append(contentsOf: parts[1].split(whereSeparator: \.isWhitespace).map(String.init))
            } else {
                words.append(normalized)
            }
        }
        return words
    }

    private static func phraseReplacements(from dictionary: [String]) -> [(source: String, target: String)] {
        var merged = builtinPhraseReplacements
        for entry in dictionary {
            let normalized = normalizeForInsertion(entry)
            guard normalized.contains("=") else { continue }
            let parts = normalized.split(separator: "=", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { continue }
            merged.append((parts[0], parts[1]))
        }
        return merged.sorted { $0.source.count > $1.source.count }
    }

    private static func applyPhraseReplacements(
        _ text: String,
        replacements: [(source: String, target: String)]
    ) -> String {
        guard !replacements.isEmpty else { return text }
        var output = text
        for replacement in replacements {
            output = output.replacingOccurrences(
                of: replacement.source,
                with: replacement.target,
                options: [.caseInsensitive, .diacriticInsensitive]
            )
        }
        return output
    }

    private static func isEnglishToken(_ token: String) -> Bool {
        guard !token.isEmpty else { return false }
        let range = NSRange(location: 0, length: token.utf16.count)
        return englishPattern.firstMatch(in: token, options: [], range: range) != nil
    }

    private static func splitWord(_ word: String) -> WordParts? {
        guard !word.isEmpty else { return nil }

        let scalars = Array(word.unicodeScalars)
        guard let start = scalars.firstIndex(where: { $0.properties.isAlphabetic || $0.properties.numericType != nil }),
              let end = scalars.lastIndex(where: { $0.properties.isAlphabetic || $0.properties.numericType != nil }),
              start <= end
        else {
            return nil
        }

        let scalarView = word.unicodeScalars
        guard let startIndex = scalarView.index(scalarView.startIndex, offsetBy: start, limitedBy: scalarView.endIndex),
              let endIndex = scalarView.index(scalarView.startIndex, offsetBy: end, limitedBy: scalarView.endIndex)
        else {
            return nil
        }

        let coreStart = String.Index(startIndex, within: word) ?? word.startIndex
        let coreEndInclusive = String.Index(endIndex, within: word) ?? word.endIndex
        let coreEnd = word.index(after: coreEndInclusive)

        return WordParts(
            prefix: String(word[..<coreStart]),
            core: String(word[coreStart..<coreEnd]),
            suffix: String(word[coreEnd...])
        )
    }

    private static func replaceCore(in word: String, with replacement: String) -> String {
        guard let parts = splitWord(word) else {
            return replacement
        }
        return parts.prefix + replacement + parts.suffix
    }
}
