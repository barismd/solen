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
        if let address { model.open(address) } else if model.tabs.isEmpty { model.open("") }
    }

    func openAddress(_ address: String) { model.open(address) }

    func tab(_ opener: any SolenTab, didOpen tab: any SolenTab) {
        model.adopt(tab, after: opener)
    }

    func tabDidChange(_ tab: any SolenTab) { model.changed(tab) }
    func tabDidClose(_ tab: any SolenTab) { model.closed(tab) }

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
        ]
        guard let question = questions[name].map(L) else { return completion(false) }
        controller.ask(host, question, accept: L("Allow")) { [model] allowed, _ in
            model.setPermission(name, origin, tab.isPrivate, allowed ? .allowed : .denied)
            completion(allowed)
        }
    }

    func tabWantsFocus(_ tab: any SolenTab) { model.show(tab) }

    func tab(_ tab: any SolenTab, share items: [Any], completion: @escaping (Bool) -> Void) {
        controller.share(items, completion)
    }

    func tab(_ tab: any SolenTab, askPasswordFor host: String, completion: @escaping (String?, String?) -> Void) {
        controller.ask(host, L("This website needs a user name and password."), accept: L("Sign In"), fields: true) { accepted, texts in
            completion(accepted ? texts[0] : nil, accepted ? texts[1] : nil)
        }
    }

    func tab(_ tab: any SolenTab, menuForLink link: String?, image: String?) -> [UIMenuElement] {
        controller.menu(link: link, image: image, isPrivate: tab.isPrivate)
    }

    func downloadDidFinish(_ path: String) {
        controller.showNote(L("Downloaded") + ": " + (path as NSString).lastPathComponent)
    }
}
