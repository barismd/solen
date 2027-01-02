import Photos
import UIKit
import UniformTypeIdentifiers

/// Pictures of pages as files: the bytes as they came from the website, not what is on screen.
struct Pictures {
    private let page: (any SolenTab)?
    private let tell: (String) -> Void
    init(_ page: (any SolenTab)?, _ tell: @escaping (String) -> Void) { self.page = page; self.tell = tell }

    func file(_ address: String, _ done: @escaping (URL) -> Void) {
        let failed = { tell(L("The picture could not be loaded.")) }
        if address.hasPrefix("data:") {
            guard let url = URL(string: address), let data = try? Data(contentsOf: url) else { return failed() }
            return finish(data, nil, address.dropFirst(5).prefix { $0 != ";" && $0 != "," }.description, done)
        }
        guard let url = URL(string: address) else { return failed() }
        guard page?.responds(to: #selector(SolenTab.loadPicture(_:completion:))) == true else {
            return URLSession.shared.dataTask(with: url) { data, answer, _ in DispatchQueue.main.async { if let data { finish(data, url, answer?.mimeType, done) } else { failed() } } }.resume()
        }
        page?.loadPicture?(address) { file, type in
            guard let file, let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return failed() }
            finish(data, url, type, done)
            try? FileManager.default.removeItem(at: file)
        }
    }

    private func finish(_ data: Data, _ url: URL?, _ type: String?, _ done: (URL) -> Void) {
        // An error page is no picture.
        let kind = type.flatMap { UTType(mimeType: $0) } ?? url.flatMap { UTType(filenameExtension: $0.pathExtension) }
        guard let kind, kind.conforms(to: .image) || kind.conforms(to: .svg) else { return tell(L("The picture could not be loaded.")) }
        let folder = URL.temporaryDirectory.appending(path: "Pictures"), last = url.map { $0.deletingPathExtension().lastPathComponent } ?? ""
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = last.isEmpty || last == "/" ? L("Picture") : String(last.prefix(80)), file = folder.appending(path: name).appendingPathExtension(for: kind)
        guard (try? data.write(to: file)) != nil else { return tell(L("The picture could not be loaded.")) }
        done(file)
    }

    func copy(_ address: String) {
        file(address) { file in
            guard let data = try? Data(contentsOf: file), let kind = UTType(filenameExtension: file.pathExtension) else { return }
            // Few apps can take the newer formats from the clipboard.
            if ![UTType.png, .jpeg, .gif].contains(kind), let image = UIImage(data: data)?.pngData() { UIPasteboard.general.setData(image, forPasteboardType: UTType.png.identifier) } else { UIPasteboard.general.setData(data, forPasteboardType: kind.identifier) }
        }
    }

    func toPhotos(_ address: String) {
        file(address) { file in
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
                guard status == .authorized || status == .limited else { return say("Solen is not allowed to add pictures to your photos. You can change that in the Settings app.") }
                PHPhotoLibrary.shared().performChanges { PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: file, options: nil) } completionHandler: { done, _ in say(done ? "Saved to Photos" : "Photos cannot keep this kind of picture. Save it to Files instead.") }
            }
        }
    }

    private func say(_ text: String) { DispatchQueue.main.async { tell(L(text)) } }
}
