import CryptoKit
import Foundation

/// The pages that Back and Forward lead to in each tab, as the engine wrote them down: one small file for each open tab, for the time while it
/// sleeps and until the next start. Private tabs never come here.
final class Pasts {
    private let folder: URL
    private let queue = DispatchQueue(label: "pasts", qos: .utility)
    /// What the files contain, so that only those that changed are written.
    private var written: [UUID: SHA256.Digest] = [:]

    init(_ folder: URL) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func file(_ id: UUID) -> URL { folder.appending(path: id.uuidString) }

    func read(_ id: UUID) -> Data? { queue.sync { try? Data(contentsOf: file(id)) } }

    /// Nothing for a tab that has only its start page.
    func keep(_ past: Data?, _ id: UUID) {
        queue.async { [self] in
            guard let past else { return delete(id) }
            // `hashValue` looks only at the beginning.
            let digest = SHA256.hash(data: past)
            guard written[id] != digest, (try? past.write(to: file(id), options: .atomic)) != nil else { return }
            written[id] = digest
        }
    }

    /// Returns when all of it is on the disk.
    func finish() { queue.sync {} }

    func remove(_ id: UUID) { queue.async { [self] in delete(id) } }

    /// `unwanted`: what the file contains and when it was written.
    func remove(where unwanted: @escaping (Data, Date) -> Bool) {
        queue.async { [self] in
            for id in all {
                guard let data = try? Data(contentsOf: file(id)), let date = try? file(id).resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { continue }
                if unwanted(data, date) { delete(id) }
            }
        }
    }

    func keepOnly(_ ids: [UUID]) {
        let ids = Set(ids)
        queue.async { [self] in all.filter { !ids.contains($0) }.forEach(delete) }
    }

    private var all: [UUID] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).compactMap(UUID.init) }

    private func delete(_ id: UUID) {
        written[id] = nil
        try? FileManager.default.removeItem(at: file(id))
    }
}
