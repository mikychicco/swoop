import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Draws lines of text into pictures with CoreGraphics and CoreText. Used by the demo folders (a fake
/// invoice screenshot, a photo of a contract) and by the tests, so images with known text need no
/// binary fixtures checked in.
enum TextImageRenderer {
    /// Black text on white, like a screenshot of a document. Nil only if the system cannot create the bitmap.
    static func render(lines: [String], width: Int = 1400, fontSize: CGFloat = 44) -> CGImage? {
        let lineHeight = fontSize * 1.6
        let height = max(300, Int(lineHeight * CGFloat(lines.count + 2)))
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))

        let font = CTFontCreateWithName("Helvetica" as CFString, fontSize, nil)
        let attributes: [CFString: Any] = [
            kCTFontAttributeName: font,
            kCTForegroundColorAttributeName: CGColor(red: 0, green: 0, blue: 0, alpha: 1),
        ]
        var y = CGFloat(height) - lineHeight
        for line in lines {
            let text = CFAttributedStringCreate(nil, line as CFString, attributes as CFDictionary)!
            context.textPosition = CGPoint(x: 60, y: y)
            CTLineDraw(CTLineCreateWithAttributedString(text), context)
            y -= lineHeight
        }
        return context.makeImage()
    }

    /// Writes `image` as PNG or JPEG, chosen by the file extension.
    @discardableResult
    static func write(_ image: CGImage, to url: URL) -> Bool {
        let type: UTType = ["jpg", "jpeg"].contains(url.pathExtension.lowercased()) ? .jpeg : .png
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination)
    }

    /// Renders the lines and saves them as a picture file. Returns false if rendering or saving failed.
    @discardableResult
    static func writeImage(lines: [String], to url: URL) -> Bool {
        guard let image = render(lines: lines) else { return false }
        return write(image, to: url)
    }

    /// A one-page PDF that holds only a picture of the text, like the output of a scanner: no text layer.
    @discardableResult
    static func writeScannedPDF(lines: [String], to url: URL) -> Bool {
        guard let image = render(lines: lines) else { return false }
        var box = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        guard let context = CGContext(url as CFURL, mediaBox: &box, nil) else { return false }
        context.beginPDFPage(nil)
        context.draw(image, in: box)
        context.endPDFPage()
        context.closePDF()
        return true
    }
}
