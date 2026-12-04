import Foundation
import Testing
@testable import SwoopCore

/// New folders that hold only a few files: they must be able to win, and Swoop must not
/// sound sure when no file in the winning folder resembles the new one.
/// Each test compares the default weights with the one signal under test set to 0.
@Suite struct ColdStartTests {
    private func weights(_ change: (inout ScoringWeights) -> Void = { _ in }) -> ScoringWeights {
        var weights = ScoringWeights()
        change(&weights)
        return weights
    }

    private func index(_ temp: TempDir) -> [FolderProfile] {
        FolderIndexer.build(roots: [temp.url.appendingPathComponent("Projects")])
    }

    private func score(_ name: String, _ file: FileFeatures, _ folders: [FolderProfile], _ weights: ScoringWeights) -> Double {
        Scorer(folders: folders, weights: weights).rank(file, limit: folders.count).first { $0.displayName == name }!.score
    }

    // MARK: Sparse folders

    @Test func newFolderWithOneMatchingFileBeatsOldLargeFolder() throws {
        let temp = try TempDir()
        defer { temp.remove() }
        // An old, large folder whose file names share a common word with the new file…
        for index in 1...24 {
            try temp.file("Projects/Archive/Reports/report_week_\(index)_\(["sales", "board", "staff", "audit"][index % 4]).txt", "weekly numbers")
        }
        // …against a new folder holding one note about the same client.
        try temp.file(
            "Projects/Clients/Kickoff/notes.txt",
            "Bluefin bakery kickoff. Bluefin wants new ovens. Ovens budget and bakery layout."
        )
        let folders = index(temp)
        let file = incoming("Bluefin ovens report.pdf")

        let with = Scorer(folders: folders, weights: weights()).rank(file).first
        #expect(with?.displayName == "Projects/Clients/Kickoff")
        let without = Scorer(folders: folders, weights: weights { $0.sparseNeighbor = 0 }).rank(file).first
        #expect(without?.displayName == "Projects/Archive/Reports")
    }

    @Test func sparseBoostFadesAsTheFolderFillsUp() {
        let file = incoming("Bluefin ovens.pdf")
        let folders = [
            folder("Clients/Bluefin"),
            folder("Partners/Bluefin", members: [member("photo_1.jpg")]),
            folder("Suppliers/Bluefin", members: (1...4).map { member("photo_\($0).jpg") }),
            folder("Archive/Misc", members: [member("ovens_manual.pdf")]),
        ]
        func gain(_ name: String) -> Double {
            score(name, file, folders, weights()) - score(name, file, folders, weights { $0.sparseNeighbor = 0 })
        }
        // Same index, same words: only the boost differs. Full for an empty folder, smaller with one
        // file, none from `sparseFolderSize` files up.
        #expect(gain("Clients/Bluefin") > gain("Partners/Bluefin"))
        #expect(gain("Partners/Bluefin") > 0)
        #expect(gain("Suppliers/Bluefin") == 0)
    }

    @Test func parentWithoutOwnFilesGetsNoBoost() throws {
        let temp = try TempDir()
        defer { temp.remove() }
        // "Acme Robotics" holds no files itself: they sit in its subfolders. It is not a new folder.
        for index in 1...4 { try temp.file("Projects/Acme Robotics/Invoices/fattura_\(index)_marzo.txt", "importo iva totale") }
        for index in 1...4 { try temp.file("Projects/Acme Robotics/Proposals/scope_\(index)_gripper.txt", "gripper scope") }
        try temp.file("Projects/Other/notes.txt", "misc")
        let folders = index(temp)
        let file = incoming("Acme Robotics invoice.pdf", text: ["importo", "iva", "totale"])

        #expect(folders.first { $0.displayName.hasSuffix("/Acme Robotics") }?.members.isEmpty == true)
        let top = Scorer(folders: folders, weights: weights()).rank(file).first
        #expect(top?.displayName == "Projects/Acme Robotics/Invoices")
        // The parent's score does not depend on the cold-start boost.
        let parent = "Projects/Acme Robotics"
        #expect(abs(score(parent, file, folders, weights()) - score(parent, file, folders, weights { $0.sparseNeighbor = 0 })) < 1e-6)
    }

    // MARK: Calibration

    @Test func confidenceDropsWhenNoFileInTheWinnerResemblesTheNewOne() {
        let others = (1...5).map { folder("Other/Folder \($0)", members: [member("misc_\($0).pdf")]) }
        let lookalike = folder("Clients/Acme", members: (1...6).map { member("acme_invoice_\($0).pdf") })
        let wordsOnly = folder("Clients/Acme", members: (1...6).map { member("summary_\($0).pdf", text: ["acme", "invoice"]) })
        let file = incoming("acme invoice.pdf")
        func confidence(_ target: FolderProfile, _ weights: ScoringWeights) -> Double {
            Scorer(folders: [target] + others, weights: weights).rank(file).first!.confidence
        }
        let off = weights { $0.thinEvidenceMargin = 0 }
        // A near-duplicate already in the folder: the calibration barely moves the confidence.
        #expect(confidence(lookalike, weights()) > confidence(lookalike, off) - 0.05)
        // Only words match: the same winner, but clearly less sure.
        #expect(confidence(wordsOnly, weights()) < confidence(wordsOnly, off) - 0.1)
    }

    @Test func matchingContentsKeepConfidenceUp() {
        let words = ["bluefin", "forno", "importo", "iva", "scadenza", "pagamento", "totale", "fattura"]
        let others = (1...5).map { index in
            folder("Other/Folder \(index)", members: (1...4).map { member("misc_\(index)_\($0).txt", text: ["meeting", "agenda"]) })
        }
        let invoices = folder("Clients/Bluefin/Invoices", members: (1...6).map { member("doc_\($0).txt", text: words) })
        // The name says nothing ("scan" is how the file was made), the text says Bluefin invoice.
        let file = incoming("scan_0042.txt", text: words)
        func confidence(_ weights: ScoringWeights) -> Double {
            Scorer(folders: [invoices] + others, weights: weights).rank(file).first!.confidence
        }
        let uncalibrated = confidence(weights { $0.thinEvidenceMargin = 0 })
        // Without the text lookalike the calibration would treat this as thin evidence…
        #expect(confidence(weights { $0.textLookalikeWeight = 0 }) < uncalibrated - 0.1)
        // …with it, the confidence stays where it was.
        #expect(confidence(weights()) > uncalibrated - 0.02)
    }
}
