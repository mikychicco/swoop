import Foundation
@testable import SwoopCore

/// A fresh temporary directory. Call `remove()` in a `defer`: cleaning up in `deinit` is unsafe,
/// because Swift may release the object right after its last use, before the test is done.
final class TempDir {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("swoop-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func remove() { try? FileManager.default.removeItem(at: url) }

    @discardableResult
    func folder(_ path: String) throws -> URL {
        let folder = url.appendingPathComponent(path, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    @discardableResult
    func file(_ path: String, _ text: String = "content") throws -> URL {
        let file = url.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: file, atomically: true, encoding: .utf8)
        return file
    }
}

func member(_ name: String, text: [String] = []) -> MemberFile {
    MemberFile(
        relativePath: name, ext: (name as NSString).pathExtension.lowercased(),
        nameTokens: Tokenizer.nameTokens(name), textTokens: text,
        added: Date(timeIntervalSince1970: 0), modified: Date(timeIntervalSince1970: 0)
    )
}

func folder(_ path: String, members: [MemberFile] = []) -> FolderProfile {
    let parts = path.split(separator: "/").map(String.init)
    return FolderProfile(
        path: "/test/" + path, displayName: path,
        nameTokens: Tokenizer.tokens(parts.last ?? path),
        pathTokens: parts.dropLast().flatMap { Tokenizer.tokens($0) },
        isRepo: false, folderModified: Date(timeIntervalSince1970: 0), members: members
    )
}

func incoming(_ name: String, text: [String] = [], domain: String? = nil) -> FileFeatures {
    var domainTokens: [String] = []
    if let domain, let label = FileInspector.brandLabel(ofDomain: domain) { domainTokens = Tokenizer.tokens(label) }
    return FileFeatures(
        url: URL(fileURLWithPath: "/incoming/" + name), name: name,
        ext: (name as NSString).pathExtension.lowercased(), nameTokens: Tokenizer.nameTokens(name),
        textTokens: text, sourceDomain: domain, domainTokens: domainTokens
    )
}
