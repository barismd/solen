import AVFoundation
import CoreLocation
import UIKit
import UserNotifications

func L(_ key: String) -> String {
    Bundle(for: SolenBrowser.self).localizedString(forKey: key, value: key, table: nil)
}

/// The engine creates one of these and tells it about its tabs.
@objc(SolenBrowser)
final class SolenBrowser: NSObject, SolenUI {
    let model: Model
    let controller: BrowserController
    private var chooser: FileChooser?

    init(engine: any SolenEngine) {
        model = Model(engine: engine)
        controller = BrowserController(model: model)
        super.init()
        Fonts.add()
        model.ui = self
        FileChooser.removeOldFiles()
        FileChooser.useRealName()
    }

    var rootViewController: UIViewController { controller }

    func start(withAddress address: String?) {
        let certificate = FastMode.needsCertificate ? address.flatMap(FastMode.certificate) : nil
        // Such a link never becomes a page: it would be saved, with whatever it carries.
        let ours = address?.hasPrefix("solen:") == true
        model.restore(opening: ours ? nil : address)
        if model.tabs.isEmpty { model.open("") }
        model.extensions.refresh()
        // The window has to be on screen before anything can appear over it.
        DispatchQueue.main.async { [controller] in
            if let certificate { controller.receive(certificate) } else { controller.greet(); if ours { controller.showNote(FastMode.needsCertificate ? FastMode.Problem.unreadable.text : FastMode.directNote) } }
        }
    }

    func openAddress(_ address: String) {
        if FastMode.needsCertificate, let certificate = FastMode.certificate(in: address) { controller.receive(certificate) } else if address.hasPrefix("solen:") { controller.showNote(FastMode.needsCertificate ? FastMode.Problem.unreadable.text : FastMode.directNote) } else { controller.uncover(); model.openLink(address) }
    }

    func tab(_ opener: any SolenTab, didOpen tab: any SolenTab) {
        model.adopt(tab, after: opener)
    }

    func tabDidChange(_ tab: any SolenTab) {
        controller.withdrawQuestions(of: tab)
        if !model.extensions.pageChanged(tab) { model.changed(tab) }
    }
    func tabDidClose(_ tab: any SolenTab) {
        controller.withdrawQuestions(of: tab, closed: true)
        if !model.extensions.pageClosed(tab) { model.closed(tab) }
    }

    func tab(_ tab: any SolenTab, setFullscreen fullscreen: Bool) {
        controller.setFullscreen(fullscreen, for: tab)
    }

    func permission(_ name: String, origin: String, private isPrivate: Bool) -> SolenPermission {
        // What iOS denies has to be explained, so the page's next request comes here again.
        let decided = model.permission(name, origin, isPrivate)
        guard decided == .allowed, Self.isDeniedByIOS(name) else { return decided }
        return explained.contains(name + " " + origin) ? .denied : .ask
    }

    /// Permissions that iOS denies to Solen itself, for all websites.
    static func isDeniedByIOS(_ name: String) -> Bool {
        switch name {
        case "camera": [.denied, .restricted].contains(AVCaptureDevice.authorizationStatus(for: .video))
        case "microphone": [.denied, .restricted].contains(AVCaptureDevice.authorizationStatus(for: .audio))
        case "geolocation": [.denied, .restricted].contains(CLLocationManager().authorizationStatus)
        default: false
        }
    }
    static func openSettings() { URL(string: UIApplication.openSettingsURLString).map { UIApplication.shared.open($0) } }
    /// Who was told about it since the start: permission and origin.
    private var explained = Set<String>()

    /// Who waits for the answer to the same question: permission, origin and page.
    private var waiting: [[String]: [(Bool) -> Void]] = [:]

    func tab(_ tab: any SolenTab, askPermission name: String, origin: String, completion: @escaping (Bool) -> Void) {
        let address = URL(string: origin), host = address?.host() ?? origin
        // An extension could name itself like a website.
        let asker = address?.scheme == "chrome-extension" ? model.extensions.find(host).map { "\($0.name) (\(L("Extension")))" } ?? host : host
        let questions = [
            "geolocation": "wants to use your location", "clipboard": "wants to read the clipboard", "notifications": "wants to send you notifications",
            "microphone": "wants to use the microphone", "camera": "wants to use the camera",
            "midi": "wants to use your MIDI instruments", "idle-detection": "wants to know when you are not using the device", "window-management": "wants to know your screens",
            "local-fonts": "wants to see the installed fonts", "storage-access": "wants to use its cookies inside another website. One of your extensions blocks that otherwise", "local-network": "wants to find and use devices on your local network",
        ]
        guard let question = questions[name].map(L) else { return completion(false) }
        // Private mode has no notifications. As in Chrome a page cannot tell that from somebody who says no.
        guard name != "notifications" || !tab.isPrivate else {
            return DispatchQueue.main.asyncAfter(deadline: .now() + .random(in: 1..<2)) { [model] in
                model.setPermission(name, origin, true, .denied)
                completion(false)
            }
        }
        // Pages of extensions are not among the tabs.
        let page = model.tab(of: tab) == nil ? nil : tab
        if Self.isDeniedByIOS(name) {
            guard explained.insert(name + " " + origin).inserted else { return completion(false) }
            controller.ask(asker, question + "\n\n" + L("iOS does not allow Solen to do this. You can change that in the Settings app."), accept: L("Open Settings"), refuse: L("Not Now"), of: page, withdrawn: { completion(false) }) { open, _ in
                completion(false)
                if open { Self.openSettings() }
            }
            return
        }
        // A page may ask again before there is an answer.
        let key = [name, origin, page.map { "\(ObjectIdentifier($0))" } ?? ""]
        waiting[key, default: []].append(completion)
        guard waiting[key]?.count == 1 else { return }
        let answer = { [weak self] (allowed: Bool) in self?.waiting.removeValue(forKey: key)?.forEach { $0(allowed) } ?? () }
        controller.ask(asker, question, accept: L("Allow"), of: page, withdrawn: { answer(false) }) { [model] allowed, _ in
            model.setPermission(name, origin, tab.isPrivate, allowed ? .allowed : .denied)
            answer(allowed)
        }
    }

    func tab(_ tab: any SolenTab, askForFile name: String, isFolder: Bool, change: Bool, origin: String, completion: @escaping (Bool) -> Void) {
        let question = switch (isFolder, change) {
        case (false, false): "wants to read the file “%@”"
        case (false, true): "wants to change the file “%@”"
        case (true, false): "wants to read all files in the folder “%@”"
        case (true, true): "wants to change all files in the folder “%@”"
        }
        controller.ask(URL(string: origin)?.host() ?? origin, String(format: L(question), name), accept: L("Allow"), of: tab, withdrawn: { completion(false) }) { allowed, _ in completion(allowed) }
    }

    // MARK: Installed websites

    func isAppInstalled(_ id: String, origin: String) -> Bool {
        model.apps.contains { app in id.isEmpty ? app.start.hasPrefix(origin + "/") : app.id == id }
    }

    func tab(_ tab: any SolenTab, didFindApp description: [String: Any]) {
        guard !tab.isPrivate, let app = model.apps.first(where: { $0.id == description["id"] as? String }), model.found(app, description) else { return }
        controller.offerUpdate(of: app, in: tab)
    }

    func tab(_ tab: any SolenTab, askToInstall completion: @escaping (Bool) -> Void) {
        guard !tab.isPrivate, let tab = model.tab(of: tab) else { return completion(false) }
        controller.addToHomeScreen(tab, completion)
    }

    func setBadge(_ number: NSNumber?, forAddress address: String) { model.setBadge(number?.intValue, for: address) }

    func tabWantsFocus(_ tab: any SolenTab) { model.show(tab) }
    func tabWants(toPrint tab: any SolenTab) { if let tab = model.tab(of: tab) { controller.pageWantsToPrint(tab) } }
    func holdOrientations(_ orientations: UIInterfaceOrientationMask) { controller.orientations = orientations }

    func choose(_ kind: SolenFiles, types: [String], name: String, inPlace: Bool, completion: @escaping ([URL]) -> Void) {
        guard chooser == nil else { return completion([]) }
        chooser = FileChooser(kind, types: types, name: name, inPlace: inPlace, show: { [controller] in controller.presentOnTop($0) }) { [self] files in
            chooser = nil
            completion(files)
        }
        chooser?.start()
    }

    func tab(_ tab: any SolenTab, share items: [Any], completion: @escaping (Bool) -> Void) {
        controller.share(items, completion)
    }

    func tab(_ tab: any SolenTab, askPasswordFor host: String, completion: @escaping (String?, String?) -> Void) {
        controller.ask(host, L("This website needs a user name and password."), accept: L("Sign In"), fields: true) { accepted, texts in
            completion(accepted ? texts[0] : nil, accepted ? texts[1] : nil)
        }
    }

    func tab(_ tab: any SolenTab, passkey kind: String, options: String, completion: @escaping (String?) -> Void) {
        controller.passkey(kind, options, of: tab, completion)
    }

    func tab(_ tab: any SolenTab, menuForLink link: String?, image: String?) -> [UIMenuElement] {
        controller.menu(link: link, image: image, of: model.tab(of: tab), isPrivate: tab.isPrivate) + (model.tab(of: tab).map { controller.extensionMenu(link: link, image: image, tab: $0) } ?? [])
    }

    func tab(_ tab: any SolenTab, menuForText text: String, isEditable: Bool) -> [UIMenuElement] {
        controller.menu(text: text, isEditable: isEditable, of: model.tab(of: tab), isPrivate: tab.isPrivate)
    }

    func tab(_ tab: any SolenTab, didFindMatch match: Int, of count: Int) { controller.found(match, of: count, on: tab) }

    func tab(_ tab: any SolenTab, barShown part: CGFloat) { controller.barMoved(part, on: tab) }

    func downloadDidChange(_ download: [String: Any]) {
        guard let transfer = Transfer(download) else { return }
        controller.downloaded = true
        model.changed(transfer)
        model.extensions.transferred(download)
    }

    func downloadDidFinish(_ path: String) {
        controller.downloaded = true
        model.extensions.downloaded(path) { [controller] path in
            let name = (path as NSString).lastPathComponent
            guard UIApplication.shared.applicationState != .background else { return Self.tellDownloaded(name) }
            if !controller.showDocument(path) { controller.showNote(L("Downloaded") + ": " + name) }
        }
    }

    /// Solen is behind another app or the screen is locked. Quiet notifications need no question.
    private static func tellDownloaded(_ name: String) {
        let center = UNUserNotificationCenter.current(), content = UNMutableNotificationContent()
        content.title = L("Downloaded")
        content.body = name
        center.requestAuthorization(options: [.alert, .provisional]) { _, _ in center.add(UNNotificationRequest(identifier: "download " + name, content: content, trigger: nil)) }
    }

    @objc(extensionCall:arguments:from:tab:userGesture:completion:)
    func extensionCall(_ name: String, arguments: String, from extensionId: String, tab tabId: Int, userGesture: Bool, completion: @escaping (String?, String?) -> Void) {
        model.extensions.call(Call(name, arguments, from: extensionId, tab: tabId, gesture: userGesture, completion))
    }

    func extensionsDidChange() { model.extensions.refresh() }

    @objc(didShowNotification:origin:title:text:persistent:)
    func didShowNotification(_ id: String, origin: String, title: String, text: String, persistent: Bool) {
        model.add(Notice(id: id, origin: origin, title: title, text: text, persistent: persistent))
    }
    @objc(didEndNotification:byUser:)
    func didEndNotification(_ id: String, byUser: Bool) { model.endNotice(id, seen: byUser) }
}
