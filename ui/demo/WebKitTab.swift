import UIKit
import WebKit

/// A tab of the demo, which has no Chromium: Apple's engine draws it.
final class WebKitTab: NSObject, SolenTab, WKNavigationDelegate, WKUIDelegate {
    fileprivate let web: WKWebView
    private weak var ui: (any SolenUI)?
    private var observers: [NSKeyValueObservation] = []
    private var waiting = ""
    private let follower: BarFollower
    let isPrivate: Bool
    let tabId = 0
    let contentSize = CGSize.zero
    private(set) var crashed = false
    private(set) var failure = 0
    private var failed: URL?

    private static var privateStore = WKWebsiteDataStore.nonPersistent()

    init(address: String, isPrivate: Bool, ui: any SolenUI, configuration: WKWebViewConfiguration? = nil) {
        let setup = configuration ?? WKWebViewConfiguration()
        if configuration == nil {
            setup.websiteDataStore = isPrivate ? Self.privateStore : .default()
            setup.allowsInlineMediaPlayback = true
            setup.preferences.isElementFullscreenEnabled = true
            // Without this part many sites take the page for an embedded view and refuse to sign in or play.
            setup.applicationNameForUserAgent = UIDevice.current.userInterfaceIdiom == .pad ? "Version/26.0 Safari/605.1.15" : "Version/26.0 Mobile/15E148 Safari/604.1"
        }
        web = WKWebView(frame: .zero, configuration: setup)
        self.isPrivate = isPrivate
        self.ui = ui
        follower = BarFollower(web)
        super.init()
        follower.onMove = { [weak self] part in if let self { self.ui?.tab?(self, barShown: part) } }
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
        web.isFindInteractionEnabled = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        func watch<T>(_ path: KeyPath<WKWebView, T>) {
            observers.append(web.observe(path) { [weak self] _, _ in self?.changed() })
        }
        watch(\.title); watch(\.url); watch(\.isLoading); watch(\.estimatedProgress); watch(\.canGoBack); watch(\.canGoForward); watch(\.hasOnlySecureContent)
        if !address.isEmpty { load(address) }
    }

    private func changed() { ui?.tabDidChange(self) }

    var view: UIView { web }
    var title: String { web.title ?? "" }
    var address: String {
        let address = failed?.absoluteString ?? web.url?.absoluteString ?? waiting
        return address == "about:blank" ? "" : address
    }
    var loading: Bool { web.isLoading }
    var progress: Double { web.estimatedProgress }
    /// Behind an address that could not be opened there is still the last page.
    var canGoBack: Bool { web.canGoBack || (failed != nil && web.url != nil) }
    var canGoForward: Bool { web.canGoForward }
    var secure: Bool { web.url?.scheme == "https" && web.hasOnlySecureContent }
    private(set) var playing = false
    private(set) var icon: UIImage?
    private var iconHost: String?
    var desktopSite: Bool {
        get { web.configuration.defaultWebpagePreferences.preferredContentMode == .desktop }
        set { web.configuration.defaultWebpagePreferences.preferredContentMode = newValue ? .desktop : .mobile; web.reload() }
    }

    func load(_ address: String) {
        guard let url = URL(string: address) else { return }
        waiting = address
        web.load(URLRequest(url: url))
    }

    func pagesBehind(_ back: Bool) -> [[String]] { (back ? web.backForwardList.backList.reversed() : web.backForwardList.forwardList).map { [$0.title ?? "", $0.url.absoluteString] } }
    func go(by pages: Int) { if let item = web.backForwardList.item(at: pages) { web.go(to: item) } }
    func goBack() { if failed != nil, web.url != nil { failure = 0; failed = nil; changed() } else { web.goBack() } }
    func goForward() { web.goForward() }
    func reload() { crashed = false; if let failed { web.load(URLRequest(url: failed)) } else { web.reload() } }
    func stop() { web.stopLoading() }
    func close() {
        observers = []
        web.stopLoading()
        web.removeFromSuperview()
    }

    func setShown(_ shown: Bool) {
        // There is no event for "plays sound"; asking when the tab leaves the screen is enough to keep it alive.
        web.requestMediaPlaybackState { [weak self] in self?.playing = $0 == .playing }
    }

    func focus() { web.becomeFirstResponder() }

    /// The bar lies over the page here, and the page begins behind it: WebKit moves what a website fixed to the edges by itself.
    // A bar above has pushed the view down, so that much of its lower end is out of sight.
    func setBarRoomAbove(_ above: CGFloat, below: CGFloat) { follower.setRoom(UIEdgeInsets(top: 0, left: 0, bottom: above + below, right: 0)) }
    func showBar(_ shown: Bool, animated: Bool) { follower.show(shown, animated: animated) }

    func find(_ text: String, forward: Bool, next: Bool) {
        // WebKit's own find() and the worlds of scripts are in a library that iOS 18.4 to 18.6 do not have, see weak.py.
        guard let data = try? JSONEncoder().encode([text]), let words = String(data: data, encoding: .utf8) else { return }
        runScript("window.find(\(words)[0], false, \(!forward), true) ? Math.max((document.body?.innerText ?? '').toLowerCase().split(\(words)[0].toLowerCase()).length - 1, 1) : 0") { [weak self] answer in
            guard let self else { return }
            ui?.tab?(self, didFindMatch: 0, of: Int(answer) ?? 0)
        }
    }

    func enterPictureInPicture() {
        web.evaluateJavaScript("[...document.querySelectorAll('video')].sort((a, b) => b.clientWidth - a.clientWidth)[0]?.webkitSetPresentationMode('picture-in-picture')")
    }

    func leaveFullscreen() { web.closeAllMediaPresentations {} }

    var zoom: Double { get { web.pageZoom } set { web.pageZoom = newValue } }

    func runScript(_ script: String, completion: @escaping (String) -> Void) {
        web.evaluateJavaScript(script) { result, _ in
            let data = result.flatMap { try? JSONSerialization.data(withJSONObject: $0, options: .fragmentsAllowed) }
            completion(data.flatMap { String(data: $0, encoding: .utf8) } ?? "null")
        }
    }

    // MARK: As an app

    private(set) var appScope: String?
    func setAppScope(_ scope: String?, display: String?) { appScope = scope }
    var hasPainted: Bool { !web.isLoading && web.url != nil }

    /// Enough of a manifest for the interface; the rules of Chromium are in the engine.
    func describeApp(_ completion: @escaping ([String: Any]?, UIImage?) -> Void) {
        runScript("[document.querySelector('link[rel~=manifest]')?.href ?? '', location.href]") { answer in
            Task { @MainActor in
                let found = (try? JSONSerialization.jsonObject(with: Data(answer.utf8))) as? [String] ?? ["", ""]
                guard let manifest = await Icons.Manifest(found[0]), let here = URL(string: found[1]) else { return completion(nil, nil) }
                func text(_ key: String) -> String { manifest.values[key] as? String ?? "" }
                let start = URL(string: text("start_url"), relativeTo: manifest.url)?.absoluteURL ?? here, scope = URL(string: text("scope").isEmpty ? "." : text("scope"), relativeTo: text("scope").isEmpty ? start : manifest.url)?.absoluteString ?? ""
                var picture: UIImage?
                for icon in manifest.icons where picture == nil { if let url = URL(string: icon), let data = await Icons.load(url) { picture = UIImage(data: data) } }
                var app: [String: Any] = ["id": start.absoluteString, "start": start.absoluteString, "scope": scope, "name": text("name"), "shortName": text("short_name"), "display": text("display"), "icon": manifest.icons.first ?? "", "installable": picture != nil]
                for (key, name) in [("theme", "theme_color"), ("ground", "background_color")] where !text(name).isEmpty { app[key] = text(name) }
                completion(app, picture)
            }
        }
    }

    func snapshot(withWidth width: CGFloat, completion: @escaping (UIImage?) -> Void) {
        let setup = WKSnapshotConfiguration()
        setup.snapshotWidth = width as NSNumber
        web.takeSnapshot(with: setup) { image, _ in completion(image) }
    }

    // MARK: Paper

    private final class Paper: UIPrintPageRenderer {
        private let paper: CGRect, margin: CGFloat
        init(_ size: CGSize, margin: CGFloat) { paper = CGRect(origin: .zero, size: size); self.margin = margin; super.init() }
        override var paperRect: CGRect { paper }
        override var printableRect: CGRect { paper.insetBy(dx: margin, dy: margin) }
    }

    func print(onPaper size: CGSize, margin: CGFloat, completion: @escaping (Data?) -> Void) {
        let paper = Paper(size, margin: margin)
        paper.addPrintFormatter(web.viewPrintFormatter(), startingAtPageAt: 0)
        let count = paper.numberOfPages
        guard count > 0 else { return completion(nil) }
        completion(UIGraphicsPDFRenderer(bounds: paper.paperRect).pdfData { context in
            paper.prepare(forDrawingPages: NSRange(location: 0, length: count))
            for page in 0..<count { context.beginPage(); paper.drawPage(at: page, in: paper.paperRect) }
        })
    }

    /// WebKit's private name for a page that called window.print(). The page waits for the end of this call, and printing
    /// needs the page.
    @objc(_webView:printFrame:) func webView(_ webView: WKWebView, printFrame frame: AnyObject) {
        DispatchQueue.main.async { [self] in ui?.tabWants?(toPrint: self) }
    }

    // MARK: Navigation

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, let scheme = url.scheme?.lowercased() else { return decisionHandler(.cancel) }
        if action.shouldPerformDownload { return decisionHandler(.download) }
        if ["http", "https", "about", "data", "blob", "file"].contains(scheme) { return decisionHandler(.allow) }
        decisionHandler(.cancel)
        if action.navigationType == .linkActivated { UIApplication.shared.open(url) }
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        decisionHandler(response.canShowMIMEType ? .allow : .download)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { WebKitDownloads.shared.take(download, ui) }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { WebKitDownloads.shared.take(download, ui) }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        web.evaluateJavaScript("[...document.querySelectorAll('link[rel~=icon], link[rel=apple-touch-icon]')].pop()?.href ?? location.origin + '/favicon.ico'") { [weak self] found, _ in
            guard let url = (found as? String).flatMap(URL.init(string:)), url.scheme == "https" else { return }
            let host = self?.web.url?.host(), session = URLSession(configuration: .ephemeral)
            defer { session.finishTasksAndInvalidate() }
            session.dataTask(with: url) { data, _, _ in
                guard let data, let image = UIImage(data: data) else { return }
                DispatchQueue.main.async {
                    // Another website may be open by now.
                    guard let self, self.web.url?.host() == host else { return }
                    self.icon = image; self.iconHost = host; self.changed()
                }
            }.resume()
        }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { failure = 0; failed = nil }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        if icon != nil, web.url?.host() != iconHost { icon = nil; changed() }
        follower.show(true, animated: true)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        let error = error as NSError
        // WebKit's own 101 and 103: an address it cannot show, a port it does not allow. Its 102 is a download.
        guard error.domain == NSURLErrorDomain ? error.code != NSURLErrorCancelled : error.domain == "WebKitErrorDomain" && [101, 103].contains(error.code) else { return }
        // Chromium's numbers for the reasons that the interface explains.
        failure = switch error.code {
        case NSURLErrorNotConnectedToInternet, NSURLErrorDataNotAllowed: -106
        case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed: -105
        case NSURLErrorTimedOut: -118
        case NSURLErrorHTTPTooManyRedirects: -310
        case NSURLErrorServerCertificateNotYetValid ... NSURLErrorSecureConnectionFailed: -202
        default: -102
        }
        failed = error.userInfo[NSURLErrorFailingURLErrorKey] as? URL
        changed()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { crashed = true; changed() }

    func webView(_ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge, completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let method = challenge.protectionSpace.authenticationMethod
        guard [NSURLAuthenticationMethodHTTPBasic, NSURLAuthenticationMethodHTTPDigest].contains(method), challenge.previousFailureCount < 3, let ui else {
            return completionHandler(.performDefaultHandling, nil)
        }
        ui.tab(self, askPasswordFor: challenge.protectionSpace.host) { user, password in
            guard let user, let password else { return completionHandler(.cancelAuthenticationChallenge, nil) }
            completionHandler(.useCredential, URLCredential(user: user, password: password, persistence: .forSession))
        }
    }

    // MARK: Windows and dialogs

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let ui else { return nil }
        let tab = WebKitTab(address: "", isPrivate: isPrivate, ui: ui, configuration: configuration)
        ui.tab(self, didOpen: tab)
        return tab.web
    }

    func webViewDidClose(_ webView: WKWebView) { ui?.tabDidClose(self) }

    /// WebKit adds what it offers for pictures and links itself.
    func webView(_ webView: WKWebView, contextMenuConfigurationForElement element: WKContextMenuElementInfo, completionHandler: @escaping (UIContextMenuConfiguration?) -> Void) {
        guard let link = element.linkURL?.absoluteString, let ui else { return completionHandler(nil) }
        completionHandler(UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] suggested in
            guard let self else { return nil }
            let own = ["WKElementActionTypeOpen", "WKElementActionTypeCopy", "WKElementActionTypeShare", "WKElementActionTypeAddToReadingList"]
            return UIMenu(children: ui.tab(self, menuForLink: link, image: nil) + suggested.filter { item in !own.contains { (item as? UIAction)?.identifier.rawValue == $0 } })
        })
    }

    private func dialog(_ message: String, cancel: Bool, text: String? = nil, done: @escaping (String?) -> Void) {
        let alert = UIAlertController(title: web.url?.host(), message: message, preferredStyle: .alert)
        if let text { alert.addTextField { $0.text = text } }
        if cancel { alert.addAction(UIAlertAction(title: L("Cancel"), style: .cancel) { _ in done(nil) }) }
        alert.addAction(UIAlertAction(title: L("OK"), style: .default) { _ in done(alert.textFields?.first?.text ?? "") })
        var top = web.window?.rootViewController
        while let next = top?.presentedViewController { top = next }
        if let top { top.present(alert, animated: true) } else { done(nil) }
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        dialog(message, cancel: false) { _ in completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        dialog(message, cancel: true) { completionHandler($0 != nil) }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        dialog(prompt, cancel: true, text: defaultText ?? "", done: completionHandler)
    }
}

/// Downloads. They go on when their tab is closed.
final class WebKitDownloads: NSObject, WKDownloadDelegate {
    static let shared = WebKitDownloads()
    private final class Running {
        let download: WKDownload
        var file: URL?, watching: NSKeyValueObservation?, told = Date.distantPast
        init(_ download: WKDownload) { self.download = download }
    }
    private var running: [String: Running] = [:]
    private weak var ui: (any SolenUI)?
    private var count = 0

    func take(_ download: WKDownload, _ ui: (any SolenUI)?) {
        self.ui = ui
        count += 1
        running["webkit \(count)"] = Running(download)
        download.delegate = self
    }

    private func id(of download: WKDownload) -> String? { running.first { $0.value.download === download }?.key }

    private func tell(_ id: String, _ state: String) {
        guard let one = running[id], let file = one.file else { return }
        let progress = one.download.progress
        one.told = .now
        ui?.downloadDidChange?(["id": id, "name": file.lastPathComponent, "path": file.path, "state": state, "received": progress.completedUnitCount, "total": max(progress.totalUnitCount, 0)])
    }

    func cancel(_ id: String) {
        guard let one = running.removeValue(forKey: id) else { return }
        one.download.cancel { _ in if let file = one.file { try? FileManager.default.removeItem(at: file) } }
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        guard let id = id(of: download), let one = running[id] else { return completionHandler(nil) }
        one.file = DownloadFolder.file(suggestedFilename)
        one.watching = download.progress.observe(\.completedUnitCount) { [weak self] _, _ in
            DispatchQueue.main.async { if let self, let one = self.running[id], one.told.timeIntervalSinceNow < -0.25 { self.tell(id, "running") } }
        }
        tell(id, "running")
        completionHandler(one.file)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let id = id(of: download), let file = running[id]?.file else { return }
        tell(id, "done")
        running[id] = nil
        ui?.downloadDidFinish(file.path)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        guard let id = id(of: download) else { return }
        tell(id, "failed")
        running[id] = nil
    }
}

/// The same for WebKit's pages that the engine does for Chromium's: while a finger scrolls, the bar moves with it, and stops at one end.
final class BarFollower: NSObject, UIScrollViewDelegate {
    private weak var web: WKWebView?
    private var room = UIEdgeInsets.zero
    private(set) var part = 1.0
    private var last = 0.0
    var onMove: (CGFloat) -> Void = { _ in }

    init(_ web: WKWebView) {
        self.web = web
        super.init()
        web.scrollView.delegate = self
    }

    private var height: CGFloat { room.top + room.bottom }

    func setRoom(_ new: UIEdgeInsets) {
        guard let web, new != room else { return }
        let atTop = web.scrollView.contentOffset.y <= -web.scrollView.adjustedContentInset.top + 1
        room = new
        web.scrollView.contentInset = new
        // More room is not a scroll.
        last = web.scrollView.contentOffset.y + web.scrollView.adjustedContentInset.top
        web.scrollView.verticalScrollIndicatorInsets = new
        if web.bounds.height > height { web.setMinimumViewportInset(.zero, maximumViewportInset: new) }
        if atTop { web.scrollView.contentOffset.y = -web.scrollView.adjustedContentInset.top }
        cover()
    }

    private func cover() { if #available(iOS 26, *) { web?.obscuredContentInsets = UIEdgeInsets(top: room.top * part, left: 0, bottom: room.bottom * part, right: 0) } }

    private func set(_ new: Double) {
        guard new != part else { return }
        part = new
        cover()
        onMove(new)
    }

    private var steps: CADisplayLink?, goal = 1.0
    func show(_ shown: Bool, animated: Bool) {
        steps?.invalidate()
        steps = nil
        goal = shown ? 1 : 0
        guard animated, web?.window != nil, part != goal else { return set(goal) }
        steps = CADisplayLink(target: self, selector: #selector(step))
        steps?.add(to: .main, forMode: .common)
    }

    @objc private func step(_ link: CADisplayLink) {
        let next = part + (goal > part ? 1 : -1) * (link.targetTimestamp - link.timestamp) / 0.2
        if goal > part ? next >= goal : next <= goal { show(goal == 1, animated: false) } else { set(next) }
    }

    func scrollViewDidScroll(_ scroll: UIScrollView) {
        let place = scroll.contentOffset.y + scroll.adjustedContentInset.top, moved = place - last
        last = place
        guard height > 0, steps == nil, scroll.isTracking || scroll.isDecelerating else { return }
        // Beyond an end the page only bounces.
        guard place > 0 else { return set(1) }
        guard place < scroll.contentSize.height + height - scroll.bounds.height else { return }
        set(min(max(part - moved / height, 0), 1))
    }

    private func settle() { if part > 0, part < 1 { show(part > 0.5 || last < height, animated: true) } }
    func scrollViewWillBeginDragging(_ scroll: UIScrollView) { steps?.invalidate(); steps = nil }
    func scrollViewDidEndDragging(_ scroll: UIScrollView, willDecelerate: Bool) { if !willDecelerate { settle() } }
    func scrollViewDidEndDecelerating(_ scroll: UIScrollView) { settle() }
    func scrollViewDidScrollToTop(_ scroll: UIScrollView) { show(true, animated: true) }
}
