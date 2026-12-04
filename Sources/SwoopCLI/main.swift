import Foundation
import SwoopCore

let usage = """
    swoop — files find their way home.

    Usage:
      swoop demo <dir>                       Create a fictional Projects/Desktop/Downloads set in <dir>
      swoop scan   [--roots a,b] [--folders a,b] [--all]
                                              Dry run: where would each Desktop/Downloads file go? Moves nothing.
      swoop suggest <file>... [--roots a,b]  Rank destination folders for specific files
      swoop eval   [--roots a,b] [--split kfold|chrono] [--limit N] [--no-content] [--types all]
                                              Measure accuracy on files you already filed
                                              (default: documents, images, archives, media; --types all adds notes and code)
      swoop index  [--roots a,b]             List destination folders Swoop sees
      swoop watch  [--roots a,b] [--folders a,b]
                                              Dry run, live: print a suggestion for each new file
      swoop history                          Recent moves made by the Swoop app
      swoop undo                             Undo the app's last move
      swoop mcp    [--roots a,b] [--folders a,b] [--journal path]
                                              MCP server on stdin/stdout for AI agents (Claude Code…):
                                              tools suggest, move, undo, history. Moves only files in the
                                              watched folders into indexed destinations; uses the app's journal.
                                              Register: claude mcp add swoop -- /path/to/swoop mcp

    Roots and folders default to the Swoop app's settings (or ~/Desktop and ~/Downloads).
    """

var arguments = Array(CommandLine.arguments.dropFirst())
guard let command = arguments.first else {
    print(usage)
    exit(0)
}
arguments.removeFirst()

func option(_ name: String) -> String? {
    guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
    return arguments[index + 1]
}

func flag(_ name: String) -> Bool { arguments.contains(name) }

func expand(_ path: String) -> URL {
    URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL
}

func list(_ value: String?) -> [URL]? {
    value.map { $0.split(separator: ",").map { expand(String($0).trimmingCharacters(in: .whitespaces)) } }
}

/// Positional arguments: everything that is not an option or an option's value.
func positionals() -> [String] {
    var result: [String] = []
    var skipNext = false
    for argument in arguments {
        if skipNext { skipNext = false; continue }
        if ["--roots", "--folders", "--split", "--limit", "--modes", "--types", "--journal"].contains(argument) { skipNext = true; continue }
        if argument.hasPrefix("--") { continue }
        result.append(argument)
    }
    return result
}

let settings = SwoopSettings.load()

func roots() -> [URL] {
    if let roots = list(option("--roots")) { return roots }
    if !settings.projectRoots.isEmpty { return settings.projectRoots.map(expand) }
    FileHandle.standardError.write(Data("No project folders. Pass --roots ~/Projects (comma-separated) or set them in the app.\n".utf8))
    exit(2)
}

func watchedFolders() -> [URL] {
    list(option("--folders")) ?? settings.watchedFolders.map(expand)
}

func indexOptions() -> IndexOptions {
    var options = IndexOptions()
    options.readContent = !flag("--no-content")
    options.maxDepth = settings.maxDepth
    return options
}

func buildScorer(_ folders: [FolderProfile]) -> Scorer {
    let priors = (try? Journal(path: SwoopSettings.journalURL.path).priors()) ?? Priors()
    return Scorer(folders: folders, mode: .hybrid, priors: priors)
}

func percent(_ value: Double) -> String { SuggestionPrinter.percent(value) }

/// Prints rankings. A Sendable value so the live watcher can use it from its own queue.
struct SuggestionPrinter: Sendable {
    let scorer: Scorer
    let readContent: Bool

    static func percent(_ value: Double) -> String { String(format: "%3.0f%%", value * 100) }

    func print(_ url: URL) {
        let features = FileInspector.features(of: url, readContent: readContent)
        let candidates = scorer.rank(features, limit: 3)
        Swift.print(url.lastPathComponent)
        if candidates.isEmpty { Swift.print("   no destination folders"); return }
        for (index, candidate) in candidates.enumerated() {
            let reasons = candidate.reasons.isEmpty ? "" : "  · " + candidate.reasons.joined(separator: " · ")
            Swift.print("   \(index + 1). \(Self.percent(candidate.confidence))  \(candidate.displayName)\(reasons)")
        }
    }
}

func printSuggestion(for url: URL, scorer: Scorer) {
    SuggestionPrinter(scorer: scorer, readContent: !flag("--no-content")).print(url)
}

func indexFolders() -> [FolderProfile] {
    let watched = watchedFolders().map(\.path)
    return FolderIndexer.build(roots: roots(), options: indexOptions())
        .filter { folder in !watched.contains { folder.path == $0 || folder.path.hasPrefix($0 + "/") } }
}

switch command {
case "demo":
    guard let target = positionals().first else { print("Usage: swoop demo <dir>"); exit(2) }
    let made = try DemoCorpus.create(at: expand(target))
    print("""
        Created a demo set in \(expand(target).path)
          Projects:  \(made.projects.path)
          Desktop:   \(made.desktop.path)
          Downloads: \(made.downloads.path)

        Try:
          swoop scan --roots "\(made.projects.path)" --folders "\(made.desktop.path),\(made.downloads.path)"
          swoop eval --roots "\(made.projects.path)"
        """)

case "index":
    let folders = indexFolders()
    for folder in folders {
        print("\(folder.isRepo ? "repo " : "     ") \(String(format: "%4d", folder.members.count)) files  \(folder.displayName)")
    }
    print("\n\(folders.count) destination folders.")

case "suggest":
    let files = positionals().map(expand)
    guard !files.isEmpty else { print("Usage: swoop suggest <file>... [--roots a,b]"); exit(2) }
    let scorer = buildScorer(indexFolders())
    for file in files { printSuggestion(for: file, scorer: scorer); print("") }

case "scan":
    let folders = indexFolders()
    let scorer = buildScorer(folders)
    let now = Date()
    print("Dry run. Nothing is moved. \(folders.count) destination folders.\n")
    var shown = 0, waiting = 0, skipped = 0
    for watched in watchedFolders() {
        let items: [URL]
        do {
            items = try FileManager.default.contentsOfDirectory(at: watched, includingPropertiesForKeys: nil).sorted { $0.lastPathComponent < $1.lastPathComponent }
        } catch {
            print("Cannot read \(watched.path): \(error.localizedDescription)\n")
            continue
        }
        print("── \(watched.path)")
        for url in items {
            if Policy.skipReason(url) != nil { skipped += 1; continue }
            let features = FileInspector.features(of: url, readContent: false)
            if case .wait(let until) = Policy.readiness(lastTouched: features.lastTouched, in: watched, settings: settings, now: now), !flag("--all") {
                waiting += 1
                _ = until
                continue
            }
            printSuggestion(for: url, scorer: scorer)
            shown += 1
        }
        print("")
    }
    print("\(shown) suggested · \(waiting) Desktop files still in use (shown after \(Int(settings.desktopColdHours)) h untouched; --all to include) · \(skipped) skipped (folders, hidden, partial downloads, installers)")

case "eval":
    let split = EvalSplit(rawValue: option("--split") ?? "kfold") ?? .kfold
    let limit = option("--limit").flatMap(Int.init)
    let modes = option("--modes").map { $0.split(separator: ",").compactMap { ScoringMode(rawValue: String($0)) } } ?? ScoringMode.allCases
    let folders = indexFolders()
    FileHandle.standardError.write(Data("Indexed \(folders.count) folders. Reading files…\n".utf8))
    let results = Evaluator.run(
        folders: folders, modes: modes, split: split, limit: limit, readContent: !flag("--no-content"),
        onlyArrivals: option("--types") != "all",
        progress: { done, total in
            if done % 50 == 0 || done == total {
                FileHandle.standardError.write(Data("\r  \(done)/\(total)".utf8))
            }
        })
    FileHandle.standardError.write(Data("\n\n".utf8))
    print(Evaluator.table(results, folders: folders.count))

case "watch":
    let folders = indexFolders()
    let printer = SuggestionPrinter(scorer: buildScorer(folders), readContent: !flag("--no-content"))
    let watched = watchedFolders()
    print("Watching \(watched.map(\.path).joined(separator: ", ")) · \(folders.count) destinations · dry run, Ctrl-C to stop")
    let watcher = FolderWatcher(folders: watched) { urls in
        for url in urls where FileManager.default.fileExists(atPath: url.path) && Policy.skipReason(url) == nil {
            printer.print(url)
        }
    }
    watcher.start()
    while true { try await Task.sleep(for: .seconds(3600)) }

case "history":
    let journal = try Journal(path: SwoopSettings.journalURL.path)
    let formatter = DateFormatter()
    formatter.dateStyle = .short
    formatter.timeStyle = .short
    let moves = try journal.recentMoves(limit: 30)
    if moves.isEmpty { print("No moves yet.") }
    let byAgent = (try? journal.batches(withAction: .agent)) ?? []
    for move in moves {
        print("\(formatter.string(from: move.date))  \(move.state.rawValue.padding(toLength: 7, withPad: " ", startingAt: 0))  \(URL(fileURLWithPath: move.source).lastPathComponent) → \(URL(fileURLWithPath: move.destination).deletingLastPathComponent().path)\(byAgent.contains(move.batch) ? "  (by an agent)" : "")\(move.note.map { "  (\($0))" } ?? "")")
    }
    let accuracy = try journal.liveAccuracy()
    if accuracy.count > 0 {
        print("\nYour decisions: \(accuracy.count) · top suggestion chosen \(percent(accuracy.top1)) · in top 3 \(percent(accuracy.top3))")
    }

case "undo":
    let journal = try Journal(path: SwoopSettings.journalURL.path)
    do {
        let restored = try Mover(journal: journal).undoLastBatch()
        for url in restored { print("Restored \(url.path)") }
        print("If the Swoop app is running, it will list the file again.")
    } catch {
        print(error.localizedDescription)
        exit(1)
    }

case "mcp":
    // stdout carries only protocol messages; anything for humans goes to stderr.
    // Reads file contents only if the app's setting allows it, like the app itself.
    var mcpIndexOptions = indexOptions()
    mcpIndexOptions.readContent = mcpIndexOptions.readContent && settings.readContent
    let configuration = MCPConfiguration(
        projectRoots: list(option("--roots")) ?? settings.projectRoots.map(expand),
        watchedFolders: watchedFolders(),
        journalPath: option("--journal").map { expand($0).path } ?? SwoopSettings.journalURL.path,
        indexOptions: mcpIndexOptions,
        readContent: mcpIndexOptions.readContent
    )
    if configuration.projectRoots.isEmpty {
        FileHandle.standardError.write(Data("swoop mcp: no project folders yet; tools will say so. Pass --roots or set them in the app.\n".utf8))
    }
    MCPServer(configuration: configuration).serve(
        readLine: { Swift.readLine(strippingNewline: true) },
        write: { FileHandle.standardOutput.write(Data(($0 + "\n").utf8)) }
    )

default:
    print(usage)
    exit(2)
}
