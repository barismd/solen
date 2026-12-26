import NaturalLanguage
import SwiftUI
import Translation
import UIKit

// What the interface does with the content of a page. An engine without these functions simply does not offer them.

extension Tab {
    var canRunScripts: Bool { page?.responds(to: #selector(SolenTab.runScript(_:completion:))) == true }
    var canPrint: Bool { page?.responds(to: #selector(SolenTab.attachDebugger(_:))) == true }

    /// The value of the script's last expression. The page's own scripts do not notice it.
    @MainActor func run(_ script: String) async -> Any? {
        guard canRunScripts, let page else { return nil }
        let text = await withCheckedContinuation { done in page.runScript?(script) { done.resume(returning: $0) } }
        return try? JSONSerialization.jsonObject(with: Data(text.utf8), options: .fragmentsAllowed)
    }

    // MARK: Size

    static let zooms = [0.5, 0.67, 0.75, 0.8, 0.9, 1, 1.1, 1.25, 1.5, 1.75, 2, 2.5, 3]
    private static var zoomOfHost: [String: Double] {
        get { UserDefaults.standard.dictionary(forKey: "zoom") as? [String: Double] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "zoom") }
    }
    /// Nil if the engine cannot do it.
    var zoom: Double? { page?.zoom }

    func setZoom(_ zoom: Double) {
        // Swift cannot set an optional property of a protocol.
        guard page?.zoom != nil, let object = page as? NSObject else { return }
        object.setValue(zoom, forKey: "zoom")
        if !isPrivate { Self.zoomOfHost[host] = abs(zoom - 1) < 0.01 ? nil : zoom }
    }
    func changeZoom(by steps: Int) {
        guard let zoom else { return }
        let now = Self.zooms.indices.min { abs(Self.zooms[$0] - zoom) < abs(Self.zooms[$1] - zoom) } ?? 5
        setZoom(Self.zooms[min(max(now + steps, 0), Self.zooms.count - 1)])
    }
    /// Chromium remembers sizes only until it ends, WebKit has one for the whole tab.
    func restoreZoom() {
        guard let page, let zoom, !address.isEmpty, zoomed?.page != ObjectIdentifier(page) || zoomed?.host != host else { return }
        zoomed = (ObjectIdentifier(page), host)
        guard let wanted = (isPrivate ? nil : Self.zoomOfHost[host]) ?? (webKit ? 1 : nil), abs(zoom - wanted) > 0.01 else { return }
        (page as? NSObject)?.setValue(wanted, forKey: "zoom")
    }
    static func forgetZooms() { zoomOfHost = [:] }

    // MARK: Reader

    /// Shows only the article, or the page again. False if there is no article.
    @MainActor func toggleReader() async -> Bool { await run(Self.reader) as? Bool ?? false }

    private static let reader = """
    (() => {
      const old = document.querySelector('solen-reader');
      if (old) { document.documentElement.style.overflow = old.overflow || ''; old.remove(); return true; }
      const size = e => [...e.querySelectorAll('p, pre, blockquote, li')].reduce((n, p) => n + (p.closest('nav, aside, footer, form') ? 0 : p.innerText.trim().length), 0);
      const scores = new Map();
      for (const p of document.querySelectorAll('p, pre')) {
        const length = p.innerText.trim().length;
        if (length < 40 || p.closest('nav, aside, footer, form, [hidden]')) continue;
        for (let e = p.parentElement, part = 1; e && part > 0.2; e = e.parentElement, part /= 2) scores.set(e, (scores.get(e) || 0) + length * part);
      }
      let best = [...scores].sort((a, b) => b[1] - a[1])[0]?.[0];
      const whole = best?.closest('article, [role=article], main, [role=main]');
      if (whole && whole !== document.body && size(whole) < 3 * size(best)) best = whole;
      if (!best || size(best) < 400) return false;
      const keep = new Set(['A', 'P', 'H1', 'H2', 'H3', 'H4', 'H5', 'H6', 'UL', 'OL', 'LI', 'IMG', 'PICTURE', 'FIGURE', 'FIGCAPTION', 'BLOCKQUOTE', 'PRE', 'CODE', 'EM', 'STRONG', 'B', 'I', 'BR', 'HR', 'TABLE', 'THEAD', 'TBODY', 'TR', 'TD', 'TH', 'SUP', 'SUB', 'DL', 'DT', 'DD', 'MARK', 'S', 'U', 'SMALL', 'Q', 'TIME']);
      const copy = (from, to) => {
        for (const n of from.childNodes) {
          if (n.nodeType === 3) { to.append(n.data); continue; }
          if (n.nodeType !== 1 || n.matches('script, style, nav, aside, footer, form, button, input, select, textarea, noscript, iframe, svg, [hidden], [aria-hidden=true]:not(img)')) continue;
          const style = getComputedStyle(n);
          if (style.display === 'none' || style.visibility === 'hidden') continue;
          if (n.tagName === 'IMG') {
            const source = n.currentSrc || n.src || n.dataset.src;
            if (!source || (n.complete && n.naturalWidth < 100 && n.naturalWidth > 0)) continue;
            const image = document.createElement('img'); image.src = source; image.alt = n.alt; to.append(image); continue;
          }
          if (!keep.has(n.tagName) || n.tagName === 'PICTURE') { copy(n, to); if (style.display === 'block') to.append(document.createElement('br')); continue; }
          const e = document.createElement(n.tagName);
          if (n.tagName === 'A' && n.href) e.href = n.href;
          for (const name of ['colspan', 'rowspan']) if (n.hasAttribute(name)) e.setAttribute(name, n.getAttribute(name));
          copy(n, e); if (e.childNodes.length || n.tagName === 'BR' || n.tagName === 'HR') to.append(e);
        }
      };
      const host = document.createElement('solen-reader'), root = host.attachShadow({ mode: 'closed' }), sheet = new CSSStyleSheet();
      sheet.replaceSync(`:host { all: initial; position: fixed; inset: 0; z-index: 2147483647; overflow: auto; -webkit-overflow-scrolling: touch; background: #fbf8f1; color: #23211d; color-scheme: light dark; }
        main { max-width: 42rem; margin: 0 auto; padding: 5rem 1.4rem 9rem; font: 1.18rem/1.65 ui-serif, 'New York', Georgia, serif; overflow-wrap: break-word; }
        h1, h2, h3, h4 { font-family: -apple-system, system-ui, sans-serif; line-height: 1.25; margin: 2em 0 .6em; } h1.title { font-size: 2rem; margin: 0 0 .3em; }
        .site { font: 500 .9rem -apple-system, system-ui, sans-serif; opacity: .6; margin-bottom: 2.2rem; }
        img { display: block; max-width: 100%; height: auto; margin: 1.6rem auto; border-radius: 10px; } a { color: #17637a; }
        pre, code { font: .92em ui-monospace, monospace; } pre { overflow: auto; padding: 1rem; border-radius: 10px; background: #8881; }
        blockquote { margin: 1.4rem 0; padding-left: 1.1rem; border-left: 3px solid #8886; } figcaption { font-size: .85em; opacity: .7; text-align: center; }
        table { display: block; overflow: auto; border-collapse: collapse; } td, th { border: 1px solid #8884; padding: .4em .6em; } br + br + br { display: none; }
        @media (prefers-color-scheme: dark) { :host { background: #14181c; color: #dcdad4; } a { color: #7cc4d6; } }`);
      root.adoptedStyleSheets = [sheet];
      const main = document.createElement('main'), title = document.createElement('h1'), site = document.createElement('div');
      title.className = 'title'; const heading = best.querySelector('h1') || document.querySelector('h1'), long = document.querySelector('meta[property="og:title"]')?.content || document.title;
      title.textContent = heading?.innerText.trim() || long;
      site.className = 'site'; site.textContent = location.host.replace(/^www\\./, '');
      main.append(title, site); copy(best, main);
      for (const h of main.querySelectorAll('h1:not(.title), h2')) if (h.textContent.trim() === title.textContent.trim()) h.remove();
      root.append(main); host.overflow = document.documentElement.style.overflow; document.documentElement.style.overflow = 'hidden';
      document.documentElement.append(host); return true;
    })()
    """

    // MARK: Saving

    /// The page as it is now, with its pictures, as one file that opens without the internet.
    @MainActor func saved(with known: Debugger?) async -> URL? {
        guard !printing, let page, let debugger = known ?? Debugger(page) else { return nil }
        printing = true
        defer { printing = false; if known == nil { debugger.end() } }
        guard let text = await debugger.send("Page.captureSnapshot", ["format": "mhtml"], within: 60)?["data"] as? String else { return nil }
        let title = name.components(separatedBy: CharacterSet(charactersIn: "/\\:?*\"<>|").union(.controlCharacters)).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        let file = DownloadFolder.file((title.isEmpty ? "Solen" : String(title.prefix(60))) + ".mhtml")
        do { try Data(text.utf8).write(to: file, options: .atomic) } catch { return nil }
        return file
    }

    // MARK: Paper

    /// The whole page as a PDF file made of pictures; the engine itself has no printing on iOS.
    /// `known`: a page has only one debugger, so one that an extension uses serves here too.
    @MainActor func pdf(with known: Debugger?) async -> Data? {
        guard !printing, let page, let debugger = known ?? Debugger(page) else { return nil }
        printing = true
        defer { printing = false; if known == nil { debugger.end() } }
        guard let sizes = await debugger.send("Page.getLayoutMetrics", within: 20),
              let content = (sizes["cssContentSize"] ?? sizes["contentSize"]) as? [String: Any],
              let width = content["width"] as? Double, let height = content["height"] as? Double, width > 0, height > 0 else { return nil }
        let paper = CGRect(x: 0, y: 0, width: 595, height: 842), margin = 28.0
        let area = paper.insetBy(dx: margin, dy: margin), step = width * area.height / area.width
        // Kept as JPEG: hundreds of open pictures would not fit into memory.
        var images: [(Data, Double)] = []
        for index in 0..<Int((height / step).rounded(.up)) {
            let top = Double(index) * step, part = min(step, height - top)
            guard part > 2 else { break }
            let answer = await debugger.send("Page.captureScreenshot", ["format": "jpeg", "quality": 82, "captureBeyondViewport": true, "clip": ["x": 0, "y": top, "width": width, "height": part, "scale": 1]], within: 20)
            // Better nothing than a page that ends too early without a word.
            guard let text = answer?["data"] as? String, let data = Data(base64Encoded: text) else { return nil }
            images.append((data, part / step))
        }
        guard !images.isEmpty else { return nil }
        return UIGraphicsPDFRenderer(bounds: paper).pdfData { context in
            for (data, part) in images {
                context.beginPage()
                autoreleasepool { UIImage(data: data)?.draw(in: CGRect(x: area.minX, y: area.minY, width: area.width, height: area.height * part)) }
            }
        }
    }
}

/// Speaks Chromium's DevTools protocol with one page. For the main thread, like all of the engine's interface.
final class Debugger {
    private let page: any SolenTab
    /// High, because the developer tools send numbers of their own through `post`.
    private var last = 1 << 30
    private var waiting: [Int: CheckedContinuation<[String: Any]?, Never>] = [:]
    /// Everything that is not an answer: method and parameters. Nil says that the page is gone.
    var onEvent: ((String, [String: Any])?) -> Void = { _ in }
    /// Gets all messages as they are, except answers to `send`.
    var onText: ((String) -> Void)?

    init?(_ page: any SolenTab) {
        self.page = page
        let attached = page.attachDebugger? { [weak self] text in self?.receive(text) }
        guard attached == true else { return nil }
    }

    /// Extensions may wait as long as they like; printing passes `within`, so that a page that hangs does not leave the user waiting.
    @MainActor func send(_ method: String, _ parameters: [String: Any] = [:], within seconds: Double? = nil) async -> [String: Any]? {
        await withCheckedContinuation { done in
            let id = last + 1
            waiting[id] = done
            if !tell(method, parameters) { waiting.removeValue(forKey: id)?.resume(returning: nil) }
            if let seconds { DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in self?.waiting.removeValue(forKey: id)?.resume(returning: nil) } }
        }
    }

    /// Without waiting for the answer.
    @discardableResult func tell(_ method: String, _ parameters: [String: Any] = [:]) -> Bool {
        last += 1
        guard let data = try? JSONSerialization.data(withJSONObject: ["id": last, "method": method, "params": parameters]), let text = String(data: data, encoding: .utf8) else { return false }
        post(text)
        return true
    }

    func post(_ text: String) { _ = (page as AnyObject).perform(NSSelectorFromString("sendToDebugger:"), with: text) }

    func end() {
        page.detachDebugger?()
        for one in waiting.values { one.resume(returning: nil) }
        waiting = [:]
    }

    private func receive(_ text: String?) {
        guard let text else { end(); return onEvent(nil) }
        // Most messages are not for here, and some are large.
        if let onText, waiting.isEmpty { return onText(text) }
        guard let message = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { return }
        if let id = message["id"] as? Int, let done = waiting.removeValue(forKey: id) { done.resume(returning: message["result"] as? [String: Any]) } else if let onText { onText(text) } else if let method = message["method"] as? String { onEvent((method, message["params"] as? [String: Any] ?? [:])) }
    }
}

// MARK: Translation

/// Translates pages on the device with the languages of iOS. New parts of a page follow while it is in front.
@MainActor final class PageTranslation: ObservableObject {
    @Published fileprivate(set) var configuration: TranslationSession.Configuration?
    private(set) weak var tab: Tab?
    private var address: Substring = ""
    var onProblem: (String) -> Void = { _ in }

    func isOn(_ tab: Tab) -> Bool { self.tab === tab && address == Self.document(tab) }
    /// Without the part behind #, which changes within a page.
    private static func document(_ tab: Tab) -> Substring { tab.address.prefix { $0 != "#" } }

    func start(_ tab: Tab) async {
        guard let sample = await tab.run("document.body ? document.body.innerText.slice(0, 4000) : ''") as? String else { return }
        let guess = NLLanguageRecognizer()
        guess.processString(sample)
        guard let from = guess.dominantLanguage.map({ Locale.Language(identifier: $0.rawValue) }) else { return onProblem(L("There is no text to translate.")) }
        let to = Locale.Language(identifier: Locale.preferredLanguages.first ?? "en")
        guard from.languageCode != to.languageCode else { return onProblem(L("The page is already in your language.")) }
        guard await LanguageAvailability().status(from: from, to: to) != .unsupported else { return onProblem(L("iOS cannot translate this language.")) }
        self.tab = tab
        address = Self.document(tab)
        let wanted = TranslationSession.Configuration(source: from, target: to)
        if configuration == wanted { configuration?.invalidate() } else { configuration = wanted }
    }

    func stop() async {
        let tab = tab
        self.tab = nil
        configuration = nil
        _ = await tab?.run(Self.undo)
    }

    fileprivate func work(_ session: TranslationSession) async {
        do {
            try await session.prepareTranslation()
            while let tab, isOn(tab), !Task.isCancelled {
                guard let texts = await tab.run(Self.take) as? [[String]], !texts.isEmpty else { try await Task.sleep(for: .seconds(1.5)); continue }
                let answers = try await session.translations(from: texts.map { .init(sourceText: $0[1], clientIdentifier: $0[0]) })
                let pairs = answers.compactMap { answer in answer.clientIdentifier.map { [$0, answer.targetText] } }
                guard isOn(tab), let data = try? JSONSerialization.data(withJSONObject: pairs), let text = String(data: data, encoding: .utf8) else { return }
                _ = await tab.run("(\(Self.put))(\(text))")
            }
        } catch is CancellationError {} catch {
            tab = nil
            onProblem(L("The page could not be translated."))
        }
    }

    // The scripts share `solenTexts`: every text that was seen, with its original. What is on screen comes first.
    private static let take = """
    (() => {
      const all = globalThis.solenTexts ??= { list: [], known: new WeakMap() }, found = [];
      const walk = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
      for (let n; (n = walk.nextNode());) {
        const known = all.known.get(n), text = n.data;
        if (known && (known.asked || known.done === text) || !/\\p{L}{2}/u.test(text)) continue;
        const parent = n.parentElement;
        if (!parent || parent.closest('script, style, noscript, textarea, code, pre, svg, [translate=no], .notranslate, [contenteditable]')) continue;
        const box = parent.getBoundingClientRect();
        if (!box.width || !box.height) continue;
        found.push([n, box.bottom < 0 ? 1e6 - box.bottom : box.top]);
      }
      return found.sort((a, b) => a[1] - b[1]).slice(0, 60).map(([n]) => {
        const one = { node: n, text: n.data, asked: true }; all.known.set(n, one); return [String(all.list.push(one) - 1), n.data.trim()];
      });
    })()
    """
    private static let put = """
    pairs => { for (const [id, text] of pairs) {
      const one = globalThis.solenTexts.list[id]; if (!one) continue; one.asked = false;
      if (one.node.data !== one.text) continue;
      one.done = one.text.match(/^\\s*/)[0] + text + one.text.match(/\\s*$/)[0]; one.node.data = one.done;
    } }
    """
    private static let undo = "(() => { for (const one of globalThis.solenTexts?.list ?? []) if (one.done && one.node.data === one.done) one.node.data = one.text; delete globalThis.solenTexts; })()"
}

/// iOS hands out translators only through a view; it also asks here before it loads a language.
struct TranslationHost: View {
    @ObservedObject var translation: PageTranslation
    var body: some View {
        Color.clear.translationTask(translation.configuration) { session in await translation.work(session) }
    }
}

// MARK: Website

struct SiteSettings: View {
    @ObservedObject var model: Model
    let tab: Tab
    @Environment(\.dismiss) private var dismiss
    @State private var confirming = false

    private static let names = [
        "geolocation": ("Location", "location"), "clipboard": ("Clipboard", "doc.on.clipboard"), "notifications": ("Notifications", "bell"), "microphone": ("Microphone", "mic"), "camera": ("Camera", "camera"),
        "midi": ("MIDI Instruments", "pianokeys"), "idle-detection": ("Your Presence", "person"), "window-management": ("Screens", "display"), "local-fonts": ("Fonts", "textformat"),
        "storage-access": ("Data in Other Websites", "tray.2"), "local-network": ("Local Network", "network"),
    ]
    private var decided: [String] {
        let host = tab.host
        return model.permissions.keys.filter { key in
            let parts = key.split(separator: " ", maxSplits: 1).map(String.init)
            return parts.count == 2 && URL(string: parts[1]).flatMap { $0.host() }.map { $0 == host || $0 == "www." + host } == true
        }.sorted()
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label { Text(L(tab.page?.secure == true ? "The connection is encrypted." : "The connection is not encrypted. Others could read or change what you send.")) } icon: {
                        Image(systemName: tab.page?.secure == true ? "lock.fill" : "lock.open.trianglebadge.exclamationmark").foregroundStyle(tab.page?.secure == true ? .green : .orange)
                    }
                }
                if !decided.isEmpty {
                    Section(L("Permissions")) {
                        ForEach(decided, id: \.self) { key in
                            let name = String(key.prefix { $0 != " " }), look = Self.names[name] ?? (name, "questionmark.circle")
                            Picker(selection: Binding(get: { model.permissions[key] ?? 0 }, set: { model.permissions[key] = $0 == 0 ? nil : $0 })) {
                                Text(L("Ask")).tag(0); Text(L("Allow")).tag(1); Text(L("Deny")).tag(2)
                            } label: { Label(L(look.0), systemImage: look.1) }
                        }
                    }
                }
                if model.canClearSite, !tab.isPrivate {
                    Section {
                        Button(L("Delete Data of This Website"), role: .destructive) { confirming = true }
                            .confirmationDialog(L("This deletes its cookies and stored data and signs you out there."), isPresented: $confirming, titleVisibility: .visible) {
                                Button(L("Delete"), role: .destructive) { model.clearSite(tab.host) { tab.page?.reload(); dismiss() } }
                            }
                    }
                }
            }
            .navigationTitle(tab.host)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(L("Done")) { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: Downloads

/// A download that is not finished yet.
struct Transfer: Identifiable, Equatable {
    let id, name, state: String
    let received, total: Int64

    init?(_ info: [String: Any]) {
        guard let id = info["id"] as? String, let state = info["state"] as? String else { return nil }
        self.id = id
        self.state = state
        name = info["name"] as? String ?? ""
        received = (info["received"] as? NSNumber)?.int64Value ?? 0
        total = (info["total"] as? NSNumber)?.int64Value ?? 0
    }

    var isOver: Bool { state == "done" || state == "cancelled" }
    var fraction: Double? { total > 0 ? min(Double(received) / Double(total), 1) : nil }
}

struct TransferRow: View {
    let transfer: Transfer
    let act: (String) -> Void
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(transfer.name).lineLimit(1).truncationMode(.middle)
                if transfer.state == "failed" { Text(L("The download failed.")).font(.caption).foregroundStyle(.red) } else {
                    ProgressView(value: transfer.fraction ?? 0)
                    Text(transfer.received.formatted(.byteCount(style: .file)) + (transfer.total > 0 ? " / " + transfer.total.formatted(.byteCount(style: .file)) : "")).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            if transfer.state == "running" { button("Pause", "pause.fill", "pause") }
            if transfer.state == "paused" || transfer.state == "interrupted" { button("Resume", "play.fill", "resume") }
            button("Cancel", "xmark", "cancel")
        }
    }
    private func button(_ name: String, _ symbol: String, _ action: String) -> some View {
        Button(L(name), systemImage: symbol) { act(action) }.labelStyle(.iconOnly).buttonStyle(.borderless).frame(width: 36, height: 36)
    }
}


