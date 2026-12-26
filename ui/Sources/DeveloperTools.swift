import UIKit

/// Chrome's developer tools for one tab. The Chromium project serves their pages for each version of the engine; what they ask
/// and hear goes through this app. No network port is open for it.
final class DeveloperTools: UIViewController {
    let examined: Tab
    /// The page of the tools, and the connections to it and to the page they examine.
    private let tools: any SolenTab, inner: Debugger, outer: Debugger
    private let extensions: Extensions
    private var ended = false
    var onEnd: (String?) -> Void = { _ in }

    init?(_ tab: Tab, _ model: Model) {
        guard let page = tab.page, model.extensions.debuggers[tab.number] == nil, !tab.printing, let outer = Debugger(page) else { return nil }
        let tools = model.engine.openTab("about:blank", private: false)
        guard let inner = Debugger(tools) else { outer.end(); tools.close(); return nil }
        (examined, self.tools, self.inner, self.outer, extensions) = (tab, tools, inner, outer, model.extensions)
        super.init(nibName: nil, bundle: nil)
        // Nobody else may take the connection; printing shares it.
        extensions.debuggers[tab.number] = ("", outer)
        title = L("Developer Tools")
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in self?.end() })
        outer.onEvent = { [weak self] event in if event == nil { self?.end() } }
        outer.onText = { [weak inner] text in
            guard let data = try? JSONSerialization.data(withJSONObject: text, options: .fragmentsAllowed), let words = String(data: data, encoding: .utf8) else { return }
            inner?.tell("Runtime.evaluate", ["expression": "solenReceive(\(words))"])
        }
        inner.onEvent = { [weak self] event in
            guard let (name, values) = event else { self?.end(); return }
            if name == "Runtime.bindingCalled", let text = values["payload"] as? String { self?.outer.post(text) }
            // Whoever is in there controls the examined page, so no other website may get in, not even in a frame.
            if name == "Page.frameNavigated", let address = (values["frame"] as? [String: Any])?["url"] as? String, !address.hasPrefix(Self.home), !address.hasPrefix("about:") { self?.end() }
        }
        Task { [weak self] in await self?.open() }
    }

    required init?(coder: NSCoder) { fatalError() }

    @MainActor private func open() async {
        guard let version = await outer.send("Browser.getVersion", within: 10), let revision = version["revision"] as? String, revision.hasPrefix("@") else { return end(L("The developer tools could not be opened.")) }
        inner.tell("Page.enable")
        inner.tell("Runtime.enable")
        inner.tell("Runtime.addBinding", ["name": "solenSend"])
        inner.tell("Page.addScriptToEvaluateOnNewDocument", ["source": Self.socket])
        let answer = await inner.send("Page.navigate", ["url": Self.home + "serve_rev/\(revision)/inspector.html?ws=solen"], within: 60)
        if answer?["frameId"] == nil || answer?["errorText"] != nil { end(L("The developer tools need the internet when they are opened for the first time.")) }
    }

    private static let home = "https://chrome-devtools-frontend.appspot.com/"

    /// The tools believe that they speak with a browser far away. Its screen is not shown, because the page itself is here.
    private static let socket = """
    if (location.host === 'chrome-devtools-frontend.appspot.com') {
      localStorage.setItem('screencast-enabled', 'false');
      const tell = (socket, event) => { socket['on' + event.type]?.(event); socket.dispatchEvent(event); };
      let current;
      globalThis.WebSocket = class extends EventTarget {
        constructor() { super(); current = this; this.readyState = 0; setTimeout(() => { this.readyState = 1; tell(this, new Event('open')); }); }
        send(text) { solenSend(text); }
        close() { this.readyState = 3; }
      };
      globalThis.solenReceive = text => { if (current?.readyState === 1) tell(current, new MessageEvent('message', { data: text })); };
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
        let front = navigationController ?? self
        if front.isBeingDismissed || (front.presentingViewController == nil && front.parent == nil) { end() }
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
    /// Opens or closes them: below the page on iPad, a half-high sheet on iPhone that leaves the page usable.
    func toggleTools() {
        if let open = tools { return open.end() }
        guard let tab = model.current, tab.canPrint, !tab.address.isEmpty else { return }
        guard let content = DeveloperTools(tab, model) else { return showNote(L("The developer tools could not be opened.")) }
        let panel = UINavigationController(rootViewController: content)
        tools = content
        content.onEnd = { [weak self, weak panel] problem in
            guard let self, let panel else { return }
            tools = nil
            if panel.parent === self {
                panel.willMove(toParent: nil)
                panel.view.removeFromSuperview()
                panel.removeFromParent()
                view.setNeedsLayout()
            } else if let below = panel.presentingViewController { below.dismiss(animated: true) }
            if let problem { showNote(problem) }
        }
        if isWide {
            addChild(panel)
            view.insertSubview(panel.view, at: 1)
            panel.didMove(toParent: self)
            view.setNeedsLayout()
        } else {
            panel.sheetPresentationController?.detents = [.medium(), .large()]
            panel.sheetPresentationController?.largestUndimmedDetentIdentifier = .medium
            panel.sheetPresentationController?.prefersGrabberVisible = true
            panel.sheetPresentationController?.prefersScrollingExpandsWhenScrolledToEdge = false
            presentOnTop(panel)
        }
    }
}
