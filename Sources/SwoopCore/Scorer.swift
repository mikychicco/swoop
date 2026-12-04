import Foundation
import NaturalLanguage

/// How folders are represented when ranking. The eval compares all three.
public enum ScoringMode: String, Sendable, CaseIterable, Codable {
    /// Folder names and paths only. This is what most organizers match on today. Baseline.
    case nameOnly
    /// Names plus the files already inside each folder (word matching only).
    case contents
    /// Contents plus on-device embeddings and learned habits (download source, file type, recency).
    case hybrid
}

public struct ScoringWeights: Sendable, Codable {
    // How the evidence is mixed (hybrid mode). Sums to 1.
    public var lexical = 0.50
    public var neighbor = 0.20
    public var embedding = 0.15
    public var domain = 0.10
    public var fileType = 0.03
    public var recency = 0.02
    /// Contents mode: share of the nearest-file signal (the rest is BM25F).
    public var contentsNeighbor = 0.25
    // BM25F field weights: how much a word counts depending on where the folder has it.
    public var fieldName = 3.0
    public var fieldPath = 1.5
    public var fieldFiles = 1.0
    public var fieldText = 0.5
    public var fieldLearned = 2.0
    /// Weight of words from the file's text relative to words in its name.
    public var queryText = 0.35
    /// Lexical score at which word evidence counts as about 63 % "strong".
    public var lexicalScale = 6.0
    /// Score of the implicit "none of these folders" option in the confidence softmax.
    public var noneScore = 0.30
    public var temperature = 0.08
    public var recencyHalfLifeDays = 14.0
    // Cold start: new folders that hold only a few files.
    /// Below this many files a folder with no subfolders counts as sparse.
    public var sparseFolderSize = 3.0
    /// A sparse folder has no lookalike file to point to yet, so its word evidence stands in for
    /// the nearest-file signal, fully in an empty folder and fading out as it fills (0 turns it off).
    public var sparseNeighbor = 1.0
    /// Calibration: when no single file in the winning folder resembles the new one (by name or by
    /// text), the "none of these" option rises to this far below the winner (scaled by the best lookalike).
    /// 0 turns it off.
    public var thinEvidenceMargin = 0.4
    /// How much a lookalike by text counts against one by name (text samples are noisier).
    public var textLookalikeWeight = 0.75

    public init() {}
}

/// What Swoop has learned from the user's past decisions.
public struct Priors: Sendable, Codable, Equatable {
    /// download domain → folder path → files from that domain the user filed there
    public var domainCounts: [String: [String: Int]]
    /// folder path → tokens of files the user filed there
    public var learnedTokens: [String: [String]]

    public init(domainCounts: [String: [String: Int]] = [:], learnedTokens: [String: [String]] = [:]) {
        self.domainCounts = domainCounts
        self.learnedTokens = learnedTokens
    }
}

/// Ranks destination folders for a file and explains why.
///
/// Score = mix of (1) BM25F word overlap between the file and each folder's name, path,
/// member file names, member text and learned words, (2) embedding similarity,
/// (3) download-domain history, (4) file-type share, (5) recent activity. In a folder with few
/// files, word overlap also stands in for the missing nearest-file evidence (cold start).
/// Confidence = softmax over all folders plus a "none of these" option, which rises when no file
/// in the winning folder resembles the new one.
public final class Scorer: @unchecked Sendable {
    public let folders: [FolderProfile]
    public let mode: ScoringMode
    public let weights: ScoringWeights
    public let priors: Priors
    private let now: Date
    private let embedder: Embedder?

    private let k1 = 1.2
    private let b = 0.75
    private var termFrequency: [[String: Double]] = []
    private var documentLength: [Double] = []
    private var documentFrequency: [String: Int] = [:]
    private var averageLength = 1.0

    public init(
        folders: [FolderProfile], mode: ScoringMode = .hybrid, weights: ScoringWeights = ScoringWeights(),
        priors: Priors = Priors(), now: Date = Date(), embedder: Embedder? = nil
    ) {
        self.folders = folders
        self.mode = mode
        self.weights = weights
        self.priors = priors
        self.now = now
        self.embedder = mode == .hybrid ? (embedder ?? Embedder.shared) : nil
        buildIndex()
    }

    // MARK: Ranking

    /// Top `limit` folders for `file`, best first. The file's own folder is never suggested.
    /// `explain: false` skips building reasons (used by the evaluator for speed).
    public func rank(_ file: FileFeatures, limit: Int = 3, explain: Bool = true) -> [Candidate] {
        let sourceFolder = Paths.canonical(file.url.deletingLastPathComponent())
        let indices = folders.indices.filter { folders[$0].path != sourceFolder }
        guard !indices.isEmpty else { return [] }

        let query = queryTerms(for: file)
        var lexical: [Int: (score: Double, words: [String])] = [:]
        for index in indices { lexical[index] = bm25(index, query) }

        // Embeddings count only for folders that stand out from the crowd (z-score above 1).
        var embedding: [Int: Double] = [:]
        if mode == .hybrid, let embedder, let raw = embedder.similarities(file: file, folders: indices.map { folders[$0] }) {
            let mean = raw.reduce(0, +) / Double(raw.count)
            let spread = (raw.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(raw.count)).squareRoot()
            for (offset, index) in indices.enumerated() where spread > 1e-9 {
                embedding[index] = min(1, max(0, ((raw[offset] - mean) / spread - 1) / 3))
            }
        }

        // Nearest file: how much of the new file's name one single member file already carries.
        var nearest: [Int: (score: Double, name: String?)] = [:]
        if mode != .nameOnly {
            let mine = Set(file.nameTokens + file.domainTokens).subtracting(Tokenizer.defaultNameWords)
            let information = mine.reduce(0) { $0 + idf($1) }
            for index in indices { nearest[index] = nearestMember(index, mine, information) }
        }

        // Word evidence: relative to the best folder, scaled by how strong the best match is,
        // so close word matches keep their order and weak matches stay low.
        let lexMax = indices.map { lexical[$0]?.score ?? 0 }.max() ?? 0
        let lexStrength = 1 - exp(-lexMax / weights.lexicalScale)

        var combined: [Int: Double] = [:]
        for index in indices {
            let lexTerm = lexMax > 0 ? (lexical[index]?.score ?? 0) / lexMax * lexStrength : 0
            var near = nearest[index]?.score ?? 0
            if mode == .hybrid {
                // A folder with few files cannot hold a lookalike yet: let its words stand in.
                near = max(near, weights.sparseNeighbor * sparsity(index) * lexTerm)
            }
            switch mode {
            case .nameOnly:
                combined[index] = lexTerm
            case .contents:
                combined[index] = (1 - weights.contentsNeighbor) * lexTerm + weights.contentsNeighbor * near
            case .hybrid:
                combined[index] =
                    weights.lexical * lexTerm
                    + weights.neighbor * near
                    + weights.embedding * (embedding[index] ?? 0)
                    + weights.domain * domainPrior(index, file)
                    + weights.fileType * typeShare(index, file)
                    + weights.recency * recency(index)
            }
        }

        let ranked = indices.sorted {
            (combined[$0]!, folders[$1].path.count) > (combined[$1]!, folders[$0].path.count)
        }

        // Softmax over folders plus an implicit "none of these" option. When no file in the winning
        // folder looks like this one (a new or barely used folder, a match on words alone), "none"
        // moves up close to the winner, so the confidence says how thin the evidence is.
        var noneScore = weights.noneScore
        if mode == .hybrid, weights.thinEvidenceMargin > 0, let top = ranked.first {
            let lookalike = max(nearest[top]?.score ?? 0, weights.textLookalikeWeight * textLookalike(top, file))
            noneScore = max(noneScore, combined[top]! - weights.thinEvidenceMargin * lookalike)
        }
        let maxScore = max(combined.values.max() ?? 0, noneScore)
        let exps = combined.mapValues { exp(($0 - maxScore) / weights.temperature) }
        let total = exps.values.reduce(0, +) + exp((noneScore - maxScore) / weights.temperature)
        return ranked.prefix(limit).map { index in
            Candidate(
                folderPath: folders[index].path,
                displayName: folders[index].displayName,
                score: combined[index]!,
                confidence: exps[index]! / total,
                reasons: explain
                    ? reasons(index, file, words: lexical[index]?.words ?? [], embedding: embedding[index] ?? 0, nearest: nearest[index])
                    : []
            )
        }
    }

    // MARK: BM25F

    private func fields(of folder: FolderProfile) -> [(tokens: [String], weight: Double)] {
        var result: [(tokens: [String], weight: Double)] = [
            (folder.nameTokens, weights.fieldName),
            (folder.pathTokens, weights.fieldPath),
        ]
        guard mode != .nameOnly else { return result }
        result.append((folder.members.flatMap(\.nameTokens), weights.fieldFiles))
        result.append((folder.members.flatMap(\.textTokens), weights.fieldText))
        result.append((folder.learnedTokens + (priors.learnedTokens[folder.path] ?? []), weights.fieldLearned))
        return result
    }

    private var memberTokens: [[(name: String, tokens: Set<String>)]] = []
    /// True for folders with no other destination folder inside them.
    private var isLeaf: [Bool] = []

    /// Best single member: share of the file's name information (idf-weighted) it shares,
    /// discounted when the name carries little information (a one-word name matches too easily).
    private func nearestMember(_ index: Int, _ mine: Set<String>, _ information: Double) -> (score: Double, name: String?) {
        guard information > 0 else { return (0, nil) }
        let trust = min(1, information / (2 * weights.lexicalScale))
        var best: (score: Double, name: String?) = (0, nil)
        for member in memberTokens[index] {
            var shared = 0.0
            for token in member.tokens where mine.contains(token) { shared += idf(token) }
            let score = shared / information * trust
            if score > best.score { best = (score, member.name) }
        }
        return best
    }

    /// Best single member by text: share of the file's text information (idf-weighted) that one
    /// member's sampled text also has. Catches files whose name says nothing but whose contents match.
    private func textLookalike(_ index: Int, _ file: FileFeatures) -> Double {
        let mine = Set(file.textTokens.prefix(40))
        let information = mine.reduce(0) { $0 + idf($1) }
        guard information > 0 else { return 0 }
        var best = 0.0
        for member in folders[index].members where !member.textTokens.isEmpty {
            let shared = Set(member.textTokens).intersection(mine).reduce(0) { $0 + idf($1) }
            best = max(best, shared / information)
        }
        return best
    }

    private func buildIndex() {
        let parents = Set(folders.map { ($0.path as NSString).deletingLastPathComponent })
        isLeaf = folders.map { !parents.contains($0.path) }
        memberTokens = folders.map { folder in
            folder.members.map { ($0.fileName, Set($0.nameTokens)) }
        }
        termFrequency = folders.map { folder in
            var frequency: [String: Double] = [:]
            for field in fields(of: folder) {
                for token in field.tokens { frequency[token, default: 0] += field.weight }
            }
            return frequency
        }
        documentLength = termFrequency.map { $0.values.reduce(0, +) }
        averageLength = max(1, documentLength.reduce(0, +) / Double(max(1, documentLength.count)))
        for frequency in termFrequency {
            for token in frequency.keys { documentFrequency[token, default: 0] += 1 }
        }
    }

    private func idf(_ token: String) -> Double {
        let n = Double(folders.count)
        let df = Double(documentFrequency[token] ?? 0)
        return log(1 + (n - df + 0.5) / (df + 0.5))
    }

    func queryTerms(for file: FileFeatures) -> [String: Double] {
        var query: [String: Double] = [:]
        for token in file.textTokens.prefix(40) { query[token] = weights.queryText }
        for token in file.nameTokens + file.domainTokens {
            // "scan", "screenshot"…: how the file was made, not what it is about.
            let weight = Tokenizer.defaultNameWords.contains(token) ? weights.queryText : 1.0
            query[token] = max(query[token] ?? 0, weight)
        }
        return query
    }

    /// BM25 score of folder `index`, plus the matching words, strongest first.
    private func bm25(_ index: Int, _ query: [String: Double]) -> (score: Double, words: [String]) {
        let frequency = termFrequency[index]
        let lengthNorm = k1 * (1 - b + b * documentLength[index] / averageLength)
        var total = 0.0
        var contributions: [(String, Double)] = []
        for (token, queryWeight) in query {
            guard let tf = frequency[token], tf > 0 else { continue }
            let contribution = queryWeight * idf(token) * tf * (k1 + 1) / (tf + lengthNorm)
            total += contribution
            contributions.append((token, contribution))
        }
        return (total, contributions.sorted { $0.1 > $1.1 }.map(\.0))
    }

    // MARK: Priors

    private func domainPrior(_ index: Int, _ file: FileFeatures) -> Double {
        guard let domain = file.sourceDomain, let counts = priors.domainCounts[domain] else { return 0 }
        let total = counts.values.reduce(0, +)
        return Double(counts[folders[index].path] ?? 0) / Double(total + 1)
    }

    private func typeShare(_ index: Int, _ file: FileFeatures) -> Double {
        let members = folders[index].members
        guard members.count >= 3, !file.ext.isEmpty else { return 0 }
        return Double(members.filter { $0.ext == file.ext }.count) / Double(members.count + 2)
    }

    /// 1 for an empty folder, 0 from `sparseFolderSize` files up. A parent folder ("Acme Robotics")
    /// often holds no files of its own because they sit in its subfolders: it is not new, so 0.
    private func sparsity(_ index: Int) -> Double {
        guard isLeaf[index] else { return 0 }
        return max(0, 1 - Double(folders[index].members.count) / weights.sparseFolderSize)
    }

    private func recency(_ index: Int) -> Double {
        let days = max(0, now.timeIntervalSince(folders[index].lastActivity) / 86_400)
        return pow(0.5, days / weights.recencyHalfLifeDays)
    }

    // MARK: Explanations

    private func reasons(
        _ index: Int, _ file: FileFeatures, words: [String], embedding: Double, nearest: (score: Double, name: String?)?
    ) -> [String] {
        let folder = folders[index]
        var reasons: [String] = []
        // Words most folders have ("please", "week") explain nothing.
        let telling = words.filter { Double(documentFrequency[$0] ?? 0) <= Double(folders.count) * 0.4 }
        if !telling.isEmpty {
            reasons.append("Shares words: " + telling.prefix(3).joined(separator: ", "))
        }
        if mode != .nameOnly, let nearest, nearest.score >= 0.4, let name = nearest.name {
            reasons.append("Like “\(name)”")
        }
        if mode == .hybrid {
            if let domain = file.sourceDomain, let count = priors.domainCounts[domain]?[folder.path], count > 0 {
                reasons.append("\(count) earlier download\(count == 1 ? "" : "s") from \(domain) filed here")
            }
            if telling.isEmpty, embedding > 0.8 { reasons.append("Similar topic") }
            // Recency only explains something when few folders are that recent.
            let days = now.timeIntervalSince(folder.lastActivity) / 86_400
            if days < 2, recentShare < 0.3 { reasons.append(days < 1 ? "Active today" : "Active yesterday") }
        }
        return reasons
    }

    /// Share of folders with activity in the last two days.
    private lazy var recentShare: Double = {
        guard !folders.isEmpty else { return 0 }
        let recent = folders.filter { now.timeIntervalSince($0.lastActivity) < 2 * 86_400 }.count
        return Double(recent) / Double(folders.count)
    }()

}

/// On-device sentence embeddings (Apple NaturalLanguage), cached per folder.
public final class Embedder: @unchecked Sendable {
    /// One model load per process: each NLEmbedding holds memory-mapped model files.
    public static let shared = Embedder()

    private let lock = NSLock()
    private var models: [NLLanguage: NLEmbedding] = [:]
    private var unavailable: Set<NLLanguage> = []
    private var cache: [String: [Double]] = [:]

    public init() {}

    /// Cosine similarity between the file and each folder, or nil if no model is available.
    public func similarities(file: FileFeatures, folders: [FolderProfile]) -> [Double]? {
        let fileText = (file.nameTokens + file.domainTokens + Array(file.textTokens.prefix(30))).joined(separator: " ")
        guard !fileText.isEmpty else { return nil }
        lock.lock()
        defer { lock.unlock() }
        let language = Self.language(of: fileText)
        guard let (resolved, model) = modelLocked(for: language), let fileVector = model.vector(for: fileText) else {
            return nil
        }
        return folders.map { folder in
            let text = Self.folderText(folder)
            let key = resolved.rawValue + "|" + text
            let vector: [Double]
            if let cached = cache[key] {
                vector = cached
            } else {
                vector = model.vector(for: text) ?? []
                cache[key] = vector
            }
            return Self.cosine(fileVector, vector)
        }
    }

    static func folderText(_ folder: FolderProfile) -> String {
        let contents = Tokenizer.topTokens(
            folder.members.flatMap(\.nameTokens) + folder.members.flatMap(\.textTokens) + folder.learnedTokens,
            limit: 20
        )
        return (folder.pathTokens + folder.nameTokens + contents).joined(separator: " ")
    }

    static func language(of text: String) -> NLLanguage {
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = [.english, .italian, .german, .french, .spanish, .portuguese]
        recognizer.processString(text)
        return recognizer.dominantLanguage ?? .english
    }

    private func modelLocked(for language: NLLanguage) -> (NLLanguage, NLEmbedding)? {
        for candidate in [language, .english] {
            if let model = models[candidate] { return (candidate, model) }
            if unavailable.contains(candidate) { continue }
            if let model = NLEmbedding.sentenceEmbedding(for: candidate) {
                models[candidate] = model
                return (candidate, model)
            }
            unavailable.insert(candidate)
        }
        return nil
    }

    static func cosine(_ a: [Double], _ b: [Double]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        var dot = 0.0, normA = 0.0, normB = 0.0
        for i in a.indices {
            dot += a[i] * b[i]
            normA += a[i] * a[i]
            normB += b[i] * b[i]
        }
        return normA > 0 && normB > 0 ? dot / (normA.squareRoot() * normB.squareRoot()) : 0
    }
}
