import Foundation
import PDFKit
import Testing
@testable import SwoopCore

/// Text inside screenshots, photos of documents and scanned PDFs, read on this Mac by Vision.
/// Pictures are drawn at test time with CoreText (TextImageRenderer), so no binary fixtures are checked in.
@Suite(.serialized) struct TextRecognitionTests {
    /// Three project folders whose text files use distinct words; none of them is named after a picture.
    private func projects(in temp: TempDir) throws -> [FolderProfile] {
        try temp.file("Projects/Orion Observatory/mirror.txt", "Telescope mirror polishing, lens calibration and dome alignment for the observatory.")
        try temp.file("Projects/Orion Observatory/notes.txt", "Observatory telescope maintenance: mirror coating, lens cleaning, calibration schedule.")
        try temp.file("Projects/Harbor Ferries/timetable.txt", "Ferry timetable for passengers: vessel departures, harbor berths, crossing times.")
        try temp.file("Projects/Harbor Ferries/crew.txt", "Ferry crew rota, vessel inspection, harbor fees and passenger counts.")
        try temp.file("Projects/Cedar Bakery/menu.txt", "Sourdough bread, croissant dough, flour orders, oven schedule and pastry prices.")
        try temp.file("Projects/Cedar Bakery/orders.txt", "Bakery flour order, butter delivery, pastry counter, bread oven maintenance.")
        return FolderIndexer.build(roots: [temp.url.appendingPathComponent("Projects")])
    }

    private func topFolder(_ file: URL, in folders: [FolderProfile], mode: ScoringMode = .contents) -> String? {
        Scorer(folders: folders, mode: mode).rank(FileInspector.features(of: file)).first?.displayName
    }

    @Test func screenshotIsFiledByTheTextInIt() throws {
        let temp = try TempDir()
        defer { temp.remove() }
        let folders = try projects(in: temp)
        let incoming = try temp.folder("Desktop")
        let screenshot = incoming.appendingPathComponent("Screenshot 2026-11-30 at 10.14.22.png")
        #expect(TextImageRenderer.writeImage(lines: ["Orion Observatory", "Telescope mirror polishing quote", "Lens calibration and dome alignment"], to: screenshot))

        let features = FileInspector.features(of: screenshot)
        #expect(features.textTokens.contains("telescope"), "recognised words: \(features.textTokens)")
        #expect(topFolder(screenshot, in: folders)?.hasSuffix("Orion Observatory") == true)
    }

    @Test func jpegPhotoIsReadToo() throws {
        let temp = try TempDir()
        defer { temp.remove() }
        let folders = try projects(in: temp)
        let photo = try temp.folder("Downloads").appendingPathComponent("IMG_4021.jpg")
        #expect(TextImageRenderer.writeImage(lines: ["Harbor Ferries", "Ferry timetable for passengers", "Vessel departures and harbor berths"], to: photo))
        #expect(topFolder(photo, in: folders)?.hasSuffix("Harbor Ferries") == true)
    }

    @Test func picturesInsideADestinationFolderMakeItKnownByTheirText() throws {
        let temp = try TempDir()
        defer { temp.remove() }
        // "Misc" has a meaningless name and holds only a screenshot of a bakery order.
        let misc = try temp.folder("Projects/Misc")
        #expect(TextImageRenderer.writeImage(lines: ["Sourdough bread order", "Flour and butter delivery", "Pastry counter and oven schedule"], to: misc.appendingPathComponent("IMG_0001.png")))
        try temp.file("Projects/Other/readme.txt", "Quarterly tax paperwork and accountant notes for the year.")
        let folders = FolderIndexer.build(roots: [temp.url.appendingPathComponent("Projects")])

        let note = try temp.file("Downloads/new_order.txt", "Flour order for the bakery: sourdough bread, butter, pastry.")
        #expect(topFolder(note, in: folders)?.hasSuffix("Misc") == true)
    }

    @Test func onlyAFewImagesPerFolderAreRead() throws {
        let temp = try TempDir()
        defer { temp.remove() }
        let folder = try temp.folder("Projects/Photos")
        let total = FolderIndexer.imageSamplesPerFolder + 2
        for index in 0..<total {
            #expect(TextImageRenderer.writeImage(lines: ["Telescope mirror polishing \(index)"], to: folder.appendingPathComponent("shot\(index).png")))
        }
        let profile = try #require(FolderIndexer.build(roots: [temp.url.appendingPathComponent("Projects")]).first)
        let read = profile.members.filter { !$0.textTokens.isEmpty }.count
        #expect(read == FolderIndexer.imageSamplesPerFolder)
    }

    @Test func imageWithoutTextFallsBackToItsName() throws {
        let temp = try TempDir()
        defer { temp.remove() }
        let folders = try projects(in: temp)
        // A white picture: nothing to read.
        let blank = try temp.folder("Downloads").appendingPathComponent("harbor_ferries_photo.png")
        #expect(TextImageRenderer.writeImage(lines: [], to: blank))

        let features = FileInspector.features(of: blank)
        #expect(features.textTokens.isEmpty)
        #expect(topFolder(blank, in: folders)?.hasSuffix("Harbor Ferries") == true)
    }

    @Test func corruptImageFallsBackToItsNameWithoutCrashing() throws {
        let temp = try TempDir()
        defer { temp.remove() }
        let folders = try projects(in: temp)
        let broken = try temp.folder("Downloads").appendingPathComponent("cedar_bakery_scan.png")
        try Data((0..<2000).map { UInt8(truncatingIfNeeded: $0 &* 31) }).write(to: broken)
        let empty = try temp.folder("Downloads").appendingPathComponent("empty.jpg")
        try Data().write(to: empty)

        #expect(FileInspector.features(of: broken).textTokens.isEmpty)
        #expect(FileInspector.features(of: empty).textTokens.isEmpty)
        #expect(topFolder(broken, in: folders)?.hasSuffix("Cedar Bakery") == true)
    }

    @Test func scannedPDFWithoutTextLayerIsRead() throws {
        let temp = try TempDir()
        defer { temp.remove() }
        let folders = try projects(in: temp)
        let scan = try temp.folder("Downloads").appendingPathComponent("scan_0042.pdf")
        #expect(TextImageRenderer.writeScannedPDF(lines: ["Harbor Ferries", "Ferry timetable for passengers", "Vessel departures and harbor berths"], to: scan))
        // Really a scan: PDFKit finds no text in it.
        let layer = (PDFDocument(url: scan)?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(layer.isEmpty)

        let features = FileInspector.features(of: scan)
        #expect(features.textTokens.contains("ferry"), "recognised words: \(features.textTokens)")
        #expect(topFolder(scan, in: folders)?.hasSuffix("Harbor Ferries") == true)
    }

    @Test func unreadablePDFFallsBackToItsName() throws {
        let temp = try TempDir()
        defer { temp.remove() }
        let folders = try projects(in: temp)
        let broken = try temp.folder("Downloads").appendingPathComponent("orion_observatory_scan.pdf")
        try Data("%PDF-1.4 this is not a real pdf".utf8).write(to: broken)

        #expect(FileInspector.features(of: broken).textTokens.isEmpty)
        #expect(topFolder(broken, in: folders)?.hasSuffix("Orion Observatory") == true)
    }

    @Test func recognisedImageTypes() {
        for ext in ["png", "jpg", "jpeg", "heic", "tiff", "gif", "webp"] { #expect(TextRecognizer.isImage(ext: ext), "\(ext)") }
        for ext in ["pdf", "txt", "docx", "svg", "zip", "mp4"] { #expect(!TextRecognizer.isImage(ext: ext), "\(ext)") }
    }
}
