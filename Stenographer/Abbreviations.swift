import Foundation

/// Writes "for example" in full and "et cetera" as "etc.", with the punctuation around them.
/// The number normaliser changes "for example" to "e.g.", and the speech model writes "etc." as
/// a sentence of its own: "How are you? Etc. Etc."
enum Abbreviations {
    static func corrected(_ text: String) -> String {
        etCeteraWithCommas(forExampleInFull(text))
    }

    /// "next week, e.g.?" → "next week, for example?". A capital letter at the start of a sentence.
    private static func forExampleInFull(_ text: String) -> String {
        text.replacing(/(^|[.?!]\s+)?\be\.g\b\.*/.ignoresCase()) { match in
            let phrase = match.1 == nil ? "for example" : "\(match.1!)For example"
            let isLastInText = match.range.upperBound == text.endIndex
            return phrase + (isLastInText ? "." : "")
        }
    }

    /// "How are you? Etc. etcetera." → "How are you, etc., etc."
    private static func etCeteraWithCommas(_ text: String) -> String {
        text.replacing(/[.?!,]?\s*\b(?:et ?cetera|etc)\b\.*/.ignoresCase()) { match in
            match.range.lowerBound == text.startIndex ? "Etc." : ", etc."
        }
    }
}
