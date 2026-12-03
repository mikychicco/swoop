import Foundation

/// A file that already lives in a destination folder. Its tokens describe what the folder holds.
public struct MemberFile: Sendable, Codable, Hashable {
    /// Path relative to the folder ("offer.pdf", or "docs/spec.md" inside a code repo).
    public var relativePath: String
    public var ext: String
    public var nameTokens: [String]
    /// Tokens from the file's text. Empty unless the file was sampled for content.
    public var textTokens: [String]
    /// When the file arrived in the folder (falls back to modification date).
    public var added: Date
    public var modified: Date

    public init(
        relativePath: String, ext: String, nameTokens: [String], textTokens: [String] = [],
        added: Date, modified: Date
    ) {
        self.relativePath = relativePath
        self.ext = ext
        self.nameTokens = nameTokens
        self.textTokens = textTokens
        self.added = added
        self.modified = modified
    }

    public var fileName: String { (relativePath as NSString).lastPathComponent }
}

/// One possible destination: a folder under a project root, described by its name,
/// its place in the tree and the files already inside it.
public struct FolderProfile: Sendable, Codable, Identifiable, Hashable {
    public var id: String { path }
    /// Absolute path.
    public var path: String
    /// Path relative to its project root, for display ("Acme Robotics/Invoices").
    public var displayName: String
    /// Tokens of the folder's own name.
    public var nameTokens: [String]
    /// Tokens of the ancestor folders between the root and this folder.
    public var pathTokens: [String]
    /// True for code repositories. They are destinations but are never descended into.
    public var isRepo: Bool
    public var folderModified: Date
    public var members: [MemberFile]
    /// Tokens of files the user filed here through Swoop (kept even if those files move on).
    public var learnedTokens: [String]

    public init(
        path: String, displayName: String, nameTokens: [String], pathTokens: [String],
        isRepo: Bool, folderModified: Date, members: [MemberFile], learnedTokens: [String] = []
    ) {
        self.path = path
        self.displayName = displayName
        self.nameTokens = nameTokens
        self.pathTokens = pathTokens
        self.isRepo = isRepo
        self.folderModified = folderModified
        self.members = members
        self.learnedTokens = learnedTokens
    }

    public var url: URL { URL(fileURLWithPath: path, isDirectory: true) }

    /// Most recent sign of the user working here.
    public var lastActivity: Date {
        members.reduce(folderModified) { max($0, $1.modified) }
    }

    public func withoutMembers(where shouldDrop: (MemberFile) -> Bool) -> FolderProfile {
        var copy = self
        copy.members.removeAll(where: shouldDrop)
        return copy
    }
}

/// A ranked destination for one file.
public struct Candidate: Sendable, Hashable, Codable {
    public var folderPath: String
    public var displayName: String
    /// Combined score in roughly 0...1 (not a probability).
    public var score: Double
    /// Estimated probability that this is the right folder.
    public var confidence: Double
    /// Short human-readable evidence, strongest first.
    public var reasons: [String]

    public init(folderPath: String, displayName: String, score: Double, confidence: Double, reasons: [String]) {
        self.folderPath = folderPath
        self.displayName = displayName
        self.score = score
        self.confidence = confidence
        self.reasons = reasons
    }

    public var folderURL: URL { URL(fileURLWithPath: folderPath, isDirectory: true) }
}

/// The top destinations for one file.
public struct Suggestion: Sendable, Hashable {
    public var file: URL
    public var candidates: [Candidate]

    public init(file: URL, candidates: [Candidate]) {
        self.file = file
        self.candidates = candidates
    }

    public var top: Candidate? { candidates.first }
}
