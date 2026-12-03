import Foundation

/// Turns file names, folder names and document text into normalized search tokens.
///
/// "Acme_OffertaFinale-v2 (copia).pdf" becomes ["acme", "offerta"]:
/// split on separators, camelCase humps and letter/digit boundaries, lowercase,
/// fold accents, then drop stopwords, version numbers and file-name noise.
public enum Tokenizer {
    /// Words that carry no routing signal (English, Italian and common file-name noise).
    public static let stopwords: Set<String> = [
        // English
        "an", "the", "and", "or", "of", "for", "to", "in", "on", "at", "by", "with", "from", "is", "are",
        "was", "were", "be", "been", "this", "that", "these", "those", "it", "its", "as", "not", "but",
        "if", "then", "than", "so", "we", "you", "your", "our", "my", "me", "he", "she", "they", "them",
        "his", "her", "their", "will", "can", "may", "all", "any", "each", "per", "via", "into", "about",
        "has", "have", "had", "do", "does", "did", "there", "here", "what", "which", "who", "also",
        // Italian
        "il", "lo", "la", "gli", "le", "un", "uno", "una", "di", "del", "dello", "della", "dei", "degli",
        "delle", "da", "dal", "dalla", "dai", "con", "su", "sul", "sulla", "tra", "fra", "ed", "che",
        "non", "si", "al", "allo", "alla", "ai", "agli", "alle", "nel", "nello", "nella", "nei", "negli",
        "nelle", "come", "anche", "sono", "questo", "questa", "quello", "quella", "suo", "sua", "loro",
        "piu", "ma", "dell", "nell", "sull", "dall", "all", "quell", "ci", "ne", "se", "mi", "ti", "vi",
        // File-name noise
        "copy", "copia", "final", "finale", "def", "definitivo", "definitiva", "new", "nuovo", "nuova",
        "untitled", "senza", "titolo", "document", "documento", "doc", "docx", "file", "img", "image",
        "pdf", "jpg", "jpeg", "png", "heic", "xlsx", "xls", "pptx", "ppt", "txt", "md", "csv", "zip",
        "download", "downloads", "version", "ver", "rev", "edit", "edited", "tmp", "temp", "dsc",
    ]

    /// Words that scanners, cameras, phones and apps put in default file names ("scan_0042",
    /// "IMG_2041", "Screenshot 2026-…", "WhatsApp Image …"). They say how a file was made, not
    /// what it is about, so they count for little when matching.
    public static let defaultNameWords: Set<String> = [
        "scan", "scansione", "scanned", "screenshot", "schermata", "screen", "shot", "photo", "foto",
        "pxl", "whatsapp", "telegram", "signal", "video", "audio", "recording", "registrazione",
        "attachment", "allegato", "export", "output", "notes", "note", "misc", "varie",
    ]

    /// All tokens in `text`, in order (duplicates kept, so callers can count frequency).
    public static func tokens(_ text: String) -> [String] {
        var out: [String] = []
        for raw in splitWords(text) {
            let token = normalize(raw)
            guard token.count >= 2 else { continue }
            if token.allSatisfy(\.isNumber) {
                // Keep plausible years: they are real signal for folders like "Taxes 2025".
                if token.count == 4, let year = Int(token), (1990...2099).contains(year) {
                    out.append(token)
                }
                continue
            }
            if stopwords.contains(token) { continue }
            out.append(token)
        }
        return out
    }

    /// Tokens of a file name without its extension.
    public static func nameTokens(_ fileName: String) -> [String] {
        let base = (fileName as NSString).deletingPathExtension
        return tokens(base.isEmpty ? fileName : base)
    }

    /// The `limit` most frequent tokens of `tokens`, most frequent first (ties: first seen).
    public static func topTokens(_ tokens: [String], limit: Int) -> [String] {
        var counts: [String: Int] = [:]
        var order: [String] = []
        for token in tokens {
            if counts[token] == nil { order.append(token) }
            counts[token, default: 0] += 1
        }
        let position = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        return order
            .sorted { (counts[$0]!, -position[$0]!) > (counts[$1]!, -position[$1]!) }
            .prefix(limit)
            .map { $0 }
    }

    static func normalize(_ word: String) -> String {
        word.folding(
            options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
    }

    /// Splits on non-alphanumerics, camelCase humps and letter/digit boundaries.
    static func splitWords(_ text: String) -> [String] {
        var words: [String] = []
        var current = ""
        var previous: Character?
        let chars = Array(text)
        for (index, char) in chars.enumerated() {
            guard char.isLetter || char.isNumber else {
                if !current.isEmpty { words.append(current); current = "" }
                previous = nil
                continue
            }
            if let prev = previous {
                let nextIsLower = index + 1 < chars.count && chars[index + 1].isLowercase
                let boundary =
                    (prev.isLowercase && char.isUppercase)
                    || (prev.isLetter && char.isNumber)
                    || (prev.isNumber && char.isLetter)
                    || (prev.isUppercase && char.isUppercase && nextIsLower)
                if boundary, !current.isEmpty { words.append(current); current = "" }
            }
            current.append(char)
            previous = char
        }
        if !current.isEmpty { words.append(current) }
        return words
    }
}
