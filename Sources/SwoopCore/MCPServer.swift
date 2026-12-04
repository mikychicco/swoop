import Foundation

/// What the MCP server may read and move. The CLI builds it from its flags and the app's settings.
public struct MCPConfiguration: Sendable {
    /// Folders whose subfolders are the destinations (the app's project roots).
    public var projectRoots: [URL]
    /// Folders an agent may move files out of (the app's watched folders: Desktop and Downloads).
    public var watchedFolders: [URL]
    /// The journal shared with the app, so its Undo and `swoop history` see agent moves.
    public var journalPath: String
    public var indexOptions: IndexOptions
    public var readContent: Bool
    /// The destination index is rebuilt when it is older than this many seconds.
    public var indexLifetime: TimeInterval

    public init(
        projectRoots: [URL], watchedFolders: [URL], journalPath: String = SwoopSettings.journalURL.path,
        indexOptions: IndexOptions = IndexOptions(), readContent: Bool = true, indexLifetime: TimeInterval = 300
    ) {
        self.projectRoots = projectRoots
        self.watchedFolders = watchedFolders
        self.journalPath = journalPath
        self.indexOptions = indexOptions
        self.readContent = readContent
        self.indexLifetime = indexLifetime
    }
}

/// A local Model Context Protocol server, so AI agents (Claude Code and others) can ask where a file
/// belongs and move it there.
///
/// Transport is stdio only: one JSON-RPC 2.0 message per line in, one reply per line out, logs on
/// stderr. No sockets, no network. Moves go through `Mover` and the app's journal, with the same
/// guarantees as the app: journal row first, same-disk rename, never overwrite, never delete, undoable.
/// On top of that an agent may only move files out of the watched folders into indexed destinations.
///
/// Not thread-safe: one instance serves one input stream on one thread.
public final class MCPServer {
    public static let version = "0.1.0"
    public static let latestProtocolVersion = "2025-06-18"
    public static let supportedProtocolVersions: Set<String> = ["2024-11-05", "2025-03-26", "2025-06-18"]

    public let configuration: MCPConfiguration
    private let clock: () -> Date
    private var journal: Journal?
    private var folders: [FolderProfile]?
    private var indexedAt = Date.distantPast

    public init(configuration: MCPConfiguration, clock: @escaping () -> Date = { Date() }) {
        self.configuration = configuration
        self.clock = clock
    }

    /// Reads lines until the input ends, answering each request on `write`.
    public func serve(readLine: () -> String?, write: (String) -> Void) {
        while let line = readLine() {
            if let reply = handle(line: line) { write(reply) }
        }
    }

    /// Handles one incoming line. Returns the reply (a single line of JSON), or nil when none is due:
    /// notifications, responses from the client and blank lines.
    public func handle(line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let parsed = try? JSONSerialization.jsonObject(with: Data(trimmed.utf8), options: [.fragmentsAllowed]) else {
            return encode(Self.failure(id: NSNull(), code: -32700, "Parse error: the line is not valid JSON"))
        }
        guard let message = parsed as? [String: Any] else {
            return encode(Self.failure(id: NSNull(), code: -32600, "Invalid request: expected one JSON object per line (batches are not supported)"))
        }
        let id = message["id"]
        guard let method = message["method"] as? String else {
            // A response to a request we never send, or garbage. Answer only if it asked for an answer.
            guard let id, message["result"] == nil, message["error"] == nil else { return nil }
            return encode(Self.failure(id: id, code: -32600, "Invalid request: missing \"method\""))
        }
        guard message["jsonrpc"] as? String == "2.0" else {
            return id.map { encode(Self.failure(id: $0, code: -32600, "Invalid request: \"jsonrpc\" must be \"2.0\"")) } ?? nil
        }
        guard let id else { return nil }  // Notification (notifications/initialized and the like): no reply.
        guard id is String || id is NSNumber else {
            return encode(Self.failure(id: NSNull(), code: -32600, "Invalid request: \"id\" must be a string or a number"))
        }
        let params = message["params"] as? [String: Any] ?? [:]
        switch method {
        case "initialize":
            return encode(Self.success(id: id, initialize(params)))
        case "ping":
            return encode(Self.success(id: id, [:]))
        case "tools/list":
            return encode(Self.success(id: id, ["tools": Self.tools]))
        case "tools/call":
            guard let name = params["name"] as? String else {
                return encode(Self.failure(id: id, code: -32602, "Invalid params: missing tool \"name\""))
            }
            guard Self.tools.contains(where: { $0["name"] as? String == name }) else {
                return encode(Self.failure(id: id, code: -32602, "Unknown tool: \(name). Tools: suggest, move, undo, history."))
            }
            return encode(Self.success(id: id, call(name, arguments: params["arguments"] as? [String: Any] ?? [:]).json))
        default:
            return encode(Self.failure(id: id, code: -32601, "Method not found: \(method)"))
        }
    }

    // MARK: Protocol

    private func initialize(_ params: [String: Any]) -> [String: Any] {
        let requested = params["protocolVersion"] as? String ?? ""
        return [
            "protocolVersion": Self.supportedProtocolVersions.contains(requested) ? requested : Self.latestProtocolVersion,
            "capabilities": ["tools": [String: Any]()],
            "serverInfo": ["name": "swoop", "title": "Swoop", "version": Self.version],
            "instructions": """
                Swoop files loose files from the user's Desktop and Downloads into the user's own project folders. \
                Call 'suggest' first: it ranks destination folders with a confidence and the reasons. \
                Call 'move' with one of those folders; only files in the watched folders can be moved, only into \
                Swoop's destination folders. Moves never overwrite or delete, and 'undo' puts the last move back.
                """,
        ]
    }

    /// Built on demand: a static `let` of `Any` values is not concurrency-safe.
    static var tools: [[String: Any]] {
    [
        [
            "name": "suggest",
            "title": "Where does this file go?",
            "description": """
                Ranks the user's project folders for one file, using the same engine as the Swoop app: words in the \
                name and text, similar files already in each folder, the download source and the user's past filing. \
                Returns folders with a confidence (0-1) and the reasons. Reads only; moves nothing. \
                Also says whether 'move' is allowed for this file.
                """,
            "inputSchema": [
                "type": "object",
                "properties": [
                    "path": ["type": "string", "description": "Absolute path of the file (~ allowed)."],
                    "limit": ["type": "integer", "minimum": 1, "maximum": 10, "default": 3, "description": "How many folders to return."],
                ],
                "required": ["path"],
                "additionalProperties": false,
            ],
            "annotations": ["readOnlyHint": true, "openWorldHint": false],
        ],
        [
            "name": "move",
            "title": "Move a file into a project folder",
            "description": """
                Moves one file from a folder Swoop watches (normally Desktop or Downloads) into one of Swoop's \
                destination folders (folders returned by 'suggest'). Same safe path as the app: logged in the journal \
                first, renamed on the same disk, never overwrites (a clash becomes 'name (2)'), never deletes, refuses \
                another disk. The move shows in the app's history and can be undone with 'undo' or Cmd-Z in the app. \
                Anything outside those limits is refused with an explanation.
                """,
            "inputSchema": [
                "type": "object",
                "properties": [
                    "path": ["type": "string", "description": "Absolute path of the file to move (~ allowed). Must be inside a watched folder."],
                    "folder": ["type": "string", "description": "Absolute path of the destination folder, as returned by 'suggest'."],
                ],
                "required": ["path", "folder"],
                "additionalProperties": false,
            ],
            "annotations": ["readOnlyHint": false, "destructiveHint": false, "idempotentHint": false, "openWorldHint": false],
        ],
        [
            "name": "undo",
            "title": "Undo the last move",
            "description": """
                Puts back the files of the most recent Swoop move, whoever made it (this agent, the app or the command \
                line), exactly like Cmd-Z in the app and 'swoop undo'. If the old name is taken, the file comes back as \
                'name (2)'. Check 'history' first if unsure which move is last.
                """,
            "inputSchema": ["type": "object", "properties": [String: Any](), "additionalProperties": false],
            "annotations": ["readOnlyHint": false, "destructiveHint": false, "idempotentHint": false, "openWorldHint": false],
        ],
        [
            "name": "history",
            "title": "Recent moves",
            "description": "Lists recent Swoop moves, newest first: when, state (done, undone, failed…), from where to where, and whether an agent made it. Same log as the app and 'swoop history'.",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "limit": ["type": "integer", "minimum": 1, "maximum": 100, "default": 20, "description": "How many moves to list."],
                ],
                "additionalProperties": false,
            ],
            "annotations": ["readOnlyHint": true, "openWorldHint": false],
        ],
    ]
    }

    // MARK: Tools

    struct ToolResult {
        var text: String
        var structured: [String: Any]? = nil
        var isError = false

        var json: [String: Any] {
            var result: [String: Any] = ["content": [["type": "text", "text": text]], "isError": isError]
            if let structured { result["structuredContent"] = structured }
            return result
        }
    }

    /// A refusal or failure explained to the agent in plain words.
    struct Refusal: Error {
        let message: String
        init(_ message: String) { self.message = message }
    }

    private func call(_ name: String, arguments: [String: Any]) -> ToolResult {
        do {
            switch name {
            case "suggest": return try suggest(arguments)
            case "move": return try move(arguments)
            case "undo": return try undo()
            default: return try history(arguments)
            }
        } catch let refusal as Refusal {
            return ToolResult(text: refusal.message, isError: true)
        } catch {
            return ToolResult(text: error.localizedDescription, isError: true)
        }
    }

    private func suggest(_ arguments: [String: Any]) throws -> ToolResult {
        let file = try fileArgument(arguments, "path")
        let limit = min(max(arguments["limit"] as? Int ?? 3, 1), 10)
        let scorer = Scorer(folders: try destinations(), mode: .hybrid, priors: (try? openJournal().priors()) ?? Priors())
        let candidates = scorer.rank(FileInspector.features(of: file, readContent: configuration.readContent), limit: limit)
        let movable = moveRefusal(for: file)

        var lines = [file.lastPathComponent]
        if candidates.isEmpty { lines.append("No destination folders.") }
        for (index, candidate) in candidates.enumerated() {
            lines.append("\(index + 1). \(Int((candidate.confidence * 100).rounded()))%  \(candidate.displayName)  (\(candidate.folderPath))")
            if !candidate.reasons.isEmpty { lines.append("   Why: " + candidate.reasons.joined(separator: " · ")) }
        }
        lines.append(movable.map { "Cannot be moved by an agent: \($0)" } ?? "Can be moved with 'move'.")
        return ToolResult(
            text: lines.joined(separator: "\n"),
            structured: [
                "file": file.path,
                "suggestions": candidates.map { candidate -> [String: Any] in
                    ["folder": candidate.folderPath, "name": candidate.displayName,
                     "confidence": (candidate.confidence * 1000).rounded() / 1000, "reasons": candidate.reasons]
                },
                "movable": movable == nil,
            ]
        )
    }

    private func move(_ arguments: [String: Any]) throws -> ToolResult {
        let file = try fileArgument(arguments, "path")
        guard let folderPath = arguments["folder"] as? String, !folderPath.isEmpty else {
            throw Refusal("Missing \"folder\": the absolute path of the destination folder, as returned by 'suggest'.")
        }
        if let refusal = moveRefusal(for: file) { throw Refusal("Refused: \(refusal)") }
        let requested = Self.expand(folderPath)
        let folders = try destinations()
        guard let destination = folders.first(where: { Paths.same($0.url, requested) }) else {
            throw Refusal("""
                Refused: \(requested.path) is not one of Swoop's destination folders. Agents may only move files into \
                folders Swoop indexes under the project folders (\(configuration.projectRoots.map(\.path).joined(separator: ", "))). \
                Use a folder returned by 'suggest'.
                """)
        }

        let source = URL(fileURLWithPath: Paths.canonical(file))
        let features = FileInspector.features(of: source, readContent: configuration.readContent)
        let journal = try openJournal()
        let ranked = Scorer(folders: folders, mode: .hybrid, priors: (try? journal.priors()) ?? Priors()).rank(features, limit: 3)
        let batch = UUID().uuidString
        let moved = try Mover(journal: journal).move(source, into: destination.url, batch: batch)
        try? journal.record(DecisionRecord(
            date: clock(), fileName: features.name, tokens: Array(Set(features.nameTokens + features.domainTokens)).sorted(),
            domain: features.sourceDomain, ext: features.ext, chosenFolder: destination.path,
            suggested: ranked.map(\.folderPath), confidence: ranked.first?.confidence, action: .agent, batch: batch
        ))
        learn(features, at: moved, in: destination.path)

        let renamed = moved.lastPathComponent != source.lastPathComponent
        return ToolResult(
            text: "Moved \(source.lastPathComponent) to \(destination.displayName)"
                + (renamed ? " as \"\(moved.lastPathComponent)\" (that name was taken)" : "")
                + ".\nNow at \(moved.path)\nUndo with the 'undo' tool, Cmd-Z in the Swoop app or 'swoop undo'.",
            structured: ["from": source.path, "to": moved.path, "folder": destination.path, "renamed": renamed]
        )
    }

    private func undo() throws -> ToolResult {
        let journal = try openJournal()
        guard let batch = try journal.lastUndoableBatch() else { throw Refusal(MoveError.nothingToUndo.localizedDescription) }
        let records = try journal.moves(inBatch: batch).filter { $0.state == .done }
        let restored = try Mover(journal: journal).undo(batch: batch)
        for record in records { forget(URL(fileURLWithPath: record.destination)) }
        return ToolResult(
            text: restored.map { "Put back \($0.path)" }.joined(separator: "\n")
                + "\nIf the Swoop app is running, it lists the file again.",
            structured: ["restored": restored.map(\.path)]
        )
    }

    private func history(_ arguments: [String: Any]) throws -> ToolResult {
        let limit = min(max(arguments["limit"] as? Int ?? 20, 1), 100)
        let journal = try openJournal()
        let moves = try journal.recentMoves(limit: limit)
        let byAgent = try journal.batches(withAction: .agent)
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = .current
        let lines = moves.map { move in
            "\(formatter.string(from: move.date))  \(move.state.rawValue)  \(move.source) → \(move.destination)"
                + (byAgent.contains(move.batch) ? "  (by an agent)" : "")
                + (move.note.map { "  (\($0))" } ?? "")
        }
        return ToolResult(
            text: moves.isEmpty ? "No moves yet." : lines.joined(separator: "\n"),
            structured: ["moves": moves.map { move -> [String: Any] in
                var entry: [String: Any] = [
                    "date": formatter.string(from: move.date), "state": move.state.rawValue,
                    "from": move.source, "to": move.destination, "byAgent": byAgent.contains(move.batch),
                ]
                if let note = move.note { entry["note"] = note }
                return entry
            }]
        )
    }

    // MARK: Helpers

    /// Why an agent may not move this file, or nil if it may.
    func moveRefusal(for file: URL) -> String? {
        let watched = configuration.watchedFolders
        guard watched.contains(where: { Paths.isInside(file, $0) && !Paths.same(file, $0) }) else {
            let list = watched.map(\.path).joined(separator: ", ")
            return "\(file.path) is not in a folder Swoop watches (\(list.isEmpty ? "none" : list)). Agents may only move files out of those folders."
        }
        if let reason = Policy.skipReason(file) {
            return "Swoop does not move this item (\(reason)). It moves finished files, not folders, aliases, installers or partial downloads."
        }
        return nil
    }

    /// An existing file named by `key`, as an absolute URL.
    private func fileArgument(_ arguments: [String: Any], _ key: String) throws -> URL {
        guard let raw = arguments[key] as? String, !raw.isEmpty else {
            throw Refusal("Missing \"\(key)\": the absolute path of a file.")
        }
        let url = Self.expand(raw)
        guard raw.hasPrefix("/") || raw.hasPrefix("~") else { throw Refusal("Give an absolute path, not \"\(raw)\".") }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            throw Refusal("No file at \(url.path).")
        }
        if isDirectory.boolValue, (try? url.resourceValues(forKeys: [.isPackageKey]).isPackage) != true {
            throw Refusal("\(url.path) is a folder. Swoop files single files.")
        }
        return url
    }

    static func expand(_ path: String) -> URL {
        URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL
    }

    private func openJournal() throws -> Journal {
        if let journal { return journal }
        let opened = try Journal(path: configuration.journalPath)
        journal = opened
        return opened
    }

    /// Destination folders, rebuilt when older than `indexLifetime`. Watched folders are never destinations.
    private func destinations() throws -> [FolderProfile] {
        guard !configuration.projectRoots.isEmpty else {
            throw Refusal("Swoop has no project folders yet. Choose them in the Swoop app, or start the server with --roots <folder>[,<folder>].")
        }
        if let folders, clock().timeIntervalSince(indexedAt) < configuration.indexLifetime { return folders }
        let watched = configuration.watchedFolders
        let built = FolderIndexer.build(roots: configuration.projectRoots, options: configuration.indexOptions)
            .filter { folder in !watched.contains { Paths.isInside(folder.url, $0) } }
        folders = built
        indexedAt = clock()
        return built
    }

    /// The folder now holds this file: rank the next file with that in mind, as the app does.
    private func learn(_ features: FileFeatures, at destination: URL, in folderPath: String) {
        guard let index = folders?.firstIndex(where: { $0.path == folderPath }) else { return }
        let now = clock()
        folders?[index].members.append(MemberFile(
            relativePath: destination.lastPathComponent, ext: features.ext, nameTokens: features.nameTokens,
            textTokens: Array(features.textTokens.prefix(40)), added: now, modified: now
        ))
    }

    private func forget(_ destination: URL) {
        let folderPath = destination.deletingLastPathComponent().path
        guard let index = folders?.firstIndex(where: { $0.path == folderPath }) else { return }
        folders?[index].members.removeAll { $0.relativePath == destination.lastPathComponent }
    }

    // MARK: JSON-RPC

    static func success(id: Any, _ result: [String: Any]) -> [String: Any] {
        ["jsonrpc": "2.0", "id": id, "result": result]
    }

    static func failure(id: Any, code: Int, _ message: String) -> [String: Any] {
        ["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": message]]
    }

    private func encode(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]),
              let text = String(data: data, encoding: .utf8)
        else {
            return #"{"error":{"code":-32603,"message":"Internal error: reply could not be encoded"},"id":null,"jsonrpc":"2.0"}"#
        }
        return text
    }
}
