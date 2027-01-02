import PhotosUI
import UIKit
import UniformTypeIdentifiers

/// Gets files for a website: from the photos, the camera or the Files app.
final class FileChooser: NSObject, UIDocumentPickerDelegate, PHPickerViewControllerDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate, UIAdaptivePresentationControllerDelegate {
    private let kind: SolenFiles, types: [UTType], name: String, inPlace: Bool
    private let show: (UIViewController) -> Void
    private var done: (([URL]) -> Void)?

    init(_ kind: SolenFiles, types: [String], name: String, inPlace: Bool, show: @escaping (UIViewController) -> Void, done: @escaping ([URL]) -> Void) {
        self.kind = kind
        self.types = types.compactMap { UTType($0) }
        self.name = name
        self.inPlace = inPlace
        self.show = show
        self.done = done
    }

    func start() {
        let photos = takes(.image), videos = takes(.movie)
        guard kind == .one || kind == .many, !inPlace, photos || videos else { return openFiles() }
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .alert)
        sheet.addAction(UIAlertAction(title: L("Photo Library"), style: .default) { [self] _ in openPhotos(photos, videos) })
        if UIImagePickerController.isSourceTypeAvailable(.camera) {
            sheet.addAction(UIAlertAction(title: L(!videos ? "Take Photo" : !photos ? "Record Video" : "Take Photo or Video"), style: .default) { [self] _ in openCamera(photos, videos) })
        }
        sheet.addAction(UIAlertAction(title: L("Choose Files"), style: .default) { [self] _ in openFiles() })
        sheet.addAction(UIAlertAction(title: L("Cancel"), style: .cancel) { [self] _ in finish([]) })
        show(sheet)
    }

    private func takes(_ wanted: UTType) -> Bool { types.isEmpty || types.contains { $0.conforms(to: wanted) } }

    private func finish(_ files: [URL]) {
        done?(files)
        done = nil
    }

    // MARK: Copies

    private static let folder = URL.temporaryDirectory.appending(path: "Uploads")

    /// A page can read its files for as long as it is open, so they go only with the next start. iOS puts copies into the inbox.
    static func removeOldFiles() {
        DispatchQueue.global(qos: .utility).async {
            let all = (try? FileManager.default.contentsOfDirectory(at: .temporaryDirectory, includingPropertiesForKeys: nil)) ?? []
            // The engine collects there what a page writes into a file until the page closes it.
            for one in all where [folder.lastPathComponent, "FileSystemAPISwap"].contains(one.lastPathComponent) || one.lastPathComponent.hasSuffix("-Inbox") { try? FileManager.default.removeItem(at: one) }
        }
    }

    /// Two files can have the same name.
    private static func place(_ name: String) -> URL? {
        let own = folder.appending(path: UUID().uuidString)
        guard (try? FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)) != nil else { return nil }
        return own.appending(path: name.replacingOccurrences(of: "/", with: ":"))
    }

    // MARK: Files

    private func openFiles() {
        let picker: UIDocumentPickerViewController
        switch kind {
        case .save:
            guard let file = Self.place(name.isEmpty ? L("Untitled") : name), FileManager.default.createFile(atPath: file.path, contents: nil) else { return finish([]) }
            picker = UIDocumentPickerViewController(forExporting: [file])
        case .folder: picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        default:
            picker = UIDocumentPickerViewController(forOpeningContentTypes: types.isEmpty ? [.item] : types, asCopy: !inPlace)
            picker.allowsMultipleSelection = kind == .many
        }
        picker.delegate = self
        show(picker)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        // Whoever keeps a file may come back to it at any time, so the access ends with the app.
        if inPlace || kind == .folder { urls.forEach { _ = $0.startAccessingSecurityScopedResource() } }
        // LiveContainer lets folders be chosen everywhere.
        finish(kind == .folder ? urls : urls.filter { !$0.hasDirectoryPath })
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish([]) }

    // MARK: Photos

    private func openPhotos(_ photos: Bool, _ videos: Bool) {
        var setup = PHPickerConfiguration()
        setup.filter = photos && videos ? .any(of: [.images, .videos]) : photos ? .images : .videos
        setup.selectionLimit = kind == .many ? 0 : 1
        // JPEG and H.264, which every website understands.
        setup.preferredAssetRepresentationMode = .compatible
        let picker = PHPickerViewController(configuration: setup)
        picker.delegate = self
        picker.presentationController?.delegate = self
        show(picker)
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) { finish([]) }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        var files = [URL?](repeating: nil, count: results.count)
        let all = DispatchGroup()
        for (index, provider) in results.map(\.itemProvider).enumerated() {
            guard let type = provider.registeredTypeIdentifiers.first(where: { UTType($0).map { $0.conforms(to: .image) || $0.conforms(to: .movie) } == true }) else { continue }
            all.enter()
            provider.loadFileRepresentation(forTypeIdentifier: type) { file, _ in
                // The file is gone after this block.
                let copy = file.flatMap { file in Self.place(file.lastPathComponent).flatMap { (try? FileManager.default.copyItem(at: file, to: $0)) == nil ? nil : $0 } }
                DispatchQueue.main.async { files[index] = copy; all.leave() }
            }
        }
        all.notify(queue: .main) { [self] in finish(files.compactMap { $0 }) }
    }

    // MARK: Camera

    private func openCamera(_ photos: Bool, _ videos: Bool) {
        let camera = UIImagePickerController()
        camera.sourceType = .camera
        camera.mediaTypes = (photos ? [UTType.image.identifier] : []) + (videos ? [UTType.movie.identifier] : [])
        camera.videoQuality = .typeHigh
        camera.delegate = self
        show(camera)
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true)
        finish([])
    }

    func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        picker.dismiss(animated: true)
        if let video = info[.mediaURL] as? URL { return finish([video]) }
        guard let photo = (info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.9), let file = Self.place("image.jpg"), (try? photo.write(to: file)) != nil else { return finish([]) }
        finish([file])
    }

    // MARK: Inside other apps

    /// iOS gives chosen files to the app that asked by its name. Inside LiveContainer the name of this app is not the one that iOS knows,
    /// and then the picker does nothing when a file is tapped.
    static func useRealName() {
        guard let name = ProcessInfo.processInfo.environment["SOLEN_APP_NAME"], name != Bundle.main.bundleIdentifier else { return }
        _ = UIDocumentPickerViewController.self  // Loads the class below.
        let setter = NSSelectorFromString("setHostIdentifier:")
        guard let method = NSClassFromString("DOCConfiguration").flatMap({ class_getInstanceMethod($0, setter) }) else { return }
        typealias Setter = @convention(c) (AnyObject, Selector, NSString?) -> Void
        let old = unsafeBitCast(method_getImplementation(method), to: Setter.self)
        let new: @convention(block) (AnyObject, NSString?) -> Void = { configuration, _ in old(configuration, setter, name as NSString) }
        method_setImplementation(method, imp_implementationWithBlock(new))
    }
}
