import UIKit

func L(_ key: String) -> String {
    Bundle(for: SolenBrowser.self).localizedString(forKey: key, value: key, table: nil)
}

/// The engine creates one of these and tells it about its tabs.
@objc(SolenBrowser)
final class SolenBrowser: NSObject, SolenUI {
    private let model: Model
    private let controller: BrowserController

    init(engine: any SolenEngine) {
        model = Model(engine: engine)
        controller = BrowserController(model: model)
        super.init()
    }

    var rootViewController: UIViewController { controller }

    func start(withAddress address: String?) {
        model.restore()
        if let address { model.open(address) } else if model.tabs.isEmpty { model.open("") }
    }

    func openAddress(_ address: String) { model.open(address) }

    func tab(_ opener: any SolenTab, didOpenTab tab: any SolenTab) {
        model.adopt(tab, after: opener)
    }

    func tabDidChange(_ tab: any SolenTab) { model.changed(tab) }
    func tabDidClose(_ tab: any SolenTab) { model.closed(tab) }

    func tab(_ tab: any SolenTab, setFullscreen fullscreen: Bool) {
        controller.setFullscreen(fullscreen, for: tab)
    }

    func downloadDidFinish(_ path: String) {
        controller.showNote(L("Downloaded") + ": " + (path as NSString).lastPathComponent)
    }
}
