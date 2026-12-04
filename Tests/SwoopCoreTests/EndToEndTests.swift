import Foundation
import Testing
@testable import SwoopCore

/// The whole pipeline on the demo folders: index → scan → rank → move → learn → undo.
@Suite(.serialized) struct EngineTests {
    private func engine(in temp: TempDir, coldHours: Double = 0) throws -> (SwoopEngine, (projects: URL, desktop: URL, downloads: URL)) {
        let demo = try DemoCorpus.create(at: temp.url)
        var settings = SwoopSettings(watchedFolders: [demo.desktop.path, demo.downloads.path], projectRoots: [demo.projects.path])
        settings.desktopColdHours = coldHours
        return (SwoopEngine(settings: settings, journal: try Journal(path: ":memory:")), demo)
    }

    private func waitForPending(_ engine: SwoopEngine, atLeast count: Int) async throws -> EngineSnapshot {
        for _ in 0..<150 {
            let snapshot = await engine.snapshot()
            if snapshot.pending.count >= count, !snapshot.status.indexing { return snapshot }
            try await Task.sleep(for: .milliseconds(100))
        }
        return await engine.snapshot()
    }

    @Test func suggestsMovesLearnsAndUndoes() async throws {
        let temp = try TempDir()
        defer { temp.remove() }
        let (engine, demo) = try engine(in: temp)
        await engine.start()
        defer { Task { await engine.stop() } }

        let snapshot = try await waitForPending(engine, atLeast: 8)
        #expect(snapshot.pending.count == 8)
        let invoice = try #require(snapshot.pending.first { $0.file.lastPathComponent == "Fattura_0912.txt" })
        #expect(invoice.suggestion.top?.displayName == "Projects/Bluefin Bakery/Invoices")

        let destination = try await engine.accept(invoice.id, folder: invoice.suggestion.top!.folderPath)
        #expect(FileManager.default.fileExists(atPath: destination.path))
        #expect(!FileManager.default.fileExists(atPath: invoice.file.path))
        let afterMove = await engine.snapshot()
        #expect(afterMove.pending.count == 7)
        #expect(afterMove.liveAccuracy.count == 1)
        #expect(afterMove.liveAccuracy.top1 == 1)

        let restored = try await engine.undoLast()
        #expect(restored.map(\.lastPathComponent) == ["Fattura_0912.txt"])
        #expect(FileManager.default.fileExists(atPath: demo.downloads.appendingPathComponent("Fattura_0912.txt").path))
        let afterUndo = await engine.snapshot()
        #expect(afterUndo.liveAccuracy.count == 0, "undone decisions do not count")
        #expect(afterUndo.pending.contains { $0.file.lastPathComponent == "Fattura_0912.txt" }, "back in the list at once")
        #expect(afterUndo.pending.count == 8, "listed once, not twice under two path spellings")
    }

    @Test func keepHereHidesTheFile() async throws {
        let temp = try TempDir()
        defer { temp.remove() }
        let (engine, _) = try engine(in: temp)
        await engine.start()
        defer { Task { await engine.stop() } }
        let snapshot = try await waitForPending(engine, atLeast: 8)
        let item = try #require(snapshot.pending.first)
        await engine.keep(item.id)
        await engine.scanAll()
        #expect(!(await engine.snapshot().pending.contains { $0.id == item.id }))
    }

    @Test func desktopFilesInUseWait() async throws {
        let temp = try TempDir()
        defer { temp.remove() }
        let (engine, _) = try engine(in: temp, coldHours: 6)
        await engine.start()
        defer { Task { await engine.stop() } }
        let snapshot = try await waitForPending(engine, atLeast: 5)
        // Just copied to the Desktop counts as "in use": only the 5 Downloads are suggested.
        #expect(snapshot.pending.count == 5)
        #expect(snapshot.pending.allSatisfy { $0.watchedFolder.lastPathComponent == "Downloads" })
        #expect(snapshot.status.waitingCount == 3)
    }

    @Test func picksUpNewFilesFromTheWatcher() async throws {
        let temp = try TempDir()
        defer { temp.remove() }
        let (engine, demo) = try engine(in: temp)
        await engine.start()
        defer { Task { await engine.stop() } }
        _ = try await waitForPending(engine, atLeast: 8)
        try "Lisbon flight boarding pass, hotel Alfama booking".write(
            to: demo.downloads.appendingPathComponent("lisbon_boarding_pass.txt"), atomically: true, encoding: .utf8)
        let snapshot = try await waitForPending(engine, atLeast: 9)
        let item = try #require(snapshot.pending.first { $0.file.lastPathComponent == "lisbon_boarding_pass.txt" })
        #expect(item.suggestion.top?.displayName == "Projects/Personal/Travel")
    }
}

@Suite(.serialized) struct EvaluatorTests {
    @Test func reportsAllModesAndReadingContentsBeatsNames() throws {
        let temp = try TempDir()
        defer { temp.remove() }
        let demo = try DemoCorpus.create(at: temp.url)
        let folders = FolderIndexer.build(roots: [demo.projects])
        let results = Evaluator.run(folders: folders, onlyArrivals: false)
        #expect(results.map(\.mode) == [.nameOnly, .contents, .hybrid])
        #expect(results.allSatisfy { $0.count == 71 })
        let byMode = Dictionary(uniqueKeysWithValues: results.map { ($0.mode, $0) })
        #expect(byMode[.contents]!.top1 > byMode[.nameOnly]!.top1)
        #expect(byMode[.hybrid]!.top1 >= byMode[.contents]!.top1 - 0.05)
        #expect(Evaluator.table(results, folders: folders.count).contains("Folder names only"))
    }

    /// What `swoop demo` then `swoop eval` shows: documents and images that arrive on a Desktop, all filed right.
    /// The demo's pictures have meaningless names, so only the text drawn in them (read by Vision) files them.
    @Test func demoPicturesAreFiledByTheirText() throws {
        let temp = try TempDir()
        defer { temp.remove() }
        let demo = try DemoCorpus.create(at: temp.url)
        let folders = FolderIndexer.build(roots: [demo.projects])
        let results = Evaluator.run(folders: folders)
        for result in results where result.mode != .nameOnly {
            #expect(result.top1 == 1, "\(result.mode) top-1 \(result.top1)")
            #expect(result.byType["Images"]?.count == DemoCorpus.images.count)
            #expect(result.byType["Images"]?.top1 == 1)
        }
    }

    @Test func emptyResultsPrintAMessageInsteadOfCrashing() {
        #expect(Evaluator.table([], folders: 3) == "No files to evaluate.")
    }

    @Test func hashIsStable() {
        #expect(Evaluator.stableHash("swoop") == Evaluator.stableHash("swoop"))
        #expect(Evaluator.stableHash("a") != Evaluator.stableHash("b"))
    }
}
