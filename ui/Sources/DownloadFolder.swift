import Foundation

enum DownloadFolder {
    static let url = URL.documentsDirectory.appending(path: "Downloads")

    /// The path below this folder.
    static func name(of file: URL) -> String { file.path.range(of: "/Documents/Downloads/").map { String(file.path[$0.upperBound...]) } ?? file.lastPathComponent }

    /// iOS moves the app's folder with every update, so a saved page has a new address then.
    static func current(_ address: String) -> String {
        guard let old = URL(string: address), old.isFileURL, old.path.contains("/Documents/Downloads/") else { return address }
        return url.appending(path: name(of: old)).absoluteString
    }

    /// Whether a name, perhaps with folders, stays inside.
    static func isSafe(_ name: String) -> Bool {
        name.split(separator: "/", omittingEmptySubsequences: false).allSatisfy { !$0.isEmpty && !$0.hasPrefix(".") && !$0.contains { "\\:\0".contains($0) } }
    }

    /// A place for the file that is not taken yet.
    static func file(_ suggested: String) -> URL {
        let name = suggested as NSString
        var file = url.appending(path: suggested), number = 1
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        while FileManager.default.fileExists(atPath: file.path) {
            file = url.appending(path: "\(name.deletingPathExtension) (\(number))" + (name.pathExtension.isEmpty ? "" : "." + name.pathExtension))
            number += 1
        }
        return file
    }

    /// The new place, or nil if the file stays where it is.
    static func move(_ file: URL, to name: String, overwrite: Bool) -> URL? {
        let wanted = url.appending(path: name)
        guard isSafe(name), wanted.path != file.path else { return nil }
        let place = overwrite ? wanted : Self.file(name)
        try? FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
        if overwrite { try? FileManager.default.removeItem(at: place) }
        return (try? FileManager.default.moveItem(at: file, to: place)) == nil ? nil : place
    }
}
