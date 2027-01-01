import Foundation

/// What fits to the text in the address field, the best first.
struct Found {
    var pages: [Page] = []
    /// Those of them that are open already: the numbers of their tabs.
    var tabs: Set<UUID> = []
    /// The first is a website whose name begins with the text, so it stands above what the search engine offers.
    var leads = false
}

/// Every page that was visited or kept, once, with what it is found by. It is made when typing begins and again only after a change, not for each letter.
final class PageIndex {
    private struct Entry {
        /// As bytes, which are searched in milliseconds even after a year. The title with a space in front, so that each of its words has one.
        let page: Page, title: [UInt8], address: [UInt8]
        /// As on the start page: visits count less the older they are.
        let score: Double
    }
    private var entries: [Entry] = [], key = 0

    /// Without regard to capitals and accents, and to the dot of the i, which is no accent.
    static func plain(_ text: String) -> String { text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).replacing("ı", with: "i") }

    private static func words(_ title: String) -> [UInt8] { Array((" " + plain(title)).utf8) }
    private static func has(_ whole: [UInt8], _ part: [UInt8]) -> Bool { whole.withUnsafeBytes { all in part.withUnsafeBytes { memmem(all.baseAddress!, all.count, $0.baseAddress!, $0.count) != nil } } }

    /// As people type it: without the protocol and "www.".
    static func short(_ address: String) -> String {
        let rest = address.range(of: "://").map { address[$0.upperBound...] } ?? address[...]
        return plain(String(rest.hasPrefix("www.") ? rest.dropFirst(4) : rest))
    }

    private func fill(_ kept: [Page], _ history: [Page]) {
        var hasher = Hasher()
        hasher.combine(kept)
        hasher.combine(history.count)
        // The title of a page comes after its address.
        hasher.combine(Array(history.prefix(20)))
        let now = hasher.finalize()
        guard now != key || entries.isEmpty else { return }
        key = now
        var scores: [String: Double] = [:], first: [String: Page] = [:], order: [String] = []
        func add(_ page: Page, _ worth: Double) {
            if first[page.address] == nil { first[page.address] = page; order.append(page.address) }
            scores[page.address, default: 0] += worth
        }
        for page in kept where !page.isFolder { add(page, 1) }
        for page in history { add(page, pow(0.5, max(0, -page.date.timeIntervalSinceNow) / 864_000)) }
        entries = order.compactMap { address in first[address].map { Entry(page: $0, title: Self.words($0.title), address: Array(Self.short(address).utf8), score: scores[address] ?? 0) } }
    }

    func find(_ typed: String, kept: [Page], history: [Page], open: [Tab]) -> Found {
        let text = Self.short(typed.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !text.isEmpty else { return Found() }
        fill(kept, history)
        /// 0: the address begins with the text, 1: a word of the title does, 2: it is somewhere in them.
        let part = Array(text.utf8), word = Array((" " + text).utf8)
        func rank(_ title: [UInt8], _ address: [UInt8]) -> Int? {
            if address.starts(with: part) { return 0 }
            if Self.has(title, word) { return 1 }
            return Self.has(title, part) || !address.isEmpty && Self.has(address, part) ? 2 : nil
        }
        var best: [(rank: Int, score: Double, page: Page)] = entries.compactMap { one in rank(one.title, one.address).map { ($0, one.score, one.page) } }
        var known = Set(best.map(\.page.address))
        for tab in open where known.insert(tab.address).inserted { if let rank = rank(Self.words(tab.name), Array(Self.short(tab.address).utf8)) { best.append((rank, 1, Page(title: tab.name, address: tab.address))) } }
        // Of pages that were seen equally often the shorter address is the more general one.
        best.sort { ($0.rank, -$0.score, $0.page.address.count, $0.page.address) < ($1.rank, -$1.score, $1.page.address.count, $1.page.address) }
        var found = Found(leads: best.first?.rank == 0)
        for page in best.lazy.map(\.page).prefix(6) {
            guard let tab = open.first(where: { $0.address == page.address }) else { found.pages.append(page); continue }
            found.pages.append(Page(id: tab.id, title: tab.name, address: tab.address))
            found.tabs.insert(tab.id)
        }
        return found
    }
}
