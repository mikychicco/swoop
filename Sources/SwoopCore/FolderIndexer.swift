import Foundation

public struct IndexOptions: Sendable {
    /// How deep under each project root folders become destinations (root's children = depth 1).
    public var maxDepth = 3
    /// Cap on member files recorded per folder.
    public var maxMembersPerFolder = 400
    /// How deep to look for member files inside a code repository.
    public var repoMemberDepth = 2
    /// How many of a folder's most recent readable files get their text sampled.
    public var textSamplesPerFolder = 4
    /// Turn off to index names only (much faster, no file contents read).
    public var readContent = true

    public init() {}
}

/// Builds the list of destination folders and what each one contains.
public enum FolderIndexer {
    /// Never a destination and never descended into, anywhere.
    public static let alwaysExcluded: Set<String> = [
        "node_modules", ".build", "DerivedData", "Pods", "venv", ".venv", "__pycache__", "site-packages",
        ".next", ".nuxt", ".cache", ".Trash", ".git", ".svn", ".hg", "Library", "Applications",
    ]
    /// Also skipped when collecting member files inside a code repository.
    public static let repoNoise: Set<String> = [
        "build", "dist", "target", "vendor", "coverage", "out", "bin", "obj", "env", "tmp", "logs",
    ]
    /// A folder holding one of these is a code project: a destination, but never descended into.
    public static let codeMarkers: Set<String> = [
        "Package.swift", "package.json", "pyproject.toml", "setup.py", "Cargo.toml", "go.mod",
        "pom.xml", "build.gradle", "Gemfile", "composer.json", "requirements.txt",
    ]
    public static let sourceExtensions: Set<String> = [
        "swift", "js", "mjs", "cjs", "ts", "tsx", "jsx", "py", "rb", "go", "rs", "java", "kt", "c", "cc",
        "cpp", "h", "hpp", "m", "cs", "php", "sh", "vue", "svelte",
    ]

    private static let resourceKeys: [URLResourceKey] = [
        .isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .isAliasFileKey, .isHiddenKey,
        .contentModificationDateKey, .addedToDirectoryDateKey,
    ]

    public static func build(roots: [URL], options: IndexOptions = IndexOptions()) -> [FolderProfile] {
        var profiles: [FolderProfile] = []
        var seen = Set<String>()
        for root in roots {
            let rootURL = URL(fileURLWithPath: Paths.canonical(root), isDirectory: true)
            var queue: [(url: URL, depth: Int)] = childFolders(of: rootURL).map { ($0, 1) }
            while !queue.isEmpty {
                let (found, depth) = queue.removeFirst()
                let folder = URL(fileURLWithPath: Paths.canonical(found), isDirectory: true)
                guard seen.insert(folder.path).inserted else { continue }
                let repo = isRepository(folder)
                profiles.append(profile(for: folder, root: rootURL, isRepo: repo, options: options))
                if !repo, depth < options.maxDepth {
                    queue.append(contentsOf: childFolders(of: folder).map { ($0, depth + 1) })
                }
            }
        }
        return profiles
    }

    /// Visible subfolders that can be destinations (not bundles, links or tool folders).
    public static func childFolders(of folder: URL) -> [URL] {
        entries(of: folder).filter { url in
            guard let values = try? url.resourceValues(forKeys: Set(resourceKeys)) else { return false }
            return values.isDirectory == true && values.isPackage != true && values.isSymbolicLink != true
                && !alwaysExcluded.contains(url.lastPathComponent)
        }.sorted { $0.path < $1.path }
    }

    /// True for code projects. A git repository of documents (notes, client folders) is NOT one:
    /// it is indexed like any folder tree, because that is exactly where documents get filed.
    public static func isRepository(_ folder: URL) -> Bool {
        let fm = FileManager.default
        func has(_ name: String) -> Bool { fm.fileExists(atPath: folder.appendingPathComponent(name).path) }
        let children = entries(of: folder)
        if codeMarkers.contains(where: has) || children.contains(where: { $0.pathExtension == "xcodeproj" }) {
            return true
        }
        guard has(".git") else { return false }
        if has("src") || has("Sources") { return true }
        let files = children.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true }
        let source = files.filter { sourceExtensions.contains($0.pathExtension.lowercased()) }.count
        return !files.isEmpty && Double(source) / Double(files.count) >= 0.5
    }

    static func entries(of folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: resourceKeys, options: [.skipsHiddenFiles]
        )) ?? []
    }

    static func profile(for folder: URL, root: URL, isRepo: Bool, options: IndexOptions) -> FolderProfile {
        let relative = Paths.relative(folder, to: root) ?? folder.lastPathComponent
        let components = relative.split(separator: "/").map(String.init)
        let ancestors = components.dropLast()
        let folderModified =
            (try? folder.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast

        var members = collectMembers(in: folder, maxDepth: isRepo ? options.repoMemberDepth : 1, isRepo: isRepo, limit: options.maxMembersPerFolder)
        if options.readContent {
            sampleText(into: &members, folder: folder, count: options.textSamplesPerFolder)
        }

        return FolderProfile(
            path: folder.path,
            displayName: ([root.lastPathComponent] + components).joined(separator: "/"),
            nameTokens: Tokenizer.tokens(folder.lastPathComponent),
            pathTokens: ancestors.flatMap { Tokenizer.tokens($0) },
            isRepo: isRepo,
            folderModified: folderModified,
            members: members
        )
    }

    /// Files (and document bundles such as .pages or .key) inside the folder.
    static func collectMembers(in folder: URL, maxDepth: Int, isRepo: Bool, limit: Int) -> [MemberFile] {
        var result: [MemberFile] = []
        var queue: [(URL, Int)] = [(folder, 1)]
        while !queue.isEmpty, result.count < limit {
            let (dir, depth) = queue.removeFirst()
            for url in entries(of: dir) {
                guard let values = try? url.resourceValues(forKeys: Set(resourceKeys)),
                      values.isSymbolicLink != true, values.isAliasFile != true
                else { continue }
                let name = url.lastPathComponent
                if values.isDirectory == true, values.isPackage != true {
                    let skip = alwaysExcluded.contains(name) || (isRepo && repoNoise.contains(name.lowercased()))
                    if !skip, depth < maxDepth { queue.append((url, depth + 1)) }
                    continue
                }
                let modified = values.contentModificationDate ?? .distantPast
                let relative = Paths.relative(url, to: folder) ?? name
                result.append(MemberFile(
                    relativePath: relative,
                    ext: url.pathExtension.lowercased(),
                    nameTokens: Tokenizer.nameTokens(name),
                    added: values.addedToDirectoryDate ?? modified,
                    modified: modified
                ))
                if result.count >= limit { break }
            }
        }
        return result
    }

    /// Images (screenshots, photos of documents) read per folder while indexing. Recognition takes far
    /// longer than reading a text file, so this stays small; the newest images are the ones read.
    /// Each image is recognised once per run (TextRecognizer caches it), so re-indexing costs nothing extra.
    static let imageSamplesPerFolder = 10

    /// Reads text from the most recent readable members so the folder is known by its contents.
    static func sampleText(into members: inout [MemberFile], folder: URL, count: Int) {
        guard count > 0 else { return }
        let newestFirst = members.indices.sorted { members[$0].modified > members[$1].modified }
        let documents = newestFirst.filter { FileInspector.canReadText(ext: members[$0].ext) }.prefix(count)
        let images = newestFirst.filter { TextRecognizer.isImage(ext: members[$0].ext) }.prefix(imageSamplesPerFolder)
        for index in Array(documents) + Array(images) {
            let url = folder.appendingPathComponent(members[index].relativePath)
            let text = FileInspector.textSample(of: url, maxChars: 4000)
            members[index].textTokens = Tokenizer.topTokens(Tokenizer.tokens(text), limit: 40)
        }
    }
}
