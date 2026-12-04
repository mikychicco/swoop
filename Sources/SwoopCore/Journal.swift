import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public enum MoveState: String, Sendable, Codable {
    case pending, done, failed, undone
    /// The move happened, but the file is no longer where Swoop put it, so it cannot be undone.
    case unrecoverable
}

public struct MoveRecord: Sendable, Hashable, Identifiable {
    /// Batches of moves made by an AI agent start with this. The batch id is never rewritten,
    /// so the mark survives undo without a schema change (a decision's action becomes "undone").
    public static let agentBatchPrefix = "agent-"

    /// A new batch id for a move an agent asked for.
    public static func newAgentBatch() -> String { agentBatchPrefix + UUID().uuidString }

    public var id: Int64
    public var batch: String
    public var date: Date
    public var source: String
    public var destination: String
    public var state: MoveState
    public var note: String?

    /// True if an AI agent made this move through `swoop mcp`.
    public var byAgent: Bool { batch.hasPrefix(Self.agentBatchPrefix) }
}

/// What the user did with a suggestion. Feeds learning and the accuracy log.
public enum DecisionAction: String, Sendable, Codable {
    /// Moved to the top suggestion.
    case accepted
    /// Moved to the 2nd/3rd suggestion or a folder the user picked.
    case corrected
    /// Moved automatically (auto-move on, high confidence).
    case auto
    /// Moved by an AI agent through `swoop mcp`. Feeds learning like `auto`, but never counts as
    /// the user confirming a folder or as a suggestion they accepted.
    case agent
    /// Left where it is.
    case kept
    /// The move was undone afterwards. Ignored for learning.
    case undone
}

public struct DecisionRecord: Sendable {
    public var date: Date
    public var fileName: String
    public var tokens: [String]
    public var domain: String?
    public var ext: String
    public var chosenFolder: String?
    public var suggested: [String]
    public var confidence: Double?
    public var action: DecisionAction
    public var batch: String?

    public init(
        date: Date = Date(), fileName: String, tokens: [String], domain: String?, ext: String,
        chosenFolder: String?, suggested: [String], confidence: Double?, action: DecisionAction, batch: String?
    ) {
        self.date = date
        self.fileName = fileName
        self.tokens = tokens
        self.domain = domain
        self.ext = ext
        self.chosenFolder = chosenFolder
        self.suggested = suggested
        self.confidence = confidence
        self.action = action
        self.batch = batch
    }
}

public struct JournalError: Error, CustomStringConvertible {
    public let description: String
}

/// Append-only SQLite log of every move and decision. Source of truth for undo and learning.
/// Each move is written as `pending` before the file system is touched.
public final class Journal: @unchecked Sendable {
    private var db: OpaquePointer?
    private let lock = NSLock()

    public init(path: String) throws {
        if path != ":memory:" {
            try FileManager.default.createDirectory(
                at: URL(fileURLWithPath: path).deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(path, &db, flags, nil) == SQLITE_OK else {
            throw JournalError(description: "Cannot open journal at \(path)")
        }
        // The app, `swoop undo` and `swoop mcp` may write at the same time: wait for the lock instead of failing.
        sqlite3_busy_timeout(db, 3000)
        try execute("PRAGMA journal_mode=WAL;")
        try execute("""
            CREATE TABLE IF NOT EXISTS moves(
                id INTEGER PRIMARY KEY AUTOINCREMENT, batch TEXT NOT NULL, ts REAL NOT NULL,
                src TEXT NOT NULL, dst TEXT NOT NULL, state TEXT NOT NULL, note TEXT);
            CREATE TABLE IF NOT EXISTS decisions(
                id INTEGER PRIMARY KEY AUTOINCREMENT, ts REAL NOT NULL, file TEXT NOT NULL,
                tokens TEXT NOT NULL, domain TEXT, ext TEXT, chosen TEXT, suggested TEXT,
                confidence REAL, action TEXT NOT NULL, batch TEXT);
            CREATE TABLE IF NOT EXISTS snoozes(path TEXT PRIMARY KEY, until REAL NOT NULL);
            CREATE INDEX IF NOT EXISTS moves_batch ON moves(batch);
            CREATE INDEX IF NOT EXISTS decisions_batch ON decisions(batch);
            """)
    }

    deinit { sqlite3_close(db) }

    // MARK: Moves

    public func beginMove(batch: String, source: String, destination: String) throws -> Int64 {
        try write(
            "INSERT INTO moves(batch, ts, src, dst, state) VALUES(?, ?, ?, ?, ?)",
            [.text(batch), .real(Date().timeIntervalSince1970), .text(source), .text(destination), .text(MoveState.pending.rawValue)]
        )
    }

    public func finishMove(id: Int64, state: MoveState, note: String? = nil) throws {
        _ = try write("UPDATE moves SET state = ?, note = ? WHERE id = ?", [.text(state.rawValue), note.map(Value.text) ?? .null, .int(id)])
    }

    public func moves(inBatch batch: String) throws -> [MoveRecord] {
        try read("SELECT id, batch, ts, src, dst, state, note FROM moves WHERE batch = ? ORDER BY id", [.text(batch)], Self.moveRow)
    }

    public func recentMoves(limit: Int = 20) throws -> [MoveRecord] {
        try read("SELECT id, batch, ts, src, dst, state, note FROM moves ORDER BY id DESC LIMIT ?", [.int(Int64(limit))], Self.moveRow)
    }

    public func pendingMoves() throws -> [MoveRecord] {
        try read("SELECT id, batch, ts, src, dst, state, note FROM moves WHERE state = 'pending' ORDER BY id", [], Self.moveRow)
    }

    /// The most recent batch that still has completed moves.
    public func lastUndoableBatch() throws -> String? {
        try read("SELECT batch FROM moves WHERE state = 'done' ORDER BY id DESC LIMIT 1", [], { Self.text($0, 0) }).first ?? nil
    }

    // MARK: Decisions

    public func record(_ decision: DecisionRecord) throws {
        _ = try write(
            "INSERT INTO decisions(ts, file, tokens, domain, ext, chosen, suggested, confidence, action, batch) VALUES(?,?,?,?,?,?,?,?,?,?)",
            [
                .real(decision.date.timeIntervalSince1970), .text(decision.fileName),
                .text(decision.tokens.joined(separator: " ")), decision.domain.map(Value.text) ?? .null,
                .text(decision.ext), decision.chosenFolder.map(Value.text) ?? .null,
                .text(decision.suggested.joined(separator: "\n")), decision.confidence.map(Value.real) ?? .null,
                .text(decision.action.rawValue), decision.batch.map(Value.text) ?? .null,
            ]
        )
    }

    public func markDecisionsUndone(batch: String) throws {
        _ = try write("UPDATE decisions SET action = 'undone' WHERE batch = ?", [.text(batch)])
    }

    /// Learned habits: which domains and words went to which folders.
    public func priors() throws -> Priors {
        var priors = Priors()
        let rows = try read(
            "SELECT tokens, domain, chosen FROM decisions WHERE chosen IS NOT NULL AND action IN ('accepted','corrected','auto','agent')",
            [], { (Self.text($0, 0) ?? "", Self.text($0, 1), Self.text($0, 2) ?? "") }
        )
        for (tokens, domain, folder) in rows where !folder.isEmpty {
            priors.learnedTokens[folder, default: []].append(contentsOf: tokens.split(separator: " ").map(String.init))
            if let domain { priors.domainCounts[domain, default: [:]][folder, default: 0] += 1 }
        }
        return priors
    }

    /// Times the user (not auto-move) confirmed this folder.
    public func confirmedCount(folder: String) throws -> Int {
        try read(
            "SELECT COUNT(*) FROM decisions WHERE chosen = ? AND action IN ('accepted','corrected')",
            [.text(folder)], { Int(sqlite3_column_int64($0, 0)) }
        ).first ?? 0
    }

    /// Accuracy of past suggestions: share of decisions whose chosen folder was the top / a top-3 suggestion.
    public func liveAccuracy() throws -> (count: Int, top1: Double, top3: Double) {
        let rows = try read(
            "SELECT chosen, suggested FROM decisions WHERE chosen IS NOT NULL AND action IN ('accepted','corrected')",
            [], { (Self.text($0, 0) ?? "", (Self.text($0, 1) ?? "").split(separator: "\n").map(String.init)) }
        )
        guard !rows.isEmpty else { return (0, 0, 0) }
        let top1 = rows.filter { $0.1.first == $0.0 }.count
        let top3 = rows.filter { $0.1.prefix(3).contains($0.0) }.count
        return (rows.count, Double(top1) / Double(rows.count), Double(top3) / Double(rows.count))
    }

    // MARK: Snoozes ("Keep here")

    public func snooze(path: String, until: Date) throws {
        _ = try write("INSERT OR REPLACE INTO snoozes(path, until) VALUES(?, ?)", [.text(path), .real(until.timeIntervalSince1970)])
    }

    public func isSnoozed(path: String, at date: Date = Date()) throws -> Bool {
        try read("SELECT until FROM snoozes WHERE path = ?", [.text(path)], { sqlite3_column_double($0, 0) })
            .first.map { $0 > date.timeIntervalSince1970 } ?? false
    }

    // MARK: SQLite plumbing

    enum Value {
        case text(String), real(Double), int(Int64), null
    }

    private func execute(_ sql: String) throws {
        lock.lock()
        defer { lock.unlock() }
        var error: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(db, sql, nil, nil, &error) == SQLITE_OK else {
            let message = error.map { String(cString: $0) } ?? "unknown error"
            sqlite3_free(error)
            throw JournalError(description: message)
        }
    }

    @discardableResult
    private func write(_ sql: String, _ values: [Value]) throws -> Int64 {
        lock.lock()
        defer { lock.unlock() }
        let statement = try prepare(sql, values)
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_DONE else { throw lastError() }
        return sqlite3_last_insert_rowid(db)
    }

    private func read<T>(_ sql: String, _ values: [Value], _ row: (OpaquePointer) -> T) throws -> [T] {
        lock.lock()
        defer { lock.unlock() }
        let statement = try prepare(sql, values)
        defer { sqlite3_finalize(statement) }
        var result: [T] = []
        while true {
            let step = sqlite3_step(statement)
            if step == SQLITE_ROW { result.append(row(statement)); continue }
            if step == SQLITE_DONE { break }
            throw lastError()
        }
        return result
    }

    private func prepare(_ sql: String, _ values: [Value]) throws -> OpaquePointer {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw lastError() }
        for (offset, value) in values.enumerated() {
            let position = Int32(offset + 1)
            switch value {
            case .text(let text): sqlite3_bind_text(statement, position, text, -1, SQLITE_TRANSIENT)
            case .real(let real): sqlite3_bind_double(statement, position, real)
            case .int(let int): sqlite3_bind_int64(statement, position, int)
            case .null: sqlite3_bind_null(statement, position)
            }
        }
        return statement
    }

    private func lastError() -> JournalError {
        JournalError(description: String(cString: sqlite3_errmsg(db)))
    }

    private static func text(_ statement: OpaquePointer, _ column: Int32) -> String? {
        sqlite3_column_text(statement, column).map { String(cString: $0) }
    }

    private static func moveRow(_ statement: OpaquePointer) -> MoveRecord {
        MoveRecord(
            id: sqlite3_column_int64(statement, 0),
            batch: text(statement, 1) ?? "",
            date: Date(timeIntervalSince1970: sqlite3_column_double(statement, 2)),
            source: text(statement, 3) ?? "",
            destination: text(statement, 4) ?? "",
            state: MoveState(rawValue: text(statement, 5) ?? "") ?? .failed,
            note: text(statement, 6)
        )
    }
}
