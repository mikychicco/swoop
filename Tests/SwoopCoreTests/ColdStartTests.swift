import Foundation
import Testing
@testable import SwoopCore

/// New folders that hold only a few files: they must be able to win, and Swoop must not
/// sound sure when no file in the winning folder resembles the new one.
@Suite struct ColdStartTests {
    /// Weights with the cold-start signals turned off, to show each one makes the difference.
    private func without(_ change: (inout ScoringWeights) -> Void) -> ScoringWeights {
        var weights = ScoringWeights()
        change(&weights)
        return weights
    }

    private func index(_ temp: TempDir) -> [FolderProfile] {
        FolderIndexer.build(roots: [temp.url.appendingPathComponent("Projects")])
    }

    /// An old, large folder whose file names share a common word with the new file, against a
    /// folder created last week that holds one note about the same client.
    private func coldStartFixture(_ temp: TempDir) throws {
        for index in 1...24 {
            try temp.file("Projects/Archive/Reports/report_week_\(index)_\(["sales", "board", "staff", "audit"][index % 4]).txt", "weekly numbers")
        }
        try temp.file(
            "Projects/Clients/Kickoff/notes.txt",
            "Bluefin bakery kickoff. Bluefin wants new ovens. Ovens budget and bakery layout."
        )
    }

    @Test func newFolderWithOneMatchingFileBeatsOldLargeFolder() throws {
        let temp = try TempDir()
        defer { temp.remove() }
        try coldStartFixture(temp)
        let folders = index(temp)
        let file = incoming("Bluefin ovens report.pdf")

        let top = Scorer(folders: folders, weights: ScoringWeights()).rank(file).first
        #expect(top?.displayName == "Projects/Clients/Kickoff")

        let before = Scorer(folders: folders, weights: without { $0.sparseNeighbor = 0 }).rank(file).first
        #expect(before?.displayName == "Projects/Archive/Reports")
    }

    @Test func sparseBoostFadesAsTheFolderFillsUp() {
        let file = incoming("Bluefin ovens.pdf")
        let empty = folder("Clients/Bluefin")
        let full = folder("Clients/Bluefin", members: (1...6).map { member("photo_\($0).jpg") })
        let other = folder("Archive/Misc", members: [member("ovens_manual.pdf")])
        let weights = ScoringWeights()
        let emptyScore = Scorer(folders: [empty, other], weights: weights).rank(file, limit: 2)
            .first { $0.displayName == "Clients/Bluefin" }!.score
        let fullScore = Scorer(folders: [full, other], weights: weights).rank(file, limit: 2)
            .first { $0.displayName == "Clients/Bluefin" }!.score
        // Same words match either way; only the empty folder gets them counted as nearest-file evidence.
        #expect(emptyScore > fullScore)
    }

    @Test func confidenceDropsWhenNoFileInTheWinnerResemblesTheNewOne() {
        let others = (1...5).map { folder("Other/Folder \($0)", members: [member("misc_\($0).pdf")]) }
        let lookalike = folder("Clients/Acme", members: (1...6).map { member("acme_invoice_\($0).pdf") })
        let wordsOnly = folder("Clients/Acme", members: (1...6).map { member("summary_\($0).pdf", text: ["acme", "invoice"]) })
        let file = incoming("acme invoice.pdf")

        func confidence(_ target: FolderProfile, _ weights: ScoringWeights) -> Double {
            Scorer(folders: [target] + others, weights: weights).rank(file).first!.confidence
        }
        let off = without { $0.thinEvidenceMargin = 0 }
        // A near-duplicate already in the folder: the calibration barely moves the confidence.
        #expect(confidence(lookalike, ScoringWeights()) > 0.6)
        // Only words match: the same winner, but noticeably less sure than before.
        #expect(confidence(wordsOnly, ScoringWeights()) < confidence(wordsOnly, off) - 0.1)
    }

    @Test func matchingContentsKeepConfidenceUp() {
        let others = (1...5).map { folder("Other/Folder \($0)", members: [member("misc_\($0).txt", text: ["meeting", "agenda"])]) }
        let invoices = folder(
            "Clients/Bluefin/Invoices",
            members: (1...6).map { member("fattura_\($0).txt", text: ["bluefin", "forno", "importo", "iva"]) }
        )
        // The name says nothing ("scan" is how the file was made), the text says Bluefin invoice.
        let file = incoming("scan_0042.txt", text: ["bluefin", "forno", "importo", "iva"])
        func confidence(_ weights: ScoringWeights) -> Double {
            Scorer(folders: [invoices] + others, weights: weights).rank(file).first!.confidence
        }
        #expect(confidence(ScoringWeights()) > confidence(without { $0.thinEvidenceMargin = 0 }) - 0.05)
    }
}
