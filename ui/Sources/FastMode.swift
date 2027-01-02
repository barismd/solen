import Security
import SwiftUI
import UniformTypeIdentifiers

/// Fast mode: Solen compiles scripts and signs the result on this device with the user's certificate (app/signed_code.c).
/// Here the user chooses the certificate; the launcher uses it the next time Solen starts.
enum FastMode {
    static let needsCertificate = getenv("SOLEN_DIRECT") == nil
    static var directNote: String { L("Solen compiles scripts on this device. This installation needs no certificate.") }
    enum Choice: String { case liveContainer = "livecontainer", own, none }
    /// What the launcher found; nil when the engine cannot do it.
    enum State: String { case off, on, failed, early, stopped, restarted }
    enum Problem: Error { case unreadable, password, noKey, expired, otherTeam, otherCertificate, notSaved }

    /// Read again each time: it can stop later.
    static var state: State? { getenv("SOLEN_FAST_MODE").flatMap { State(rawValue: String(cString: $0)) } }
    /// Nil until the user was asked.
    static var choice: Choice? {
        get { UserDefaults.standard.string(forKey: "SolenFastMode").flatMap(Choice.init(rawValue:)) }
        set { UserDefaults.standard.set(newValue?.rawValue, forKey: "SolenFastMode"); needsRestart = true; UserDefaults.standard.removeObject(forKey: "SolenFastModeTold") }
    }
    /// The choice was changed after this start.
    private(set) static var needsRestart = false

    // MARK: LiveContainer

    /// Not `NSClassFromString(…) as AnyObject`: that makes an NSNull of "no such class", and every app would be inside LiveContainer.
    private static let container = NSClassFromString("LCSharedUtils").flatMap { $0 as AnyObject as? NSObjectProtocol }
    static var insideLiveContainer: Bool { container != nil }
    /// LiveContainer has a certificate of its own, for its “JIT-less” mode.
    static var liveContainerHasCertificate: Bool {
        let name = Selector(("appGroupID"))
        guard let container, container.responds(to: name), let group = container.perform(name)?.takeUnretainedValue() as? String else { return false }
        return [UserDefaults(suiteName: group), .standard].contains { $0?.object(forKey: "LCCertificateData") != nil }
    }

    // MARK: An own certificate

    /// Checks a .p12 file, and keeps it in the Keychain of this device if Solen can sign with it.
    static func use(_ file: Data, password: String) throws(Problem) {
        try check(file, password)
        guard save(file, "certificate"), save(Data(password.utf8), "password") else { throw .notSaved }
        choice = .own
    }

    /// Also deletes the own certificate and its password.
    static func choose(_ other: Choice) { SecItemDelete(item(nil) as CFDictionary); choice = other }

    private static func check(_ file: Data, _ password: String) throws(Problem) {
        var found: CFArray?
        var options = [kSecImportExportPassphrase: password] as [CFString: Any]
        if #available(iOS 18, *) { options[kSecImportToMemoryOnly] = true }  // Before, iOS never did anything else.
        switch SecPKCS12Import(file as CFData, options as CFDictionary, &found) {
        case errSecSuccess: break
        case errSecAuthFailed, errSecPkcs12VerifyFailure: throw .password
        default: throw .unreadable
        }
        guard let entry = (found as? [[String: Any]])?.first, let any = entry[kSecImportItemIdentity as String] else { throw .noKey }
        var certificate: SecCertificate?
        SecIdentityCopyCertificate(any as! SecIdentity, &certificate)
        guard let certificate else { throw .noKey }
        if let end = end(of: certificate), end < .now { throw .expired }
        if let team = ProcessInfo.processInfo.environment["SOLEN_TEAM"], let units = units(of: certificate), !units.contains(team) { throw .otherTeam }
        // Apple refuses the older certificate of a team as soon as a new one replaced it.
        if let signature = appSignature, signature.range(of: SecCertificateCopyData(certificate) as Data) == nil { throw .otherCertificate }
    }

    /// Whether the saved certificate still fits, for telling the user why fast mode stopped.
    static func problem() -> Problem? {
        guard choice == .own else { return nil }
        guard let file = load("certificate"), let password = load("password") else { return .unreadable }
        do throws(Problem) { try check(file, String(decoding: password, as: UTF8.self)) } catch { return error }
        return nil
    }

    private static func end(of certificate: SecCertificate) -> Date? {
        if #available(iOS 18, *) { return SecCertificateCopyNotValidAfterDate(certificate) as Date? }
        typealias Function = @convention(c) (SecCertificate) -> CFAbsoluteTime
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "SecCertificateNotValidAfter") else { return nil }
        let end = unsafeBitCast(symbol, to: Function.self)(certificate)
        return end == 0 ? nil : Date(timeIntervalSinceReferenceDate: end)
    }

    private static func units(of certificate: SecCertificate) -> [String]? {
        typealias Function = @convention(c) (SecCertificate) -> Unmanaged<CFArray>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "SecCertificateCopyOrganizationalUnit") else { return nil }
        return unsafeBitCast(symbol, to: Function.self)(certificate)?.takeRetainedValue() as? [String]
    }

    /// The signature of the running app, which holds the certificate it was signed with. Inside LiveContainer it is LiveContainer's.
    private static let appSignature: Data? = {
        typealias Function = @convention(c) (Int32, UInt32, UnsafeMutableRawPointer, Int) -> Int32
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "csops") else { return nil }
        var data = Data(count: 4 << 20)
        let size = data.count
        let status = data.withUnsafeMutableBytes { unsafeBitCast(symbol, to: Function.self)(getpid(), 10, $0.baseAddress!, size) }  // CS_OPS_BLOB
        // Without Apple's own certificate in it, iOS left the signature out.
        return status == 0 && data.range(of: Data("Apple Worldwide Developer Relations".utf8)) != nil ? data : nil
    }()

    private static func item(_ part: String?) -> [CFString: Any] {
        var item: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "solen.fast-mode"]
        item[kSecAttrAccount] = part
        return item
    }

    private static func save(_ data: Data, _ part: String) -> Bool {
        SecItemDelete(item(part) as CFDictionary)
        let more: [CFString: Any] = [kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        return SecItemAdd(item(part).merging(more) { $1 } as CFDictionary, nil) == errSecSuccess
    }

    private static func load(_ part: String) -> Data? {
        var found: CFTypeRef?
        SecItemCopyMatching(item(part).merging([kSecReturnData: true]) { $1 } as CFDictionary, &found)
        return found as? Data
    }

    // MARK: Links

    /// solen://certificate?cert=(base64)&password=(text), as SideStore and BariStore send it to LiveContainer.
    static func certificate(in address: String) -> (file: Data, password: String)? {
        guard address.hasPrefix("solen://certificate?"), let items = URLComponents(string: address)?.queryItems, var text = items.first(where: { $0.name == "cert" })?.value else { return nil }
        // Senders differ: “+” arrives as a space, lines may be broken, the end may lack its “=”.
        text = text.replacingOccurrences(of: " ", with: "+").filter { $0.isLetter || $0.isNumber || $0 == "+" || $0 == "/" }
        text += String(repeating: "=", count: (4 - text.count % 4) % 4)
        guard let file = Data(base64Encoded: text), !file.isEmpty else { return nil }
        return (file, items.first { $0.name == "password" }?.value ?? "")
    }

    /// The stores that give the certificate to an app that asks: each puts it into the address it is given and opens that. BariStore can do it since 1.7.6.
    enum Store: String, CaseIterable {
        case sideStore = "SideStore", bariStore = "BariStore"

        var link: URL? {
            let back = FastMode.receiver + "://certificate?cert=$(BASE64_CERT)&password=$(PASSWORD)"
            switch self {
            case .sideStore: return back.addingPercentEncoding(withAllowedCharacters: .alphanumerics).flatMap { URL(string: "sidestore://certificate?callback_template=" + $0) }
            case .bariStore:
                let part = Data(back.utf8).base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
                return URL(string: "ashell://baristore%20open%20sendcertificate." + part)
            }
        }
    }

    /// Whose links reach Solen: for the certificate and for icons on the home screen. Inside LiveContainer the links of the apps in it are
    /// not known to iOS, so LiveContainer itself takes them. There may be several LiveContainers, each with a name of its own.
    static var receiver: String {
        guard insideLiveContainer else { return "solen" }
        let name = NSSelectorFromString("lcAppUrlScheme")
        return (UserDefaults.responds(to: name) ? UserDefaults.perform(name)?.takeUnretainedValue() as? String : nil) ?? "livecontainer"
    }

}

/// Because the user wants it: the launcher does not count it as an early end. Not exit(): it takes the engine apart while its threads still run,
/// and iOS writes a crash report.
func closeSolen() -> Never {
    try? FileManager.default.removeItem(at: .cachesDirectory.appending(path: "solen-early-starts"))
    _exit(0)
}

/// Starts in a row that ended within half a minute, counted by the launcher. It pauses the extensions after two and
/// fast mode after three; after four no page is loaded by itself.
enum EarlyEnds {
    static let count = Int(ProcessInfo.processInfo.environment["SOLEN_EARLY_ENDS"] ?? "") ?? 0
    static var pageIsSuspect: Bool { count >= 4 }
    static var text: String? {
        if count < 2 { return nil }
        if count == 2 { return L("Solen closed twice right after opening. If you have extensions, they are off now. Turn them back on one by one to find the cause.") }
        if count == 3 { return L("Solen closed several times right after opening. Fast mode is off until the next start. Your extensions are off until you switch them on again under Extensions.") }
        return L("Solen closed several times right after opening. Fast mode is off until the next start. Your extensions are off until you switch them on again under Extensions. Your tabs load only when you choose them.")
    }
}

extension FastMode.Problem {
    var text: String {
        switch self {
        case .unreadable: L("This file is not a certificate that Solen can read.")
        case .password: L("The password is wrong.")
        case .noKey: L("The file has no private key. Export the certificate together with its key.")
        case .expired: L("This certificate has expired.")
        case .otherTeam: L("This certificate belongs to another Apple account than the one Solen is signed with.")
        case .otherCertificate: L("Solen is signed with a newer certificate. Use that one instead.")
        case .notSaved: L("The certificate could not be saved in the Keychain.")
        }
    }
}

// MARK: Setting it up

/// Shown at the first start, and from the settings.
struct FastModeSetup: View {
    let first: Bool
    let done: () -> Void
    @Environment(\.openURL) private var openURL
    @State private var choosing = false
    @State private var file: Data?
    @State private var askingPassword = false
    @State private var password = ""
    @State private var problem: FastMode.Problem?
    @State private var ready = false
    @State private var missing: FastMode.Store?

    private func ask(_ store: FastMode.Store) {
        guard let link = store.link else { return }
        openURL(link) { opened in
            missing = opened ? nil : store
            // LiveContainer takes a certificate only while no app runs in it.
            if opened, FastMode.insideLiveContainer { closeSolen() }
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: ready ? "checkmark.circle.fill" : "bolt.fill")
                    .font(.system(size: 52)).foregroundStyle(.tint).frame(height: 72).changesSymbol()
                Text(ready ? L("Fast mode is ready") : L("Set Up Fast Mode")).font(.largeTitle.bold())
                Text(ready ? L("It starts the next time you open Solen.") : L("Websites that use a lot of JavaScript run several times faster. To do this, Solen signs the code it compiles with the same certificate your apps are signed with."))
                    .foregroundStyle(.secondary)
                if !ready {
                    Label(L("The certificate stays on this device and is used only to sign Solen’s own code."), systemImage: "lock.fill").font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if !ready, FastMode.insideLiveContainer, !FastMode.liveContainerHasCertificate {
                    Text(L("A store gives the certificate to LiveContainer, and Solen closes meanwhile. Open Solen again afterwards.")).font(.footnote).foregroundStyle(.secondary)
                }
                if let missing { Label(String(format: L("%@ is not installed."), missing.rawValue), systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                if let problem { Label(problem.text, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
            }
            .multilineTextAlignment(.center)
            .padding(28)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .bouncesOnlyIfNeeded()
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 10) { if ready { finished } else { choices } }
                .largest().buttonBorderShape(.capsule).padding(20).frame(maxWidth: 480)
        }
        // Which type iOS gives a .p12 depends on the other apps on the device, so its content decides: it begins as a sequence of ASN.1.
        .choosesFile($choosing, [.data]) { url in
            file = (try? Data(contentsOf: url, options: .alwaysMapped)).flatMap { $0.first == 0x30 && $0.count < 1 << 20 ? Data(Array($0)) : nil }
            if file == nil { problem = .unreadable } else { password = ""; askingPassword = true }
        }
        .alert(L("Password of the Certificate"), isPresented: $askingPassword) {
            SecureField(L("Password"), text: $password)
            Button(L("Cancel"), role: .cancel) { file = nil }
            Button(L("Import"), action: importFile)
        }
        .onReceive(NotificationCenter.default.publisher(for: .fastModeReady)) { _ in problem = nil; withAnimation { ready = true } }
    }

    @ViewBuilder private var choices: some View {
        if FastMode.liveContainerHasCertificate {
            wide(L("Use LiveContainer’s Certificate"), prominent: true) { FastMode.choose(.liveContainer); withAnimation { ready = true } }
            wide(L("Choose Another Certificate")) { choosing = true }
        } else {
            wide(L("Choose Certificate (.p12)"), prominent: true) { choosing = true }
            ForEach(FastMode.Store.allCases, id: \.self) { store in
                wide(String(format: L("Get It from %@"), store.rawValue)) { ask(store) }
            }
        }
        if first { Button { FastMode.choose(.none); done() } label: { Text(L("Continue Without Fast Mode")).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect) }.buttonStyle(.plain).foregroundStyle(.secondary) }
    }

    @ViewBuilder private var finished: some View {
        wide(L("Close Solen Now"), prominent: true) { closeSolen() }
        wide(L("Later"), action: done)
    }

    private func wide(_ title: String, prominent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).frame(maxWidth: .infinity) }.barButton(prominent: prominent)
    }

    private func importFile() {
        guard let file else { return }
        do throws(FastMode.Problem) { try FastMode.use(file, password: password); problem = nil; withAnimation { ready = true } } catch { problem = error }
        self.file = nil
        password = ""
    }
}

extension Notification.Name { static let fastModeReady = Notification.Name("SolenFastModeReady"), fastModeStopped = Notification.Name("SolenFastModeStopped") }

/// The part of the settings.
struct FastModeSettings: View {
    @State private var choice = FastMode.choice

    var body: some View {
        if let state = FastMode.state {
            Section {
                if FastMode.needsCertificate && (choice == nil || choice == FastMode.Choice.none) {
                    setUp(Label(L("Set Up Fast Mode"), systemImage: "bolt"))
                } else {
                    LabeledContent { Text(FastMode.needsRestart ? L("After a restart") : state == .on ? L("On") : L("Not working")) } label: { Label(L("Fast Mode"), systemImage: "bolt.fill") }
                    if FastMode.needsCertificate {
                        setUp(Text(L("Change Certificate")))
                        Button(L("Turn Off Fast Mode"), role: .destructive) { FastMode.choose(.none); choice = FastMode.choice }
                    }
                }
            } footer: {
                if FastMode.needsRestart { Text(L("The change applies the next time Solen starts.")) } else if let why = FastMode.trouble { Text(why) } else if !FastMode.needsCertificate {
                    Text(FastMode.directNote)
                } else {
                    Text(L("Solen compiles scripts and signs the result with your certificate, only on this device."))
                }
            }
        }
    }

    private func setUp(_ title: some View) -> some View { NavigationLink { Setup().onDisappear { choice = FastMode.choice } } label: { title } }

    /// A page like the others here: a sheet on a row took the settings with it.
    private struct Setup: View {
        @Environment(\.dismiss) private var dismiss
        var body: some View { FastModeSetup(first: false) { dismiss() }.navigationBarTitleDisplayMode(.inline) }
    }
}

extension FastMode {
    /// Why fast mode is chosen but off at this start.
    static var trouble: String? {
        guard !needsCertificate || (choice != nil && choice != Choice.none), let state, state != .on else { return nil }
        if state == .early { return L("Solen closed unexpectedly several times in fast mode, so fast mode is off until the next start.") }
        if !needsCertificate {
            return state == .off ? nil : L("iOS does not let Solen run compiled code, so heavy pages run slower. Turn on Developer Mode, or JIT for apps in your jailbreak, and open Solen again.")
        }
        if let problem = problem() { return problem.text }
        if state == .stopped { return L("iOS stopped accepting the signature, so heavy pages run slower until you restart Solen.") }
        if choice == .liveContainer { return liveContainerHasCertificate ? L("LiveContainer’s certificate no longer works. Renew it in LiveContainer’s settings.") : L("LiveContainer no longer has a certificate. Import it in LiveContainer’s settings.") }
        return L("iOS did not accept the signature. The app may have been signed with another certificate since.")
    }
}

extension BrowserController {
    /// The first start; later only what went wrong with fast mode, once.
    func greet() {
        if !UserDefaults.standard.bool(forKey: "SolenWelcomed") {
            let welcome = UIHostingController(rootView: Welcome(model: model) { [weak self] in
                UserDefaults.standard.set(true, forKey: "SolenWelcomed")
                self?.dismiss(animated: true) {
                    if !FastMode.needsCertificate { self?.greet() }
                }
            })
            welcome.modalPresentationStyle = .overFullScreen
            present(welcome, animated: false)
            return
        }
        NotificationCenter.default.addObserver(forName: .fastModeStopped, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.tell(L("Fast mode is off"), FastMode.trouble ?? "") }
        }
        if FastMode.state == .restarted {
            // The certificate stays, and the setting says what is so.
            UserDefaults.standard.set(FastMode.Choice.none.rawValue, forKey: "SolenFastMode")
            return tell(L("Fast mode is off"), L("Your device restarted while Solen was opening in fast mode, so fast mode is off now. You can turn it on again in the settings."))
        }
        if let why = EarlyEnds.text { return tell(L("Solen Kept Closing"), why) }
        guard let state = FastMode.state else { return }
        // An update brought an engine that can do it.
        if FastMode.needsCertificate, FastMode.choice == nil { return showFastMode(first: true) }
        guard let why = FastMode.trouble else { return UserDefaults.standard.removeObject(forKey: "SolenFastModeTold") }
        guard UserDefaults.standard.string(forKey: "SolenFastModeTold") != why else { return }
        UserDefaults.standard.set(why, forKey: "SolenFastModeTold")
        if !FastMode.needsCertificate || state == .early { return tell(L("Fast mode is off"), why) }
        ask(L("Fast mode is off"), why, accept: L("Change Certificate"), refuse: L("Not Now")) { [weak self] accepted, _ in
            if accepted { self?.showFastMode(first: false) }
        }
    }

    func showFastMode(first: Bool) {
        let screen = UIHostingController(rootView: FastModeSetup(first: first) { [weak self] in self?.dismiss(animated: true) })
        screen.modalPresentationStyle = first && !isWide ? .fullScreen : .formSheet
        screen.isModalInPresentation = first
        presentOnTop(screen)
    }

    /// Another app, or a page, sent a certificate.
    func receive(_ certificate: (file: Data, password: String)) {
        ask(L("Use this certificate for fast mode?"), L("Another app sent it to Solen. Accept it only if you just asked for it."), accept: L("Import"), refuse: L("Cancel")) { [weak self] accepted, _ in
            guard accepted else { return }
            do throws(FastMode.Problem) {
                try FastMode.use(certificate.file, password: certificate.password)
                NotificationCenter.default.post(name: .fastModeReady, object: nil)
                self?.showNote(L("Fast mode is ready") + ". " + L("It starts the next time you open Solen."))
            } catch { self?.showNote(error.text) }
        }
    }
}
