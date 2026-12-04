import Foundation
import Testing
@testable import SwoopCore

@Suite struct TokenizerTests {
    @Test func dropsSeparatorsVersionsAndNoise() {
        #expect(Tokenizer.nameTokens("Acme_OffertaFinale-v2 (copia).pdf") == ["acme", "offerta"])
    }

    @Test func splitsCamelCaseAndAcronyms() {
        #expect(Tokenizer.tokens("PDFReportQ3 kickOffNotes") == ["report", "kick", "off", "notes"])
    }

    @Test func keepsYearsButNotOtherNumbers() {
        #expect(Tokenizer.tokens("Taxes 2025 INV-1042 3000") == ["taxes", "2025", "inv"])
    }

    @Test func foldsAccentsAndCase() {
        #expect(Tokenizer.tokens("Fattura Città PERCHÉ") == ["fattura", "citta", "perche"])
    }

    @Test func topTokensByFrequencyThenFirstSeen() {
        #expect(Tokenizer.topTokens(["b", "a", "b", "c", "a", "b"], limit: 2) == ["b", "a"])
    }
}

@Suite struct FileInspectorTests {
    @Test func registrableDomains() {
        #expect(FileInspector.registrableDomain(fromURL: "https://www.docs.acme.it/x.pdf") == "acme.it")
        #expect(FileInspector.registrableDomain(fromURL: "https://files.acme.co.uk/a") == "acme.co.uk")
        #expect(FileInspector.registrableDomain(fromURL: "not a url") == nil)
    }

    @Test func readsTextAndDownloadSource() throws {
        let temp = try TempDir()
        defer { temp.remove() }
        let file = try temp.file("Quote_Acme.txt", "Warehouse robot gripper quote for Acme. Gripper payload 5 kg.")
        DemoCorpus.setWhereFrom(file, "https://portal.acme-robotics.com/q.txt")
        let features = FileInspector.features(of: file)
        #expect(features.nameTokens == ["quote", "acme"])
        #expect(features.textTokens.first == "gripper")
        #expect(features.sourceDomain == "acme-robotics.com")
        #expect(features.domainTokens == ["acme", "robotics"])
    }

    @Test func unreadableFileGivesEmptyTextFast() throws {
        let temp = try TempDir()
        defer { temp.remove() }
        let file = try temp.file("locked.txt", "Secret warehouse text.")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path) }
        let start = Date()
        let sample = FileInspector.textSample(of: file, maxChars: 6000)
        #expect(sample.isEmpty)
        #expect(Date().timeIntervalSince(start) < 0.1)
    }

    @Test func genericHostsGiveNoWords() throws {
        let temp = try TempDir()
        defer { temp.remove() }
        let file = try temp.file("a.txt")
        DemoCorpus.setWhereFrom(file, "https://drive.google.com/file/1")
        let features = FileInspector.features(of: file)
        #expect(features.sourceDomain == "google.com")
        #expect(features.domainTokens.isEmpty)
    }
}

@Suite struct PolicyTests {
    @Test func skipsWhatShouldNeverBeFiled() throws {
        let temp = try TempDir()
        defer { temp.remove() }
        #expect(Policy.skipReason(try temp.file(".hidden")) == "hidden")
        #expect(Policy.skipReason(try temp.file(".DS_Store")) == "hidden")
        #expect(Policy.skipReason(try temp.file("movie.mp4.crdownload")) == "still downloading")
        #expect(Policy.skipReason(try temp.file("data.part")) == "still downloading")
        #expect(Policy.skipReason(try temp.file("Setup-1.2.dmg")) == "installer")
        #expect(Policy.skipReason(try temp.folder("Some Folder")) == "folder")
        #expect(Policy.skipReason(try temp.file("report.pdf")) == nil)
    }

    @Test func desktopFilesWaitUntilCold() {
        let settings = SwoopSettings(watchedFolders: [], projectRoots: [], desktopColdHours: 6)
        let now = Date()
        let desktop = URL(fileURLWithPath: "/Users/me/Desktop")
        let downloads = URL(fileURLWithPath: "/Users/me/Downloads")
        let hourAgo = now.addingTimeInterval(-3600)
        #expect(Policy.readiness(lastTouched: hourAgo, in: desktop, settings: settings, now: now) == .wait(until: hourAgo.addingTimeInterval(6 * 3600)))
        #expect(Policy.readiness(lastTouched: now.addingTimeInterval(-7 * 3600), in: desktop, settings: settings, now: now) == .ready)
        #expect(Policy.readiness(lastTouched: now, in: downloads, settings: settings, now: now) == .ready)
    }

    @Test func autoMoveIsOffByDefaultAndConservative() {
        let sure = Candidate(folderPath: "/p", displayName: "p", score: 1, confidence: 0.97, reasons: [])
        var settings = SwoopSettings.defaults()
        #expect(!Policy.shouldAutoMove(sure, confirmedInFolder: 10, settings: settings))
        settings.autoMove = true
        #expect(Policy.shouldAutoMove(sure, confirmedInFolder: 3, settings: settings))
        #expect(!Policy.shouldAutoMove(sure, confirmedInFolder: 2, settings: settings))
        var unsure = sure
        unsure.confidence = 0.9
        #expect(!Policy.shouldAutoMove(unsure, confirmedInFolder: 10, settings: settings))
    }
}

@Suite struct FolderIndexerTests {
    @Test func findsDestinationsAndTreatsCodeProjectsAsLeaves() throws {
        let temp = try TempDir()
        defer { temp.remove() }
        try temp.file("Projects/Acme/Invoices/INV-1.pdf")
        try temp.file("Projects/Acme/Invoices/INV-2.pdf")
        try temp.file("Projects/app/package.json", "{}")
        try temp.file("Projects/app/src/index.js")
        try temp.file("Projects/app/node_modules/lib/x.js")
        try temp.file("Projects/notes/.git/HEAD")
        try temp.file("Projects/notes/Clients/brief.md")
        try temp.file("Projects/.secret/a.txt")

        let profiles = FolderIndexer.build(roots: [temp.url.appendingPathComponent("Projects")])
        let names = Set(profiles.map(\.displayName))
        #expect(names.contains("Projects/Acme"))
        #expect(names.contains("Projects/Acme/Invoices"))
        #expect(names.contains("Projects/app"))
        #expect(!names.contains("Projects/app/src"), "code projects are not descended into")
        #expect(names.contains("Projects/notes/Clients"), "a git repo of documents is descended into")
        #expect(!names.contains { $0.contains("node_modules") || $0.contains(".secret") })

        let invoices = try #require(profiles.first { $0.displayName == "Projects/Acme/Invoices" })
        #expect(invoices.members.count == 2)
        #expect(invoices.pathTokens == ["acme"])
        let app = try #require(profiles.first { $0.displayName == "Projects/app" })
        #expect(app.isRepo)
        #expect(!app.members.contains { $0.relativePath.contains("node_modules") })
    }
}

@Suite struct ScorerTests {
    let folders = [
        folder("2025", members: [member("northwind_final_report.md"), member("fleet_kpi_export.csv")]),
        folder("Clients/Acme/Invoices", members: [member("Invoice_Acme_03.pdf"), member("Invoice_Acme_04.pdf")]),
        folder("Clients/Bluefin/Invoices", members: [member("Invoice_Bluefin_07.pdf")]),
        folder("Personal/Travel", members: [member("Lisbon itinerary.md")]),
    ]

    @Test func contentsBeatAnUninformativeFolderName() throws {
        let file = incoming("northwind_dashboard_q4.pdf")
        let contents = Scorer(folders: folders, mode: .contents).rank(file)
        #expect(contents.first?.displayName == "2025")
        let names = Scorer(folders: folders, mode: .nameOnly).rank(file)
        #expect(names.first?.displayName != "2025" || (names.first?.confidence ?? 0) < 0.5)
    }

    @Test func picksTheRightClientAmongSiblingFolders() {
        let ranked = Scorer(folders: folders, mode: .hybrid).rank(incoming("Invoice_Bluefin_08.pdf"))
        #expect(ranked.first?.displayName == "Clients/Bluefin/Invoices")
        // With only 4 folders every word is common, so the "Like …" reason may not trigger; words must.
        #expect(ranked.first?.reasons.contains { $0.hasPrefix("Shares words:") } == true)
    }

    @Test func noEvidenceMeansLowConfidence() {
        let ranked = Scorer(folders: folders, mode: .hybrid).rank(incoming("IMG_1234.jpg"))
        #expect(ranked.count == 3)
        #expect((ranked.first?.confidence ?? 1) < 0.5)
    }

    @Test func learnedDownloadDomainsCount() {
        let priors = Priors(domainCounts: ["travel-agency.com": ["/test/Personal/Travel": 4]])
        let file = incoming("confirmation.pdf", domain: "travel-agency.com")
        let ranked = Scorer(folders: folders, mode: .hybrid, priors: priors).rank(file)
        #expect(ranked.first?.displayName == "Personal/Travel")
        #expect(ranked.first?.reasons.contains { $0.contains("travel-agency.com") } == true)
    }

    @Test func neverSuggestsTheFolderTheFileIsIn() {
        var file = incoming("Invoice_Acme_05.pdf")
        file.url = URL(fileURLWithPath: "/test/Clients/Acme/Invoices/Invoice_Acme_05.pdf")
        let ranked = Scorer(folders: folders, mode: .hybrid).rank(file, limit: 10)
        #expect(!ranked.contains { $0.displayName == "Clients/Acme/Invoices" })
    }

    @Test func defaultCameraAndScannerNamesDoNotDecide() {
        let withScans = folders + [folder("Scans", members: [member("scan_0042.pdf")])]
        let file = incoming("scan_0099.pdf", text: ["northwind", "fleet", "kpi"])
        #expect(Scorer(folders: withScans, mode: .hybrid).rank(file).first?.displayName == "2025")
    }
}

@Suite struct JournalTests {
    @Test func learnsFromDecisionsAndForgetsUndoneOnes() throws {
        let journal = try Journal(path: ":memory:")
        func record(_ folder: String, _ action: DecisionAction, batch: String, suggested: [String]) throws {
            try journal.record(DecisionRecord(
                fileName: "a.pdf", tokens: ["acme", "quote"], domain: "acme.com", ext: "pdf",
                chosenFolder: folder, suggested: suggested, confidence: 0.8, action: action, batch: batch
            ))
        }
        try record("/p/Acme", .accepted, batch: "1", suggested: ["/p/Acme", "/p/B"])
        try record("/p/Acme", .corrected, batch: "2", suggested: ["/p/B", "/p/Acme"])
        try record("/p/B", .accepted, batch: "3", suggested: ["/p/B"])
        try journal.markDecisionsUndone(batch: "3")

        let priors = try journal.priors()
        #expect(priors.domainCounts["acme.com"] == ["/p/Acme": 2])
        #expect(priors.learnedTokens["/p/Acme"]?.filter { $0 == "acme" }.count == 2)
        #expect(priors.learnedTokens["/p/B"] == nil)
        #expect(try journal.confirmedCount(folder: "/p/Acme") == 2)

        let accuracy = try journal.liveAccuracy()
        #expect(accuracy.count == 2)
        #expect(accuracy.top1 == 0.5)
        #expect(accuracy.top3 == 1.0)
    }

    @Test func snoozes() throws {
        let journal = try Journal(path: ":memory:")
        try journal.snooze(path: "/d/a.pdf", until: Date().addingTimeInterval(60))
        #expect(try journal.isSnoozed(path: "/d/a.pdf"))
        #expect(try !journal.isSnoozed(path: "/d/a.pdf", at: Date().addingTimeInterval(120)))
        #expect(try !journal.isSnoozed(path: "/d/b.pdf"))
    }
}

@Suite struct MoverTests {
    @Test func movesWithoutOverwritingAndUndoes() throws {
        let temp = try TempDir()
        defer { temp.remove() }
        let desktop = try temp.folder("Desktop")
        let target = try temp.folder("Projects/Acme")
        try temp.file("Projects/Acme/offer.pdf", "existing")
        let source = try temp.file("Desktop/offer.pdf", "new")
        let mover = Mover(journal: try Journal(path: ":memory:"))

        let moved = try mover.move(source, into: target)
        #expect(moved.lastPathComponent == "offer (2).pdf")
        #expect(try String(contentsOf: target.appendingPathComponent("offer.pdf"), encoding: .utf8) == "existing")
        #expect(!FileManager.default.fileExists(atPath: source.path))

        let restored = try mover.undoLastBatch()
        #expect(restored.map(\.lastPathComponent) == ["offer.pdf"])
        #expect(try String(contentsOf: desktop.appendingPathComponent("offer.pdf"), encoding: .utf8) == "new")
        #expect(throws: MoveError.nothingToUndo) { try mover.undoLastBatch() }
    }

    @Test func undoNeverOverwritesANewFileWithTheSameName() throws {
        let temp = try TempDir()
        defer { temp.remove() }
        let target = try temp.folder("Projects/Acme")
        let mover = Mover(journal: try Journal(path: ":memory:"))
        try mover.move(try temp.file("Desktop/a.txt", "first"), into: target)
        try temp.file("Desktop/a.txt", "second")
        let restored = try mover.undoLastBatch()
        #expect(restored.map(\.lastPathComponent) == ["a (2).txt"])
        #expect(try String(contentsOf: temp.url.appendingPathComponent("Desktop/a.txt"), encoding: .utf8) == "second")
    }

    @Test func aFileThatVanishedDoesNotBlockOlderUndos() throws {
        let temp = try TempDir()
        defer { temp.remove() }
        let target = try temp.folder("Projects")
        let journal = try Journal(path: ":memory:")
        let mover = Mover(journal: journal)
        try mover.move(try temp.file("Desktop/older.txt"), into: target)
        let newer = try mover.move(try temp.file("Desktop/newer.txt"), into: target)
        try FileManager.default.removeItem(at: newer)  // the user moved it on by hand

        #expect(throws: MoveError.self) { try mover.undoLastBatch() }
        let restored = try mover.undoLastBatch()
        #expect(restored.map(\.lastPathComponent) == ["older.txt"])
        #expect(try journal.recentMoves().contains { $0.state == .unrecoverable })
    }

    @Test func refusesImpossibleMoves() throws {
        let temp = try TempDir()
        defer { temp.remove() }
        let mover = Mover(journal: try Journal(path: ":memory:"))
        let target = try temp.folder("Projects")
        #expect(throws: MoveError.self) { try mover.move(temp.url.appendingPathComponent("missing.pdf"), into: target) }
        let file = try temp.file("Projects/a.pdf")
        #expect(throws: MoveError.alreadyThere(file.path)) { try mover.move(file, into: target) }
        #expect(throws: MoveError.self) { try mover.move(file, into: temp.url.appendingPathComponent("nope")) }
        #expect(MoveError.otherDisk("/Volumes/USB").localizedDescription.contains("another disk"))
    }

    @Test func reconcileRepairsMovesInterruptedByACrash() throws {
        let temp = try TempDir()
        defer { temp.remove() }
        let journal = try Journal(path: ":memory:")
        // 1. The rename happened, the "done" write did not.
        let movedTo = try temp.file("Projects/a.pdf")
        let done = try journal.beginMove(batch: "b", source: temp.url.appendingPathComponent("Desktop/a.pdf").path, destination: movedTo.path)
        // 2. Crash before the rename.
        let stayed = try temp.file("Desktop/b.pdf")
        let notDone = try journal.beginMove(batch: "b", source: stayed.path, destination: temp.url.appendingPathComponent("Projects/b.pdf").path)
        // 3. Both paths exist: keep both.
        let both = try temp.file("Desktop/c.pdf")
        let bothCopy = try temp.file("Projects/c.pdf")
        let twice = try journal.beginMove(batch: "b", source: both.path, destination: bothCopy.path)

        #expect(try Mover(journal: journal).reconcile() == 3)
        let states = Dictionary(uniqueKeysWithValues: try journal.moves(inBatch: "b").map { ($0.id, $0.state) })
        #expect(states[done] == .done)
        #expect(states[notDone] == .failed)
        #expect(states[twice] == .failed)
        #expect(FileManager.default.fileExists(atPath: both.path) && FileManager.default.fileExists(atPath: bothCopy.path))
        #expect(try journal.pendingMoves().isEmpty)
    }
}
