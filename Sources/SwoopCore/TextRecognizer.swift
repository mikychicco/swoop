import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision
import os

/// Reads the text inside images (screenshots, photos of documents) and scanned PDFs, so they are
/// suggested by what they say and not only by their file name ("Screenshot 2026-11-30 at 10.14.22.png").
///
/// Everything runs on this Mac through Apple's Vision framework: no network code, no model download,
/// no third-party dependency, and the recognised text is never stored anywhere but in memory.
///
/// Cost is bounded on purpose, because recognition is far slower than reading a text file:
/// - Images larger than `maxImageBytes` or smaller than `minImagePixels` are not read.
/// - Large images are decoded at no more than `maxPixelSize` pixels on the long side.
/// - Scanned PDFs get their first `maxPDFPages` pages recognised, never more.
/// - Each file is recognised at most once per run: results (including "no text") are cached by
///   path, size and modification date, so the evaluator, the folder index and later suggestions share one pass.
/// - `FolderIndexer.sampleText` limits how many images per destination folder are read.
/// - Nothing here touches the main thread; callers already run indexing and inspection off it.
public enum TextRecognizer {
    /// Bigger files (RAW exports, huge scans) are skipped: decoding them costs more than the text is worth.
    public static let maxImageBytes: Int64 = 25_000_000
    /// Icons, thumbnails and emoji have no readable text.
    public static let minImagePixels = 120
    /// Long side, in pixels, of the bitmap handed to Vision. Enough to read a full-screen screenshot.
    static let maxPixelSize = 2400
    /// Scanned PDFs: first pages only.
    public static let maxPDFPages = 3
    /// Longest text kept per file (callers ask for at most this much anyway).
    static let maxStoredChars = 6000
    /// Languages tried, most likely first. Dropped silently if the system does not support them.
    static let languages = ["it-IT", "en-US"]

    /// Image types Swoop reads text from: the ones the evaluator groups as images, plus a few siblings.
    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "tiff", "tif", "gif", "webp", "bmp"]

    /// True for image files whose text can be read (vector SVG is left to the name matcher).
    public static func isImage(ext: String) -> Bool {
        if imageExtensions.contains(ext) { return true }
        guard ext != "svg", let type = UTType(filenameExtension: ext) else { return false }
        return type.conforms(to: .image)
    }

    // MARK: Entry points

    /// Up to `maxChars` characters of text found in an image. Empty if there is none or the file is unreadable.
    public static func text(ofImageAt url: URL, maxChars: Int) -> String {
        cached(url, maxChars: maxChars) {
            guard let image = loadImage(at: url) else { return "" }
            return recognize(image)
        }
    }

    /// Text of a scanned PDF's first pages, for PDFs with no text layer. Empty if unreadable.
    public static func text(ofScannedPDFAt url: URL, maxChars: Int) -> String {
        cached(url, maxChars: maxChars) {
            guard let document = CGPDFDocument(url as CFURL), document.numberOfPages > 0 else { return "" }
            var text = ""
            var failed = false
            for number in 1...min(document.numberOfPages, maxPDFPages) {
                guard let page = document.page(at: number), let image = render(page: page) else { continue }
                guard let pageText = recognize(image) else { failed = true; continue }
                text += pageText + "\n"
                if text.count >= maxStoredChars { break }
            }
            return failed && text.isEmpty ? nil : text
        }
    }

    // MARK: Cache (at most one recognition per file per run)

    private struct Key: Hashable {
        let path: String
        let size: Int64
        let modified: Date
        let pdf: Bool
    }

    private static let cache = OSAllocatedUnfairLock<[Key: String]>(initialState: [:])
    /// Bounds memory in a long-running app: 1 500 files of at most 6 000 characters each.
    private static let cacheLimit = 1500

    /// `produce` returns nil when recognition failed (not cached, so a later call can try again) and "" for "no text".
    private static func cached(_ url: URL, maxChars: Int, produce: () -> String?) -> String {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let size = Int64(values?.fileSize ?? 0)
        guard size > 0, size <= maxImageBytes || url.pathExtension.lowercased() == "pdf" else { return "" }
        let key = Key(path: url.path, size: size, modified: values?.contentModificationDate ?? .distantPast,
                      pdf: url.pathExtension.lowercased() == "pdf")
        if let hit = cache.withLock({ $0[key] }) { return String(hit.prefix(maxChars)) }
        guard let produced = produce() else { return "" }
        let text = String(produced.prefix(maxStoredChars))
        cache.withLock { store in
            if store.count >= cacheLimit { store.removeAll(keepingCapacity: true) }
            store[key] = text
        }
        return String(text.prefix(maxChars))
    }

    // MARK: Vision

    /// How long one recognition may take. Normal images take about a second; Vision has been seen to hang
    /// for good on some inputs (a thread parked inside its text engine), which must not freeze indexing.
    static let recognitionTimeout: TimeInterval = 20
    /// After this many timeouts the engine is considered stuck (its queue is shared, so later calls would
    /// wait behind the hung one) and recognition is switched off for the rest of the run: names only.
    static let timeoutsBeforeGivingUp = 2
    private static let timeouts = OSAllocatedUnfairLock<Int>(initialState: 0)

    private final class Job: @unchecked Sendable {
        let image: CGImage
        let request = VNRecognizeTextRequest()
        let done = DispatchSemaphore(value: 0)
        var text: String?
        init(_ image: CGImage) { self.image = image }
    }

    /// Runs on-device recognition. "" when nothing readable is found; nil when Vision failed or timed out.
    static func recognize(_ image: CGImage) -> String? {
        guard timeouts.withLock({ $0 }) < timeoutsBeforeGivingUp else { return nil }
        let job = Job(image)
        let request = job.request
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        // Screenshots have small text: do not let Vision ignore it as noise.
        request.minimumTextHeight = 0.005
        if let supported = try? request.supportedRecognitionLanguages() {
            let wanted = languages.filter { supported.contains($0) }
            if !wanted.isEmpty { request.recognitionLanguages = wanted }
        }
        // Not on the caller's thread: if Vision hangs, only this worker is lost, not the whole run.
        DispatchQueue.global(qos: .utility).async {
            let handler = VNImageRequestHandler(cgImage: job.image, options: [:])
            if (try? handler.perform([job.request])) != nil {
                let lines = (job.request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                job.text = lines.joined(separator: "\n")
            }
            job.done.signal()
        }
        guard job.done.wait(timeout: .now() + recognitionTimeout) == .success else {
            request.cancel()
            timeouts.withLock { $0 += 1 }
            FileHandle.standardError.write(Data("swoop: text recognition timed out (\(image.width)x\(image.height) px), skipped\n".utf8))
            return nil
        }
        return job.text
    }

    /// Decodes the image, shrunk to `maxPixelSize` when larger. Nil for corrupt or tiny files.
    static func loadImage(at url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              max(width, height) >= minImagePixels
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        if max(width, height) > maxPixelSize {
            return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// Draws a PDF page onto a white bitmap whose long side is `maxPixelSize` at most (about 200 dpi on A4).
    static func render(page: CGPDFPage) -> CGImage? {
        let box = page.getBoxRect(.mediaBox)
        guard box.width > 1, box.height > 1 else { return nil }
        let scale = min(2.8, Double(maxPixelSize) / Double(max(box.width, box.height)))
        let width = Int(box.width * scale), height = Int(box.height * scale)
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.concatenate(page.getDrawingTransform(.mediaBox, rect: CGRect(x: 0, y: 0, width: width, height: height), rotate: 0, preserveAspectRatio: true))
        context.drawPDFPage(page)
        return context.makeImage()
    }
}
