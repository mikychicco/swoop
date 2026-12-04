import AppKit
import CoreServices
import Foundation
import PDFKit
import UniformTypeIdentifiers

/// Everything Swoop looks at to decide where a new file belongs.
public struct FileFeatures: Sendable, Hashable {
    public var url: URL
    public var name: String
    public var ext: String
    public var nameTokens: [String]
    /// Most frequent tokens of the file's text (empty for binary files).
    public var textTokens: [String]
    /// Registrable domain the file was downloaded from ("bluefin.it"), from Finder's "Where from".
    public var sourceDomain: String?
    /// Tokens of the domain's brand label ("bluefin"), unless it is a generic host (Google Drive, WeTransfer…).
    public var domainTokens: [String]
    public var size: Int64
    public var modified: Date
    /// Last time the user opened the file, from Spotlight (nil if never recorded).
    public var lastUsed: Date?
    /// When the file was put in its current folder (copies keep their old modification date).
    public var added: Date?

    public init(
        url: URL, name: String, ext: String, nameTokens: [String], textTokens: [String] = [],
        sourceDomain: String? = nil, domainTokens: [String] = [], size: Int64 = 0,
        modified: Date = Date(), lastUsed: Date? = nil, added: Date? = nil
    ) {
        self.added = added
        self.url = url
        self.name = name
        self.ext = ext
        self.nameTokens = nameTokens
        self.textTokens = textTokens
        self.sourceDomain = sourceDomain
        self.domainTokens = domainTokens
        self.size = size
        self.modified = modified
        self.lastUsed = lastUsed
    }

    /// When the user last touched the file: the latest of modified, opened and put here.
    public var lastTouched: Date { max(modified, lastUsed ?? .distantPast, added ?? .distantPast) }
}

public enum FileInspector {
    /// Extensions browsers and tools use while a download or write is still in progress.
    public static let partialExtensions: Set<String> = [
        "crdownload", "download", "part", "partial", "tmp", "opdownload", "filepart",
    ]

    /// Hosts that say nothing about the project (file-sharing, mail, CDNs, AI chat apps).
    public static let genericDomainLabels: Set<String> = [
        "google", "googleusercontent", "googleapis", "gstatic", "drive", "docs", "dropbox",
        "dropboxusercontent", "wetransfer", "github", "githubusercontent", "gitlab", "amazonaws",
        "cloudfront", "akamaihd", "microsoft", "sharepoint", "onedrive", "live", "outlook", "office",
        "office365", "gmail", "mail", "yahoo", "whatsapp", "slack", "notion", "apple", "icloud", "box",
        "telegram", "wikipedia", "youtube", "linkedin", "facebook", "instagram", "fbcdn", "cdn",
        "windows", "figma", "canva", "zoom", "discord", "twitter", "bit", "localhost", "claude",
        "anthropic", "openai", "chatgpt", "oaiusercontent", "mozilla", "firefox", "chrome", "safari",
        "blob", "core", "storage", "cloudflare", "r2", "s3", "amazon", "imgur", "reddit", "medium",
        "substack", "arxiv", "researchgate", "scribd", "issuu", "pec", "aruba", "libero", "virgilio",
    ]

    /// Reads name, dates, download source and (optionally) a text sample.
    public static func features(of url: URL, readContent: Bool = true, maxChars: Int = 6000) -> FileFeatures {
        let name = url.lastPathComponent
        let ext = url.pathExtension.lowercased()
        let values = try? url.resourceValues(forKeys: [
            .fileSizeKey, .contentModificationDateKey, .totalFileSizeKey, .addedToDirectoryDateKey,
        ])
        let size = Int64(values?.fileSize ?? values?.totalFileSize ?? 0)
        let modified = values?.contentModificationDate ?? Date()

        let source = whereFroms(url).first(where: { $0.hasPrefix("http") })
        let domain = source.flatMap(registrableDomain(fromURL:))
        var domainTokens: [String] = []
        if let domain, let label = brandLabel(ofDomain: domain), !genericDomainLabels.contains(label) {
            domainTokens = Tokenizer.tokens(label)
        }

        var textTokens: [String] = []
        if readContent {
            let text = textSample(of: url, maxChars: maxChars)
            textTokens = Tokenizer.topTokens(Tokenizer.tokens(text), limit: 60)
        }

        return FileFeatures(
            url: url, name: name, ext: ext, nameTokens: Tokenizer.nameTokens(name),
            textTokens: textTokens, sourceDomain: domain, domainTokens: domainTokens, size: size,
            modified: modified, lastUsed: lastUsedDate(url), added: values?.addedToDirectoryDate
        )
    }

    /// Answered without asking Launch Services, whose type lookups can come back empty under load.
    static let knownTextExtensions: Set<String> = [
        "pdf", "docx", "doc", "rtf", "rtfd", "odt", "md", "markdown", "txt", "text", "csv", "tsv",
        "json", "xml", "html", "htm", "yaml", "yml", "log", "tex", "ini", "eml",
    ]

    /// True if Swoop knows how to pull text out of this kind of file.
    public static func canReadText(ext: String) -> Bool {
        if knownTextExtensions.contains(ext) { return true }
        guard let type = UTType(filenameExtension: ext) else { return false }
        return type.conforms(to: .text) || type.conforms(to: .pdf)
    }

    /// Up to `maxChars` characters of the file's text. Empty for unsupported or unreadable files.
    public static func textSample(of url: URL, maxChars: Int) -> String {
        let ext = url.pathExtension.lowercased()
        // Screenshots and photos of documents: text recognised on this Mac (see TextRecognizer for the cost limits).
        if TextRecognizer.isImage(ext: ext) { return TextRecognizer.text(ofImageAt: url, maxChars: maxChars) }
        guard canReadText(ext: ext) else { return "" }
        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 50_000_000 { return "" }

        if ext == "pdf" {
            guard let document = PDFDocument(url: url) else { return "" }
            var text = ""
            for index in 0..<min(document.pageCount, 3) {
                text += (document.page(at: index)?.string ?? "") + "\n"
                if text.count >= maxChars { break }
            }
            // No text layer: a scan. Recognise its first pages instead (at most TextRecognizer.maxPDFPages).
            // If recognition finds nothing, keep the little text PDFKit did read.
            if text.trimmingCharacters(in: .whitespacesAndNewlines).count < 30 {
                let scanned = TextRecognizer.text(ofScannedPDFAt: url, maxChars: maxChars)
                if !scanned.isEmpty { return scanned }
            }
            return String(text.prefix(maxChars))
        }
        if ["docx", "doc", "rtf", "rtfd", "odt"].contains(ext) {
            let attributed = try? NSAttributedString(url: url, options: [:], documentAttributes: nil)
            return String((attributed?.string ?? "").prefix(maxChars))
        }
        let data = readPrefix(of: url, bytes: maxChars * 2)
        return String(String(decoding: data, as: UTF8.self).prefix(maxChars))
    }

    /// Reads the first bytes of a file. Right after a download the system can refuse to open a file for a few
    /// milliseconds ("Operation not permitted") while it processes the new file and its "Where from" attribute.
    /// Only that error is retried briefly (about 0.2 s at most); any other failure returns at once.
    /// An open that works but reads nothing from a non-empty file is also retried once.
    private static func readPrefix(of url: URL, bytes: Int) -> Data {
        var handle: FileHandle?
        for attempt in 0..<40 {
            do {
                handle = try FileHandle(forReadingFrom: url)
                break
            } catch {
                guard isTransientOpenError(error), attempt < 39 else { return Data() }
                usleep(5_000)
            }
        }
        guard let handle else { return Data() }
        defer { try? handle.close() }
        var data = (try? handle.read(upToCount: bytes)) ?? Data()
        if data.isEmpty, ((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) > 0 {
            try? handle.seek(toOffset: 0)
            data = (try? handle.read(upToCount: bytes)) ?? Data()
        }
        return data
    }

    private static func isTransientOpenError(_ error: Error) -> Bool {
        let ns = error as NSError
        if ns.domain == NSPOSIXErrorDomain { return ns.code == Int(EPERM) }
        let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError
        return underlying?.domain == NSPOSIXErrorDomain && underlying?.code == Int(EPERM)
    }

    /// Finder's "Where from" list (download URL, referrer), read from the extended attribute.
    public static func whereFroms(_ url: URL) -> [String] {
        let attribute = "com.apple.metadata:kMDItemWhereFroms"
        let length = getxattr(url.path, attribute, nil, 0, 0, 0)
        guard length > 0 else { return [] }
        var data = Data(count: length)
        let read = data.withUnsafeMutableBytes { buffer in
            getxattr(url.path, attribute, buffer.baseAddress, length, 0, 0)
        }
        guard read == length,
              let list = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String]
        else { return [] }
        return list
    }

    /// "https://www.docs.bluefin.it/x.pdf" → "bluefin.it"
    public static func registrableDomain(fromURL string: String) -> String? {
        guard var host = URL(string: string)?.host?.lowercased(), !host.isEmpty else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        let parts = host.split(separator: ".").map(String.init)
        guard parts.count >= 2 else { return host }
        let secondLevel = ["co", "com", "org", "gov", "ac", "net", "edu", "ne", "or"]
        if parts.count >= 3, secondLevel.contains(parts[parts.count - 2]) {
            return parts.suffix(3).joined(separator: ".")
        }
        return parts.suffix(2).joined(separator: ".")
    }

    /// "bluefin.it" → "bluefin"; "acme.co.uk" → "acme"
    public static func brandLabel(ofDomain domain: String) -> String? {
        domain.split(separator: ".").first.map(String.init)
    }

    /// Spotlight's record of when the user last opened the file.
    public static func lastUsedDate(_ url: URL) -> Date? {
        guard let item = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL) else { return nil }
        return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
    }
}
