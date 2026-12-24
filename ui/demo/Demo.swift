import UIKit

/// The interface without Chromium, for simulators: every tab is a WebKitTab. Environment: SCENE and LANDSCAPE.
final class DemoEngine: NSObject, SolenEngine {
    weak var ui: (any SolenUI)?
    var version: Int { kSolenUIVersion }
    var engineVersion: String { "Demo" }
    func openTab(_ address: String, private isPrivate: Bool) -> any SolenTab {
        WebKitTab(address: address, isPrivate: isPrivate, ui: ui!)
    }
    func clearBrowsingData(_ completion: @escaping () -> Void) { completion() }
}

@main
final class Demo: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let setup = UISceneConfiguration(name: nil, sessionRole: session.role)
        setup.delegateClass = DemoScene.self
        return setup
    }
}

final class DemoScene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private let engine = DemoEngine()
    private var browser: SolenBrowser!

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let environment = ProcessInfo.processInfo.environment
        let folder = URL.applicationSupportDirectory.appending(path: "SolenUI")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let sites = [("Wikipedia", "https://en.wikipedia.org/wiki/Blink_(browser_engine)"), ("GitHub", "https://github.com/"), ("MDN Web Docs", "https://developer.mozilla.org/"),
                     ("BBC", "https://www.bbc.com/"), ("OpenStreetMap", "https://www.openstreetmap.org/"), ("Hacker News", "https://news.ycombinator.com/")]
        let pages = sites.map { Page(title: $0.0, address: $0.1) }
        for name in ["bookmarks", "history"] { try? JSONEncoder().encode(pages).write(to: folder.appending(path: name + ".json")) }
        try? JSONEncoder().encode([Page]()).write(to: folder.appending(path: "session.json"))

        browser = SolenBrowser(engine: engine)
        engine.ui = browser
        let window = UIWindow(windowScene: scene)
        window.rootViewController = browser.rootViewController
        window.makeKeyAndVisible()
        self.window = window
        if environment["LANDSCAPE"] == "1" { scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) }

        let model = browser.model, controller = browser.controller
        switch environment["SCENE"] ?? "start" {
        case "start": browser.start(withAddress: nil)
        case "private": browser.start(withAddress: nil); model.open("", isPrivate: true)
        case "edit":
            browser.start(withAddress: nil)
            after(2) { controller.addressBar.beginEditing(); controller.addressBar.type("git") }
        default:
            for site in sites.prefix(3).reversed() { model.open(site.1, always: true) }
        }
        switch environment["SCENE"] {
        case "tabs":
            // Each page needs to be on screen once to have a picture.
            for (index, tab) in model.tabs.enumerated() { after(Double(index) * 5 + 4) { model.select(tab) } }
            after(20) { controller.showTabs() }
        case "bookmarks": after(6) { controller.showPanel(.bookmarks) }
        case "settings": after(6) { controller.showPanel(.settings) }
        default: break
        }
    }

    private func after(_ seconds: Double, _ action: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: action) }
}
