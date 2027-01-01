import UIKit

/// Chrome's developer tools for one tab. The Chromium project serves their pages for each version of the engine; what they ask
/// and hear goes through this app. No network port is open for it.
final class DeveloperTools: UIViewController {
    let examined: Tab
    /// The page of the tools, and the connections to it and to the page they examine.
    private let tools: any SolenTab, inner: Debugger, outer: Debugger
    private let extensions: Extensions
    private var ended = false
    private var reloads = 0
    /// Where the scripts of the tools run. Their connection is for nobody else, not even for a frame in there.
    private var places: Set<Int> = []
    var onEnd: (String?) -> Void = { _ in }

    init?(_ tab: Tab, _ model: Model) {
        guard let page = tab.page, model.extensions.debuggers[tab.number] == nil, !tab.printing, let outer = Debugger(page, tools: true) else { return nil }
        let tools = model.engine.openTab("about:blank", private: false)
        // Extensions put frames of their own in there, which only a trusted connection may see.
        guard let inner = Debugger(tools, tools: true) else { outer.end(); tools.close(); return nil }
        (examined, self.tools, self.inner, self.outer, extensions) = (tab, tools, inner, outer, model.extensions)
        super.init(nibName: nil, bundle: nil)
        // Nobody else may take the connection; printing shares it.
        extensions.debuggers[tab.number] = ("", outer)
        outer.onEvent = { [weak self] event in if event == nil { self?.end() } }
        outer.onText = { [weak inner] text in
            guard let data = try? JSONSerialization.data(withJSONObject: text, options: .fragmentsAllowed), let words = String(data: data, encoding: .utf8) else { return }
            inner?.tell("Runtime.evaluate", ["expression": "solenReceive(\(words))"])
        }
        inner.onEvent = { [weak self] event in
            guard let (name, values) = event else { self?.end(); return }
            // Whoever is in there controls the examined page, so no other website may take its place.
            if name == "Runtime.executionContextCreated", let place = values["context"] as? [String: Any], let id = place["id"] as? Int, Self.home.dropLast() == place["origin"] as? String ?? "" { self?.places.insert(id) }
            if name == "Runtime.executionContextDestroyed", let id = values["executionContextId"] as? Int { self?.places.remove(id) }
            if name == "Runtime.executionContextsCleared" { self?.places = [] }
            if name == "Runtime.bindingCalled", let self, let text = values["payload"] as? String, let place = values["executionContextId"] as? Int, places.contains(place) {
                if !self.tools.address.hasPrefix(Self.home) { self.end() } else if values["name"] as? String == "solenPanel" { self.prepare(text) } else { self.outer.post(text) }
            }
            // Frames are the pages of extensions.
            if name == "Page.frameNavigated", let frame = values["frame"] as? [String: Any], frame["parentId"] == nil, let address = frame["url"] as? String {
                if address.hasPrefix(Self.home), let self { self.inner.tell("Runtime.evaluate", ["expression": self.script]) } else if !address.hasPrefix("about:") { self?.end() }
            }
            if name == "Page.loadEventFired" { Task { [weak self] in await self?.check() } }
        }
        Task { [weak self] in await self?.open() }
    }

    required init?(coder: NSCoder) { fatalError() }

    @MainActor private func open() async {
        guard let version = await outer.send("Browser.getVersion", within: 10), let revision = version["revision"] as? String, revision.hasPrefix("@") else { return end(L("The developer tools could not be opened.")) }
        inner.tell("Page.enable")
        inner.tell("Runtime.enable")
        inner.tell("Runtime.addBinding", ["name": "solenSend"])
        inner.tell("Runtime.addBinding", ["name": "solenPanel"])
        inner.tell("Page.addScriptToEvaluateOnNewDocument", ["source": script])
        let answer = await inner.send("Page.navigate", ["url": Self.home + "serve_rev/\(revision)/inspector.html?ws=solen"], within: 60)
        if answer?["frameId"] == nil || answer?["errorText"] != nil { end(L("The developer tools need an internet connection the first time you open them.")) }
    }

    /// The first page after about:blank may begin before the engine hands it the script. Then it starts once more.
    @MainActor private func check() async {
        let answer = await inner.send("Runtime.evaluate", ["expression": "location.protocol === 'about:' || solenOpened", "awaitPromise": true, "returnByValue": true], within: 5)
        if (answer?["result"] as? [String: Any])?["value"] as? Bool == true { return }
        guard !ended, reloads < 3 else { return }
        reloads += 1
        inner.tell("Page.reload")
    }

    /// The tools made chrome.devtools for an extension; its page may load when the engine has it.
    private func prepare(_ text: String) {
        guard let (origin, code) = (try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String]).flatMap({ $0.count == 2 ? ($0[0], $0[1]) : nil }), let id = URL(string: origin)?.host(), panels.contains(where: { $0.id == id }) else { return }
        tools.setPanelScript?(code, forExtension: id)
        inner.tell("Runtime.evaluate", ["expression": "solenReady('chrome-extension://\(id)')"])
    }

    /// Extensions with a page for these tools.
    private var panels: [Extension] {
        tools.responds(to: #selector(SolenTab.setPanelScript(_:forExtension:))) ? extensions.list.filter { $0.enabled && $0.manifest["devtools_page"] is String } : []
    }

    private lazy var script: String = {
        let known = panels.map { one in
            let start: String = one.base + (one.manifest["devtools_page"] as? String ?? "").drop { $0 == "/" }
            return ["startPage": start, "name": one.name, "exposeExperimentalAPIs": false, "allowFileAccess": false,
             "hostsPolicy": ["runtimeAllowedHosts": [String](), "runtimeBlockedHosts": [String]()]] as JSON
        }
        return Self.socket.replacingOccurrences(of: "SOLEN_TAB", with: String(examined.number)).replacingOccurrences(of: "SOLEN_EXTENSIONS", with: Json.text(known))
    }()

    private static let home = "https://chrome-devtools-frontend.appspot.com/"

    /// The tools believe that they speak with a browser far away. Its screen is not shown, because the page itself is here.
    private static let socket = """
    if (location.host === 'chrome-devtools-frontend.appspot.com' && !globalThis.solenOpened) {
      let opened;
      globalThis.solenOpened = new Promise(done => { opened = done; });
      localStorage.setItem('screencast-enabled', 'false');
      const tell = (socket, event) => { socket['on' + event.type]?.(event); socket.dispatchEvent(event); };
      let current;
      globalThis.WebSocket = class extends EventTarget {
        constructor() { super(); opened(true); current = this; this.readyState = 0; setTimeout(() => { this.readyState = 1; tell(this, new Event('open')); }); }
        send(text) { solenSend(text); }
        close() { this.readyState = 3; }
      };
      globalThis.solenReceive = text => { if (current?.readyState === 1) tell(current, new MessageEvent('message', { data: text })); };

      // Extensions: the tools ask for them, define chrome.devtools for each, and open its page in a frame.
      // The page has to wait until the engine has that definition.
      const ready = new Set(), waiting = [], address = Object.getOwnPropertyDescriptor(HTMLIFrameElement.prototype, 'src');
      const origin = text => String(text).match(/^chrome-extension:\\/\\/[a-p]{32}/)?.[0];
      const open = (frame, text) => { const from = origin(text); if (from && !ready.has(from)) waiting.push([from, frame, text]); else address.set.call(frame, text); };
      Object.defineProperty(HTMLIFrameElement.prototype, 'src', { ...address, set(text) { open(this, text); } });
      HTMLIFrameElement.prototype.setAttribute = function(name, text) { if (name.toLowerCase() === 'src') open(this, text); else Element.prototype.setAttribute.call(this, name, text); };
      globalThis.solenReady = from => { ready.add(from); for (const [other, frame, text] of waiting.splice(0)) open(frame, text); };
      globalThis.DevToolsAPI = { getInspectedTabId: () => 'SOLEN_TAB' };
      let host;
      Object.defineProperty(globalThis, 'InspectorFrontendHost', { configurable: true, get: () => host, set: value => {
        host = value;
        host.setInjectedScriptForOrigin = (from, script) => solenPanel(JSON.stringify([from, script]));
        host.setAddExtensionCallback = add => { for (const one of SOLEN_EXTENSIONS) add(one); };
      } });
    }
    """

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        view.addSubview(tools.view)
        tools.setShown(true)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        tools.view.frame = view.bounds.inset(by: view.safeAreaInsets)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if parent == nil { end() }
    }

    func focus() { tools.focus() }

    /// A key as if it were pressed on a keyboard.
    func press(_ key: ToolsBar.Key, _ modifiers: ToolsBar.Modifiers) {
        tools.focus()
        let shortcut = !modifiers.isDisjoint(with: [.control, .command, .alt])
        var values: [String: Any] = ["key": modifiers.contains(.shift) && key.key.count == 1 ? key.key.uppercased() : key.key, "code": key.code, "windowsVirtualKeyCode": key.number, "modifiers": modifiers.rawValue]
        var down = values
        if let text = key.text, !shortcut { down["text"] = text }
        // Editing commands belong to the system's keyboard, which the page does not hear from here.
        if !modifiers.isDisjoint(with: [.control, .command]), let command = ["a": "selectAll", "c": "copy", "v": "paste", "x": "cut", "z": modifiers.contains(.shift) ? "redo" : "undo"][key.key.lowercased()] { down["commands"] = [command] }
        down["type"] = down["text"] == nil ? "rawKeyDown" : "keyDown"
        values["type"] = "keyUp"
        inner.tell("Input.dispatchKeyEvent", down)
        inner.tell("Input.dispatchKeyEvent", values)
    }

    /// `problem`: what to tell the user.
    func end(_ problem: String? = nil) {
        guard !ended else { return }
        ended = true
        if extensions.debuggers[examined.number]?.debugger === outer { extensions.debuggers[examined.number] = nil }
        inner.onEvent = { _ in }
        outer.onEvent = { _ in }
        inner.end()
        outer.end()
        tools.setShown(false)
        tools.close()
        onEnd(problem)
    }
}

extension BrowserController {
    /// Opens or closes them. They stand above the page, so that the keyboard never covers them.
    func toggleTools() {
        if let open = tools { return open.end() }
        guard let tab = model.current, tab.canBeInspected, !tab.address.isEmpty else { return }
        guard let content = DeveloperTools(tab, model) else { return showNote(L("The developer tools could not be opened.")) }
        tools = content
        content.onEnd = { [weak self, weak content] problem in
            guard let self, let content else { return }
            tools = nil
            content.willMove(toParent: nil)
            content.view.removeFromSuperview()
            content.removeFromParent()
            view.endEditing(true)
            view.setNeedsLayout()
            if let problem { showNote(problem) }
        }
        toolsBar.onKey = { [weak content] in content?.press($0, $1) }
        toolsBar.onFocus = { [weak content] in content?.focus() }
        toolsBar.onClose = { [weak content] in content?.end() }
        addChild(content)
        view.insertSubview(content.view, at: 1)
        content.didMove(toParent: self)
        view.setNeedsLayout()
    }
}
