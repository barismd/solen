import UIKit

/// What the user is asked before an extension gets its powers.
struct Question {
    let title, accept: String
    var image: UIImage?
    var icon: URL?
    let powers: Powers
}

/// Installing: from the Chrome Web Store, from a file, and newer versions once a day.
extension Extensions {
    static let storeAddress = "https://chromewebstore.google.com/"
    private static let service = "https://clients2.google.com/service/update2/crx?acceptformat=crx3&prodversion="

    private func isId(_ id: String) -> Bool { id.count == 32 && id.allSatisfy { ("a"..."p").contains($0) } }

    /// The store asks its visitors to change to Chrome and names Chrome on its buttons. Here extensions go to Solen.
    func dressStore(_ tab: Tab) {
        guard possible, !tab.isPrivate, tab.address.hasPrefix(Self.storeAddress) else { return }
        Task { _ = await tab.run(Self.dress) }
    }

    private static let dress = """
    (() => {
      if (globalThis.solenDressed || !document.documentElement) return true;
      globalThis.solenDressed = true;
      const words = [[/Chrome['’]a\\b/g, 'Solen’e'], [/Chrome['’]dan\\b/g, 'Solen’den'], [/\\b(Google )?Chrome\\b/g, 'Solen']];
      const change = () => {
        // The button for getting Chrome, with all that is said around it.
        for (const button of document.querySelectorAll('[jsname="oGfC5c"]')) {
          let part = button;
          while (part.parentElement && !part.parentElement.matches('main, body') && !part.parentElement.querySelector('h1, [jsname="wQO0od"]')) part = part.parentElement;
          if (part.style.display !== 'none') part.style.setProperty('display', 'none', 'important');
        }
        for (const button of document.querySelectorAll('[jsname="wQO0od"]')) {
          const texts = document.createTreeWalker(button, NodeFilter.SHOW_TEXT);
          for (let text; (text = texts.nextNode());) {
            const now = words.reduce((old, [from, to]) => old.replace(from, to), text.data);
            if (now !== text.data) text.data = now;
          }
        }
      };
      change();
      new MutationObserver(change).observe(document.documentElement, { childList: true, subtree: true, characterData: true });
      return true;
    })()
    """

    // MARK: chrome.webstorePrivate

    /// The engine lets only the store's pages in here; the shown address is checked once more.
    func store(_ call: Call) {
        guard call.id.isEmpty, let tab = model.tabs(private: false).first(where: { $0.number == call.tab }), let url = URL(string: tab.address), url.scheme == "https",
              url.host() == "chromewebstore.google.com" || (url.host() == "chrome.google.com" && url.path().hasPrefix("/webstore")) else { return call.fail("Only for the Chrome Web Store.") }
        switch call.name {
        case "beginInstallWithManifest3": begin(call)
        case "completeInstall": complete(call)
        case "getExtensionStatus":
            let known = call.text(0).flatMap(find)
            call.answer(known.map { $0.enabled ? "enabled" : "disabled" } ?? "installable")
        case "getFullChromeVersion": call.answer(["version_number": model.engine.engineVersion])
        case "getBrowserLogin": call.answer(["login": ""])
        case "getStoreLogin", "getReferrerChain": call.answer("")
        case "getWebGLStatus": call.answer("webgl_allowed")
        case "getMV2DeprecationStatus": call.answer("inactive")
        case "getIsLauncherEnabled", "isInIncognitoMode", "isPendingCustodianApproval": call.answer(false)
        case "shouldShowEnterprisePromotionBanner": call.answer("PROMOTION_TYPE_UNSPECIFIED")
        case "setStoreLogin", "enableAppLauncher", "logEnterprisePromoShown", "onEnterprisePromoClick": call.answer()
        default: call.unknown()
        }
    }

    private func begin(_ call: Call) {
        let details = call.object(0), manifest = Json.object(details["manifest"] as? String)
        guard let id = details["id"] as? String, isId(id) else { return call.answer("invalid_id") }
        guard let name = details["localizedName"] as? String ?? manifest["name"] as? String else { return call.answer("manifest_error") }
        guard !installing.contains(id) else { return call.answer("install_in_progress") }
        guard let screen else { return call.answer("unknown_error") }
        let icon = (details["iconUrl"] as? String).flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil }
        let powers = Powers(manifest)
        screen.askInstall(Question(title: String(format: L("Add “%@”?"), name), accept: L("Add Extension"), icon: icon, powers: powers)) { [weak self] yes in
            if yes { self?.approved[id] = powers }
            call.answer(yes ? "" : "user_cancelled")
        }
    }

    private func complete(_ call: Call) {
        guard let id = call.text(0), let powers = approved.removeValue(forKey: id) else { return call.fail("No approved extension with this id. Use beginInstallWithManifest3 first.") }
        screen?.showNote(L("Adding the extension…"))
        fetch(id) { [weak self] file, error in
            guard let self, let file else { return call.fail(error ?? "Download failed.") }
            // The page said what the extension may do; the file has the last word.
            guard let wanted = Powers(of: file), powers.covers(wanted) else {
                try? FileManager.default.removeItem(at: file)
                return call.fail("The manifest of the file asks for more than the store showed.")
            }
            install(file, id: id) { error in error.map(call.fail) ?? call.answer() }
        }
    }

    // MARK: Files

    private func fetch(_ id: String, _ done: @escaping (URL?, String?) -> Void) {
        guard let url = URL(string: Self.service + model.engine.engineVersion + "&response=redirect&x=id%3D\(id)%26uc") else { return done(nil, nil) }
        session.downloadTask(with: url) { temporary, response, error in
            // The file is gone after this block.
            let kept = URL.temporaryDirectory.appending(path: UUID().uuidString + ".crx")
            let found = (response as? HTTPURLResponse)?.statusCode == 200 && temporary.map { (try? FileManager.default.moveItem(at: $0, to: kept)) != nil } == true
            DispatchQueue.main.async { found ? done(kept, nil) : done(nil, error?.localizedDescription ?? "The Chrome Web Store has no file of this extension.") }
        }.resume()
    }

    /// Hands the file to the engine, which checks its signature and id, and removes it.
    private func install(_ file: URL, id: String?, quiet: Bool = false, _ done: @escaping (String?) -> Void = { _ in }) {
        if let id { installing.insert(id) }
        model.engine.installExtension?(file.path, expectedId: id) { [weak self] installed, error in
            DispatchQueue.main.async {
                try? FileManager.default.removeItem(at: file)
                if let id { self?.installing.remove(id) }
                done(installed == nil ? error ?? "The extension could not be added." : nil)
                self?.refresh()
                guard !quiet else { return }
                if let one = installed.flatMap({ self?.find($0) }) { self?.screen?.showNote(String(format: L("“%@” was added"), one.name)) }
                if installed == nil { self?.screen?.showNote(L("The extension could not be added.") + (error.map { "\n" + $0 } ?? "")) }
            }
        }
    }

    /// A .crx, a .zip or a folder that the user chose.
    func install(from chosen: URL) {
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString + (chosen.hasDirectoryPath ? "" : "." + chosen.pathExtension), directoryHint: chosen.hasDirectoryPath ? .isDirectory : .notDirectory)
        guard (try? FileManager.default.copyItem(at: chosen, to: file)) != nil else { screen?.showNote(L("The extension could not be added.")); return }
        let package = Package(file), manifest = package.manifest
        guard let name = manifest["name"] as? String else {
            try? FileManager.default.removeItem(at: file)
            screen?.showNote(L("This file is not an extension."))
            return
        }
        let image = Extension.best(manifest["icons"]).flatMap(package.file).flatMap(UIImage.init(data:))
        screen?.askInstall(Question(title: String(format: L("Add “%@”?"), package.localized(name)), accept: L("Add Extension"), image: image, powers: Powers(manifest))) { [weak self] yes in
            if yes { self?.install(file, id: nil) } else { try? FileManager.default.removeItem(at: file) }
        }
    }

    func setEnabled(_ one: Extension, _ enabled: Bool) { model.engine.setExtension?(one.id, enabled: enabled); refresh() }

    func setUserScripts(_ one: Extension, _ allowed: Bool) { model.engine.setExtension?(one.id, userScripts: allowed); refresh() }

    /// The engine starts it anew.
    func setPrivate(_ one: Extension, _ allowed: Bool) { model.engine.setExtension?(one.id, private: allowed); refresh() }

    func remove(_ one: Extension) {
        model.engine.removeExtension?(one.id)
        model.removeNotices { $0.own != nil && $0.origin == one.id }
        forget(one.id)
        refresh()
    }

    // MARK: Newer versions

    /// Asks the store once a day.
    func update() {
        let last = UserDefaults.standard.double(forKey: "extensionsChecked"), now = Date.now.timeIntervalSince1970
        let mine = list.filter { $0.fromStore && isId($0.id) }
        guard !checking, !mine.isEmpty, now - last > 86400 || last > now else { return }
        let wanted = mine.map { "&x=id%3D\($0.id)%26v%3D\($0.version)%26uc" }.joined()
        guard let url = URL(string: Self.service + model.engine.engineVersion + "&response=updatecheck" + wanted) else { return }
        checking = true
        session.dataTask(with: url) { [weak self] data, response, _ in
            let versions = (response as? HTTPURLResponse)?.statusCode == 200 ? data.map(Versions.read) : nil
            DispatchQueue.main.async {
                guard let self else { return }
                self.checking = false
                guard let versions else { return }
                UserDefaults.standard.set(now, forKey: "extensionsChecked")
                for one in mine { if let new = versions[one.id], new.compare(one.version, options: .numeric) == .orderedDescending { self.load(one) } }
            }
        }.resume()
    }

    private func load(_ one: Extension) {
        guard !installing.contains(one.id) else { return }
        fetch(one.id) { [weak self] file, _ in
            guard let self, let file, let wanted = Powers(of: file) else { return }
            if Powers(one.manifest).covers(wanted) { install(file, id: one.id, quiet: true) } else { waiting[one.id] = file }
        }
    }

    /// A newer version wants more: the user decides.
    func review(_ one: Extension) {
        guard let file = waiting[one.id], let powers = Powers(of: file) else { return }
        screen?.askInstall(Question(title: String(format: L("%@ wants to do more"), one.name), accept: L("Update"), image: one.icon, powers: powers)) { [weak self] yes in
            guard yes, let self, waiting.removeValue(forKey: one.id) != nil else { return }
            install(file, id: one.id)
        }
    }
}

/// The store's answer to an update check: XML with an <updatecheck version="…"> in each <app appid="…">.
private final class Versions: NSObject, XMLParserDelegate {
    private var found: [String: String] = [:]
    private var app = ""

    static func read(_ data: Data) -> [String: String] {
        let reader = Versions(), parser = XMLParser(data: data)
        parser.delegate = reader
        parser.parse()
        return reader.found
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        if name == "app" { app = attributes["appid"] ?? "" }
        if name == "updatecheck", attributes["status"] == "ok" { found[app] = attributes["version"] }
    }
}
