import Security
import SwiftUI
import UniformTypeIdentifiers

/// Fast mode: Solen compiles scripts and signs the result on this device with the user's certificate (app/signed_code.c).
/// Here the user chooses the certificate; the launcher uses it the next time Solen starts.
enum FastMode {
    enum Choice: String { case liveContainer = "livecontainer", own, none }
    /// What the launcher found at this start; nil when the engine cannot do it.
    enum State: String { case off, on, failed, early }
    enum Problem: Error { case unreadable, password, noKey, expired, otherTeam, otherCertificate, notSaved }

    static let state = ProcessInfo.processInfo.environment["SOLEN_FAST_MODE"].flatMap(State.init(rawValue:))
    /// Nil until the user was asked.
    static var choice: Choice? {
        get { UserDefaults.standard.string(forKey: "SolenFastMode").flatMap(Choice.init(rawValue:)) }
        set { UserDefaults.standard.set(newValue?.rawValue, forKey: "SolenFastMode"); needsRestart = true; UserDefaults.standard.removeObject(forKey: "SolenFastModeTold") }
    }
    /// The choice was changed after this start.
    private(set) static var needsRestart = false

    // MARK: LiveContainer

    private static let container = NSClassFromString("LCSharedUtils") as AnyObject as? NSObjectProtocol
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
        let options = [kSecImportExportPassphrase: password, kSecImportToMemoryOnly: true] as [CFString: Any]
        switch SecPKCS12Import(file as CFData, options as CFDictionary, &found) {
        case errSecSuccess: break
        case errSecAuthFailed, errSecPkcs12VerifyFailure: throw .password
        default: throw .unreadable
        }
        guard let entry = (found as? [[String: Any]])?.first, let any = entry[kSecImportItemIdentity as String] else { throw .noKey }
        var certificate: SecCertificate?
        SecIdentityCopyCertificate(any as! SecIdentity, &certificate)
        guard let certificate else { throw .noKey }
        if let end = SecCertificateCopyNotValidAfterDate(certificate) as Date?, end < .now { throw .expired }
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

    /// Asks SideStore for the certificate, which answers with the link above.
    static let sideStore = URL(string: "sidestore://certificate?callback_template=solen%3A%2F%2Fcertificate%3Fcert%3D%24%28BASE64_CERT%29%26password%3D%24%28PASSWORD%29")!

    /// Three starts that end early switch fast mode off for once. Leaving the app is not such an end.
    static func watch() {
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            try? FileManager.default.removeItem(at: .cachesDirectory.appending(path: "solen-signing-trial"))
        }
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
        case .otherCertificate: L("Solen is signed with a newer certificate than this one. Use the current one.")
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

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: ready ? "checkmark.circle.fill" : "bolt.fill")
                    .font(.system(size: 52)).foregroundStyle(.tint).frame(height: 72).contentTransition(.symbolEffect(.replace))
                Text(ready ? L("Fast mode is ready") : L("Set Up Fast Mode")).font(.largeTitle.bold())
                Text(ready ? L("It starts the next time you open Solen.") : L("Websites with much JavaScript run several times faster. For this, Solen signs the code it compiles with the certificate your apps are signed with."))
                    .foregroundStyle(.secondary)
                if !ready {
                    Label(L("The certificate stays on this device and is used only to sign Solen’s own code."), systemImage: "lock.fill").font(.footnote).foregroundStyle(.secondary)
                }
                if let problem { Label(problem.text, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
            }
            .multilineTextAlignment(.center)
            .padding(28)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 10) { if ready { finished } else { choices } }
                .controlSize(.extraLarge).buttonBorderShape(.capsule).padding(20).frame(maxWidth: 480)
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.pkcs12]) { result in
            guard case let .success(url) = result else { return }
            let open = url.startAccessingSecurityScopedResource()
            defer { if open { url.stopAccessingSecurityScopedResource() } }
            file = try? Data(contentsOf: url)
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
            // SideStore answers the app that owns the link, which inside LiveContainer is not Solen.
            if !FastMode.insideLiveContainer { wide(L("Get It from SideStore")) { openURL(FastMode.sideStore) } }
        }
        if first { Button(L("Continue Without Fast Mode")) { FastMode.choose(.none); done() }.buttonStyle(.plain).foregroundStyle(.secondary).frame(height: 44) }
    }

    @ViewBuilder private var finished: some View {
        wide(L("Close Solen Now"), prominent: true) { exit(0) }
        wide(L("Later"), action: done)
    }

    @ViewBuilder private func wide(_ title: String, prominent: Bool = false, action: @escaping () -> Void) -> some View {
        let button = Button(action: action) { Text(title).frame(maxWidth: .infinity) }
        if prominent { button.buttonStyle(.glassProminent) } else { button.buttonStyle(.glass) }
    }

    private func importFile() {
        guard let file else { return }
        do throws(FastMode.Problem) { try FastMode.use(file, password: password); problem = nil; withAnimation { ready = true } } catch { problem = error }
        self.file = nil
        password = ""
    }
}

extension Notification.Name { static let fastModeReady = Notification.Name("SolenFastModeReady") }

/// The part of the settings.
struct FastModeSettings: View {
    @State private var choice = FastMode.choice
    @State private var settingUp = false

    var body: some View {
        if let state = FastMode.state {
            Section {
                if choice == nil || choice == FastMode.Choice.none {
                    Button(L("Set Up Fast Mode"), systemImage: "bolt") { settingUp = true }
                } else {
                    LabeledContent { Text(FastMode.needsRestart ? L("After a restart") : state == .on ? L("On") : L("Not working")) } label: { Label(L("Fast Mode"), systemImage: "bolt.fill") }
                    Button(L("Change Certificate")) { settingUp = true }
                    Button(L("Turn Off Fast Mode"), role: .destructive) { FastMode.choose(.none); choice = FastMode.choice }
                }
            } footer: {
                if FastMode.needsRestart { Text(L("The change applies the next time Solen starts.")) } else if let why = FastMode.trouble { Text(why) } else {
                    Text(L("Solen compiles scripts and signs the result with your certificate, only on this device."))
                }
            }
            .sheet(isPresented: $settingUp, onDismiss: { choice = FastMode.choice }) {
                NavigationStack {
                    FastModeSetup(first: false) { settingUp = false }
                        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(L("Done")) { settingUp = false } } }
                }
            }
        }
    }
}

extension FastMode {
    /// Why fast mode is chosen but off at this start.
    static let trouble: String? = {
        guard let choice, choice != .none, let state, state != .on else { return nil }
        if state == .early { return L("Solen ended early several times with fast mode, so it is off until the next start.") }
        if let problem = problem() { return problem.text }
        if choice == .liveContainer { return liveContainerHasCertificate ? L("LiveContainer’s certificate no longer works. Renew it in LiveContainer’s settings.") : L("LiveContainer has no certificate any more. Import it in LiveContainer’s settings.") }
        return L("iOS did not accept the signature. The app may have been signed with another certificate since.")
    }()
}

extension BrowserController {
    /// The first start; later only what went wrong with fast mode, once.
    func greet() {
        if !UserDefaults.standard.bool(forKey: "SolenWelcomed") {
            let welcome = UIHostingController(rootView: Welcome { [weak self] in
                UserDefaults.standard.set(true, forKey: "SolenWelcomed")
                self?.dismiss(animated: true)
            })
            welcome.modalPresentationStyle = .overFullScreen
            present(welcome, animated: false)
            return
        }
        guard let state = FastMode.state else { return }
        FastMode.watch()
        // An update brought an engine that can do it.
        if FastMode.choice == nil { return showFastMode(first: true) }
        guard let why = FastMode.trouble else { return UserDefaults.standard.removeObject(forKey: "SolenFastModeTold") }
        guard UserDefaults.standard.string(forKey: "SolenFastModeTold") != why else { return }
        UserDefaults.standard.set(why, forKey: "SolenFastModeTold")
        ask(L("Fast mode is off"), why, accept: state == .early ? L("OK") : L("Change Certificate"), refuse: L("Not Now")) { [weak self] accepted, _ in
            if accepted, state != .early { self?.showFastMode(first: false) }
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
