import Foundation

/// The file of the visited pages: a line for each visit, added at the end. So a visit costs the same however many there were before.
final class HistoryFile {
    private let url: URL
    private let queue = DispatchQueue(label: "history", qos: .utility)
    /// How long visits are kept.
    private static let year: TimeInterval = 365 * 86400

    init(_ url: URL) { self.url = url }

    /// The newest first.
    func read() -> [Page] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        var seen = Set<UUID>(), pages: [Page] = [], lines = 0
        let oldest = Date.now.timeIntervalSinceReferenceDate - Self.year
        // A visit whose title changed has several lines, the last one counts.
        for line in text.utf8.split(separator: 10).reversed() {
            lines += 1
            let parts = line.split(separator: 9, maxSplits: 3, omittingEmptySubsequences: false).map { String(Substring($0)) }
            guard parts.count == 4, let id = UUID(uuidString: parts[0]), let time = TimeInterval(parts[1]), time > oldest, seen.insert(id).inserted else { continue }
            pages.append(Page(id: id, title: parts[3], address: parts[2], date: Date(timeIntervalSinceReferenceDate: time)))
        }
        pages.sort { $0.date > $1.date }
        // Mostly lines that nobody needs.
        if lines > 2 * pages.count + 100 { replace(with: pages) }
        return pages
    }

    func add(_ page: Page) {
        queue.async { [url] in
            let data = Data(Self.line(page).utf8)
            guard let file = try? FileHandle(forWritingTo: url) else { return (try? data.write(to: url)) ?? () }
            _ = try? file.seekToEnd()
            try? file.write(contentsOf: data)
            try? file.close()
        }
    }

    func replace(with pages: [Page]) {
        queue.async { [url] in try? Data(pages.reversed().map(Self.line).joined().utf8).write(to: url, options: .atomic) }
    }

    private static func line(_ page: Page) -> String {
        let words = [page.id.uuidString, String(page.date.timeIntervalSinceReferenceDate), page.address, page.title]
        return words.map { String($0.map { $0.isNewline || $0 == "\t" ? " " : $0 }) }.joined(separator: "\t") + "\n"
    }
}
