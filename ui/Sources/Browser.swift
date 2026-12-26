import UIKit

func L(_ key: String) -> String {
    Bundle(for: SolenBrowser.self).localizedString(forKey: key, value: key, table: nil)
}

/// The engine creates one of these and tells it about its tabs.
@objc(SolenBrowser)
final class SolenBrowser: NSObject, SolenUI {
    let model: Model
    let controller: BrowserController

    init(engine: any SolenEngine) {
        model = Model(engine: engine)
        controller = BrowserController(model: model)
        super.init()
        model.ui = self
    }

    var rootViewController: UIViewController { controller }

    func start(withAddress address: String?) {
        model.restore()
        let certificate = address.flatMap(FastMode.certificate)
        // Such a link never becomes a page: it would be saved, with whatever it carries.
        let ours = address?.hasPrefix("solen:") == true
        if let address, !ours { model.open(address) } else if model.tabs.isEmpty { model.open("") }
        model.extensions.refresh()
        // The window has to be on screen before anything can appear over it.
        DispatchQueue.main.async { [controller] in
            if let certificate { controller.receive(certificate) } else { controller.greet(); if ours { controller.showNote(FastMode.Problem.unreadable.text) } }
        }
    }

    func openAddress(_ address: String) {
        if let certificate = FastMode.certificate(in: address) { controller.receive(certificate) } else if address.hasPrefix("solen:") { controller.showNote(FastMode.Problem.unreadable.text) } else { model.open(address) }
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
        model.permission(name, origin, isPrivate)
    }

    func tab(_ tab: any SolenTab, askPermission name: String, origin: String, completion: @escaping (Bool) -> Void) {
        let host = URL(string: origin)?.host() ?? origin
        let questions = [
            "geolocation": "wants to use your location", "clipboard": "wants to read the clipboard", "notifications": "wants to send you notifications",
            "microphone": "wants to use the microphone", "camera": "wants to use the camera",
            "midi": "wants to use your MIDI instruments", "idle-detection": "wants to know when you are not using the device", "window-management": "wants to know your screens",
            "local-fonts": "wants to see the installed fonts", "storage-access": "wants to use its data inside another website", "local-network": "wants to find and use devices on your local network",
        ]
        guard let question = questions[name].map(L) else { return completion(false) }
        // Pages of extensions are not among the tabs.
        let page = model.tab(of: tab) == nil ? nil : tab
        controller.ask(host, question, accept: L("Allow"), of: page, withdrawn: { completion(false) }) { [model] allowed, _ in
            model.setPermission(name, origin, tab.isPrivate, allowed ? .allowed : .denied)
            completion(allowed)
        }
    }

    func tabWantsFocus(_ tab: any SolenTab) { model.show(tab) }
    func holdOrientations(_ orientations: UIInterfaceOrientationMask) { controller.orientations = orientations }

    func tab(_ tab: any SolenTab, share items: [Any], completion: @escaping (Bool) -> Void) {
        controller.share(items, completion)
    }

    func tab(_ tab: any SolenTab, askPasswordFor host: String, completion: @escaping (String?, String?) -> Void) {
        controller.ask(host, L("This website needs a user name and password."), accept: L("Sign In"), fields: true) { accepted, texts in
            completion(accepted ? texts[0] : nil, accepted ? texts[1] : nil)
        }
    }

    func tab(_ tab: any SolenTab, menuForLink link: String?, image: String?) -> [UIMenuElement] {
        controller.menu(link: link, image: image, isPrivate: tab.isPrivate) + (model.tab(of: tab).map { controller.extensionMenu(link: link, image: image, tab: $0) } ?? [])
    }

    func tab(_ tab: any SolenTab, didFindMatch match: Int, of count: Int) { controller.found(match, of: count, on: tab) }

    func downloadDidChange(_ download: [String: Any]) {
        guard let transfer = Transfer(download) else { return }
        controller.downloaded = true
        model.changed(transfer)
    }

    func downloadDidFinish(_ path: String) {
        controller.downloaded = true
        if !controller.showDocument(path) { controller.showNote(L("Downloaded") + ": " + (path as NSString).lastPathComponent) }
        model.extensions.downloaded(path)
    }

    @objc(extensionCall:arguments:from:tab:userGesture:completion:)
    func extensionCall(_ name: String, arguments: String, from extensionId: String, tab tabId: Int, userGesture: Bool, completion: @escaping (String?, String?) -> Void) {
        model.extensions.call(Call(name, arguments, from: extensionId, tab: tabId, gesture: userGesture, completion))
    }

    func extensionsDidChange() { model.extensions.refresh() }
}
