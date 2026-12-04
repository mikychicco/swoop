import Foundation

public enum EvalSplit: String, Sendable, CaseIterable {
    /// 5 folds: every filed file is hidden once and predicted from the rest.
    case kfold
    /// Train on the older 80 % (by modification date), predict the newest 20 %. Closest to real use.
    case chrono
}

public struct CalibrationPoint: Sendable, Hashable {
    public var threshold: Double
    /// Share of files whose top suggestion reached the threshold.
    public var coverage: Double
    /// Of those, the share where the top suggestion was right.
    public var precision: Double
}

public struct EvalResult: Sendable {
    public var mode: ScoringMode
    public var split: EvalSplit
    public var count: Int
    public var top1: Double
    public var top3: Double
    public var mrr: Double
    /// Top suggestion is inside the right project (same top-level folder), even if not the exact subfolder.
    public var projectTop1: Double
    public var calibration: [CalibrationPoint]
    public var millisecondsPerFile: Double
    /// File-type group → (files, top-1 accuracy).
    public var byType: [String: (count: Int, top1: Double)]
}

/// Replays files the user already filed: hide each one, ask where it belongs, compare with where it is.
/// Ground truth comes for free from the user's own folders, so accuracy is measured on real data.
public enum Evaluator {
    public static let thresholds = [0.5, 0.7, 0.9, 0.95]

    struct Sample {
        var folderPath: String
        var member: MemberFile
        var key: String { folderPath + "/" + member.relativePath }
    }

    /// File families that typically land on a Desktop or in Downloads.
    public static let arrivalTypes: Set<String> = [
        "PDF", "Word/Pages", "Spreadsheets", "Slides", "Images", "Archives", "Audio/Video",
    ]

    /// - Parameter onlyArrivals: test only on documents, images, archives and media (not notes or code),
    ///   because that is what people drop on the Desktop. All folders stay as destinations either way.
    public static func run(
        folders: [FolderProfile], modes: [ScoringMode] = ScoringMode.allCases, split: EvalSplit = .kfold,
        folds: Int = 5, limit: Int? = nil, readContent: Bool = true, onlyArrivals: Bool = true,
        weights: ScoringWeights = ScoringWeights(), progress: ((Int, Int) -> Void)? = nil
    ) -> [EvalResult] {
        // Test files: direct members of normal folders (code repos are destinations, not test data).
        var samples = folders.filter { !$0.isRepo }.flatMap { folder in
            folder.members.filter { !$0.relativePath.contains("/") }.map { Sample(folderPath: folder.path, member: $0) }
        }
        if onlyArrivals { samples.removeAll { !arrivalTypes.contains(typeGroup($0.member.ext)) } }
        samples.sort { stableHash($0.key) < stableHash($1.key) }
        if let limit, samples.count > limit { samples = Array(samples.prefix(limit)) }
        guard !samples.isEmpty else { return [] }

        // Features are read once. The URL is moved to a neutral place so the true folder is not excluded.
        var features: [String: FileFeatures] = [:]
        for (offset, sample) in samples.enumerated() {
            let url = URL(fileURLWithPath: sample.folderPath).appendingPathComponent(sample.member.relativePath)
            var feature = FileInspector.features(of: url, readContent: readContent)
            feature.url = URL(fileURLWithPath: "/swoop-eval/incoming").appendingPathComponent(url.lastPathComponent)
            features[sample.key] = feature
            progress?(offset + 1, samples.count)
        }

        // Rounds of (hidden files, scoring date).
        var rounds: [(held: [Sample], now: Date)] = []
        switch split {
        case .kfold:
            for fold in 0..<folds {
                let held = samples.filter { Int(stableHash($0.key) % UInt64(folds)) == fold }
                if !held.isEmpty { rounds.append((held, Date())) }
            }
        case .chrono:
            let ordered = samples.sorted { $0.member.modified < $1.member.modified }
            let cut = max(1, Int(Double(ordered.count) * 0.8))
            let held = Array(ordered[min(cut, ordered.count - 1)...])
            rounds.append((held, held.first?.member.modified ?? Date()))
        }

        let embedder = Embedder()
        let projectOf = Dictionary(uniqueKeysWithValues: folders.map { ($0.path, project(of: $0.displayName)) })
        return modes.map { mode in
            var ranks: [Int] = []
            var confidences: [(Double, Bool)] = []
            var sameProject = 0
            var typeStats: [String: (count: Int, right: Int)] = [:]
            var elapsed = 0.0
            for round in rounds {
                let hidden = Set(round.held.map(\.key))
                let visible = folders.map { folder in
                    folder.withoutMembers { hidden.contains(folder.path + "/" + $0.relativePath) }
                }
                let scorer = Scorer(folders: visible, mode: mode, weights: weights, now: round.now, embedder: embedder)
                for sample in round.held {
                    guard let feature = features[sample.key] else { continue }
                    let start = Date()
                    let ranking = scorer.rank(feature, limit: visible.count, explain: false)
                    elapsed += Date().timeIntervalSince(start)
                    let position = (ranking.firstIndex { $0.folderPath == sample.folderPath } ?? visible.count) + 1
                    ranks.append(position)
                    confidences.append((ranking.first?.confidence ?? 0, position == 1))
                    if let top = ranking.first, projectOf[top.folderPath] == projectOf[sample.folderPath] { sameProject += 1 }
                    let group = typeGroup(sample.member.ext)
                    typeStats[group, default: (0, 0)].count += 1
                    if position == 1 { typeStats[group, default: (0, 0)].right += 1 }
                }
            }
            let n = Double(max(1, ranks.count))
            return EvalResult(
                mode: mode, split: split, count: ranks.count,
                top1: Double(ranks.filter { $0 == 1 }.count) / n,
                top3: Double(ranks.filter { $0 <= 3 }.count) / n,
                mrr: ranks.map { 1 / Double($0) }.reduce(0, +) / n,
                projectTop1: Double(sameProject) / n,
                calibration: thresholds.map { threshold in
                    let covered = confidences.filter { $0.0 >= threshold }
                    return CalibrationPoint(
                        threshold: threshold,
                        coverage: Double(covered.count) / n,
                        precision: covered.isEmpty ? 0 : Double(covered.filter(\.1).count) / Double(covered.count)
                    )
                },
                millisecondsPerFile: elapsed * 1000 / n,
                byType: typeStats.mapValues { ($0.count, Double($0.right) / Double(max(1, $0.count))) }
            )
        }
    }

    /// "Projects/Acme Robotics/Invoices" → "Projects/Acme Robotics"
    static func project(of displayName: String) -> String {
        displayName.split(separator: "/").prefix(2).joined(separator: "/")
    }

    /// Coarse file families, for the per-type breakdown.
    public static func typeGroup(_ ext: String) -> String {
        switch ext {
        case "pdf": "PDF"
        case "doc", "docx", "pages", "odt", "rtf": "Word/Pages"
        case "xls", "xlsx", "numbers", "csv", "ods": "Spreadsheets"
        case "ppt", "pptx", "key", "odp": "Slides"
        case "png", "jpg", "jpeg", "heic", "gif", "webp", "tiff", "svg": "Images"
        case "md", "txt", "markdown": "Notes (md/txt)"
        case "mp4", "mov", "m4a", "mp3", "wav": "Audio/Video"
        case "zip", "rar", "7z", "dmg": "Archives"
        case "json", "yml", "yaml", "html", "css", "js", "ts", "py", "sh", "xml", "toml", "log": "Code/config"
        default: "Other"
        }
    }

    /// Plain-text table for the terminal and the README.
    public static func table(_ results: [EvalResult], folders: Int) -> String {
        guard let first = results.first else { return "No files to evaluate." }
        var lines = [
            "Split: \(first.split.rawValue) · \(first.count) files · \(folders) destination folders",
            "",
            "| Mode | Top-1 | Top-3 | Right project | MRR | ms/file |",
            "|---|---|---|---|---|---|",
        ]
        for result in results {
            lines.append("| \(label(result.mode)) | \(pct(result.top1)) | \(pct(result.top3)) | \(pct(result.projectTop1)) | \(String(format: "%.3f", result.mrr)) | \(String(format: "%.1f", result.millisecondsPerFile)) |")
        }
        if let last = results.last, last.byType.count > 1 {
            lines += ["", "Top-1 by file type (" + label(last.mode) + "):", "", "| Type | Files | Top-1 |", "|---|---|---|"]
            for (group, stats) in last.byType.sorted(by: { $0.value.count > $1.value.count }) {
                lines.append("| \(group) | \(stats.count) | \(pct(stats.top1)) |")
            }
        }
        if let last = results.last {
            lines += ["", "Confidence check (" + label(last.mode) + "): when Swoop is at least X sure, how often is it right?", "",
                      "| Confidence ≥ | Files covered | Top-1 right |", "|---|---|---|"]
            for point in last.calibration {
                lines.append("| \(pct(point.threshold)) | \(pct(point.coverage)) | \(point.coverage > 0 ? pct(point.precision) : "–") |")
            }
        }
        return lines.joined(separator: "\n")
    }

    public static func label(_ mode: ScoringMode) -> String {
        switch mode {
        case .nameOnly: "Folder names only (baseline)"
        case .contents: "+ files inside folders"
        case .hybrid: "+ embeddings & habits (Swoop)"
        }
    }

    static func pct(_ value: Double) -> String { String(format: "%.0f%%", value * 100) }

    /// FNV-1a: stable across runs and machines (Swift's Hasher is randomly seeded).
    static func stableHash(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return hash
    }
}
