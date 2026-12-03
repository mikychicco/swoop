import Foundation

/// Path helpers that survive macOS aliases such as /tmp → /private/tmp and /var → /private/var.
public enum Paths {
    /// Canonical absolute path (symlinks resolved, "." and ".." removed).
    public static func canonical(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }

    public static func same(_ a: URL, _ b: URL) -> Bool {
        canonical(a) == canonical(b)
    }

    /// `child` relative to `base` ("Acme/Invoices"), or nil if it is not inside it.
    public static func relative(_ child: URL, to base: URL) -> String? {
        let childParts = URL(fileURLWithPath: canonical(child)).pathComponents
        let baseParts = URL(fileURLWithPath: canonical(base)).pathComponents
        guard childParts.count >= baseParts.count, Array(childParts.prefix(baseParts.count)) == baseParts else {
            return nil
        }
        return childParts.dropFirst(baseParts.count).joined(separator: "/")
    }

    /// True if `child` is `base` or inside it.
    public static func isInside(_ child: URL, _ base: URL) -> Bool {
        relative(child, to: base) != nil
    }
}
