import Foundation

public enum MoveError: Error, LocalizedError, Equatable {
    case sourceMissing(String)
    case destinationFolderMissing(String)
    case alreadyThere(String)
    case otherDisk(String)
    case nothingToUndo
    case undoFailed([String])

    public var errorDescription: String? {
        switch self {
        case .sourceMissing(let path): "The file is gone: \(path)"
        case .destinationFolderMissing(let path): "The folder no longer exists: \(path)"
        case .alreadyThere(let path): "The file is already in that folder: \(path)"
        case .otherDisk(let path):
            "That folder is on another disk (\(path)). Swoop only renames files within a disk, so it never has to copy and delete. Move this one by hand."
        case .nothingToUndo: "There is nothing to undo."
        case .undoFailed(let paths): "Could not undo: \(paths.joined(separator: ", "))"
        }
    }
}

/// Moves files safely: never overwrites, never deletes, journals every move before doing it.
/// Only same-disk moves are allowed, so every move is a rename and can be reversed by another rename.
public final class Mover: @unchecked Sendable {
    public let journal: Journal

    public init(journal: Journal) {
        self.journal = journal
    }

    /// Moves `source` into `folder`. A name clash gets a " (2)" suffix. Returns the new location.
    @discardableResult
    public func move(_ source: URL, into folder: URL, batch: String = UUID().uuidString) throws -> URL {
        let fm = FileManager.default
        guard fm.fileExists(atPath: source.path) else { throw MoveError.sourceMissing(source.path) }
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw MoveError.destinationFolderMissing(folder.path)
        }
        guard !Paths.same(source.deletingLastPathComponent(), folder) else {
            throw MoveError.alreadyThere(source.path)
        }
        guard Self.volume(of: source) == Self.volume(of: folder) else {
            throw MoveError.otherDisk(Self.volume(of: folder) ?? folder.path)
        }

        let destination = Self.freeDestination(for: source.lastPathComponent, in: folder)
        let id = try journal.beginMove(batch: batch, source: source.path, destination: destination.path)
        do {
            try relocate(source, to: destination)
            try journal.finishMove(id: id, state: .done)
            return destination
        } catch {
            try? journal.finishMove(id: id, state: .failed, note: error.localizedDescription)
            throw error
        }
    }

    /// Puts back every file of the most recent batch that still has completed moves.
    @discardableResult
    public func undoLastBatch() throws -> [URL] {
        guard let batch = try journal.lastUndoableBatch() else { throw MoveError.nothingToUndo }
        return try undo(batch: batch)
    }

    /// Puts back every completed move of `batch`, newest first. Returns where the files are now.
    @discardableResult
    public func undo(batch: String) throws -> [URL] {
        let fm = FileManager.default
        var restored: [URL] = []
        var failed: [String] = []
        for record in try journal.moves(inBatch: batch).filter({ $0.state == .done }).reversed() {
            let current = URL(fileURLWithPath: record.destination)
            let original = URL(fileURLWithPath: record.source)
            guard fm.fileExists(atPath: current.path) else {
                // Moved or deleted since: mark it so the next Undo reaches older moves instead of retrying this one.
                failed.append(record.destination)
                try? journal.finishMove(id: record.id, state: .unrecoverable, note: "File no longer at destination")
                continue
            }
            do {
                let parent = original.deletingLastPathComponent()
                try fm.createDirectory(at: parent, withIntermediateDirectories: true)
                let target = Self.freeDestination(for: original.lastPathComponent, in: parent)
                try relocate(current, to: target)
                try journal.finishMove(id: record.id, state: .undone)
                restored.append(target)
            } catch {
                failed.append(record.destination)
            }
        }
        if !restored.isEmpty { try journal.markDecisionsUndone(batch: batch) }
        if restored.isEmpty, !failed.isEmpty { throw MoveError.undoFailed(failed) }
        return restored
    }

    /// "report.pdf" → "report (2).pdf" → "report (3).pdf"… until the name is free in `folder`.
    public static func freeDestination(for name: String, in folder: URL) -> URL {
        let fm = FileManager.default
        var candidate = folder.appendingPathComponent(name)
        guard exists(candidate, fm) else { return candidate }
        let ext = (name as NSString).pathExtension
        let base = (name as NSString).deletingPathExtension
        var counter = 2
        repeat {
            let numbered = ext.isEmpty ? "\(base) (\(counter))" : "\(base) (\(counter)).\(ext)"
            candidate = folder.appendingPathComponent(numbered)
            counter += 1
        } while exists(candidate, fm)
        return candidate
    }

    /// True even for broken symlinks, so a dangling link is never replaced.
    private static func exists(_ url: URL, _ fm: FileManager) -> Bool {
        (try? fm.attributesOfItem(atPath: url.path)) != nil
    }

    /// Repairs moves left `pending` by a crash, by looking at what is actually on disk.
    /// Never moves or deletes anything. Returns how many records were repaired.
    @discardableResult
    public func reconcile() throws -> Int {
        let fm = FileManager.default
        let pending = try journal.pendingMoves()
        for record in pending {
            let sourceExists = Self.exists(URL(fileURLWithPath: record.source), fm)
            let destinationExists = Self.exists(URL(fileURLWithPath: record.destination), fm)
            switch (sourceExists, destinationExists) {
            case (false, true):
                try journal.finishMove(id: record.id, state: .done, note: "Recovered after restart")
            case (true, true):
                try journal.finishMove(id: record.id, state: .failed, note: "Both copies exist after a restart; both kept")
            case (true, false):
                try journal.finishMove(id: record.id, state: .failed, note: "Move did not happen")
            case (false, false):
                try journal.finishMove(id: record.id, state: .failed, note: "File not found at either path after a restart")
            }
        }
        return pending.count
    }

    private func relocate(_ source: URL, to destination: URL) throws {
        guard Self.volume(of: source) == Self.volume(of: destination.deletingLastPathComponent()) else {
            throw MoveError.otherDisk(destination.deletingLastPathComponent().path)
        }
        try coordinatedMove(source, to: destination)
    }

    /// Same-volume move: a rename, atomic. `moveItem` refuses to overwrite an existing file.
    private func coordinatedMove(_ source: URL, to destination: URL) throws {
        var coordinationError: NSError?
        var moveError: Error?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(
            writingItemAt: source, options: .forMoving,
            writingItemAt: destination, options: .forReplacing,
            error: &coordinationError
        ) { from, to in
            do {
                try FileManager.default.moveItem(at: from, to: to)
                coordinator.item(at: from, didMoveTo: to)
            } catch {
                moveError = error
            }
        }
        if let error = coordinationError ?? moveError { throw error }
    }

    /// Mount point of the disk holding `url`.
    public static func volume(of url: URL) -> String? {
        let values = try? url.resourceValues(forKeys: [.volumeURLKey])
        return values?.volume?.path
    }
}
