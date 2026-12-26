import UIKit
import WebKit

enum DownloadFolder {
    static let url = URL.documentsDirectory.appending(path: "Downloads")

    /// iOS moves the app's folder with every update, so a saved page has a new address then.
    static func current(_ address: String) -> String {
        guard let old = URL(string: address), old.isFileURL, old.deletingLastPathComponent().lastPathComponent == url.lastPathComponent else { return address }
        return url.appending(path: old.lastPathComponent).absoluteString
    }

    /// A place for the file that is not taken yet.
    static func file(_ suggested: String) -> URL {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let name = suggested as NSString
        var file = url.appending(path: suggested), number = 1
        while FileManager.default.fileExists(atPath: file.path) {
            file = url.appending(path: "\(name.deletingPathExtension) (\(number))" + (name.pathExtension.isEmpty ? "" : "." + name.pathExtension))
            number += 1
        }
        return file
    }
}

/// A tab drawn by Apple's engine instead of Chromium. It runs in Apple's own process with JIT and can play protected
/// video, so it helps with the few pages that are too heavy for an engine without JIT, and it keeps private tabs
/// apart from the others. Extensions do not reach it.
final class WebKitTab: NSObject, SolenTab, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    private let web: WKWebView
    private weak var ui: (any SolenUI)?
    private var observers: [NSKeyValueObservation] = []
    private var files: [ObjectIdentifier: URL] = [:]
    private var waiting = ""
    let isPrivate: Bool
    let tabId = 0
    let contentSize = CGSize.zero
    private(set) var crashed = false
    private(set) var failure = 0
    private var failed: URL?

    private static var privateStore = WKWebsiteDataStore.nonPersistent()
    static func forgetPrivatePages() { privateStore = .nonPersistent() }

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
        super.init()
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
        web.isFindInteractionEnabled = false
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

    func find(_ text: String, forward: Bool, next: Bool) {
        let setup = WKFindConfiguration()
        setup.backwards = !forward
        setup.wraps = true
        web.find(text, configuration: setup) { [weak self] found in
            // WebKit does not say how many there are.
            guard let self, let data = try? JSONEncoder().encode([text]), let words = String(data: data, encoding: .utf8) else { return }
            runScript("((document.body?.innerText ?? '').toLowerCase().split(\(words)[0].toLowerCase()).length - 1)") { [weak self] answer in
                guard let self else { return }
                ui?.tab?(self, didFindMatch: 0, of: found.matchFound ? max(Int(answer) ?? 1, 1) : 0)
            }
        }
    }

    func enterPictureInPicture() {
        web.evaluateJavaScript("[...document.querySelectorAll('video')].sort((a, b) => b.clientWidth - a.clientWidth)[0]?.webkitSetPresentationMode('picture-in-picture')")
    }

    func leaveFullscreen() { web.closeAllMediaPresentations {} }

    /// The data of normal WebKit tabs: all of it, only the newer part, or that of one website.
    static func clear(since date: Date = .distantPast, host: String? = nil, _ done: @escaping () -> Void) {
        let store = WKWebsiteDataStore.default(), kinds = WKWebsiteDataStore.allWebsiteDataTypes()
        guard let host else { return store.removeData(ofTypes: kinds, modifiedSince: date, completionHandler: done) }
        store.fetchDataRecords(ofTypes: kinds) { records in
            store.removeData(ofTypes: kinds, for: records.filter { host == $0.displayName || host.hasSuffix("." + $0.displayName) }, completionHandler: done)
        }
    }

    var zoom: Double { get { web.pageZoom } set { web.pageZoom = newValue } }

    func runScript(_ script: String, completion: @escaping (String) -> Void) {
        web.evaluateJavaScript(script, in: nil, in: .defaultClient) { result in
            let data = (try? result.get()).flatMap { try? JSONSerialization.data(withJSONObject: $0, options: .fragmentsAllowed) }
            completion(data.flatMap { String(data: $0, encoding: .utf8) } ?? "null")
        }
    }

    func snapshot(withWidth width: CGFloat, completion: @escaping (UIImage?) -> Void) {
        let setup = WKSnapshotConfiguration()
        setup.snapshotWidth = width as NSNumber
        web.takeSnapshot(with: setup) { image, _ in completion(image) }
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

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }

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

    // MARK: Downloads

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let file = DownloadFolder.file(suggestedFilename)
        files[ObjectIdentifier(download)] = file
        completionHandler(file)
    }

    func downloadDidFinish(_ download: WKDownload) {
        if let file = files.removeValue(forKey: ObjectIdentifier(download)) { ui?.downloadDidFinish(file.path) }
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) { files[ObjectIdentifier(download)] = nil }
}
