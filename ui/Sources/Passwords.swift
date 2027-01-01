import LocalAuthentication
import SwiftUI
import UIKit

/// Sign-ins that the user saved. They stay in the Keychain of this device; iOS itself asks for Face ID, Touch ID or the passcode before it gives out a password.
struct Login: Identifiable, Hashable, Codable {
    let host, user: String
    var id: String { host + "\n" + user }
}

enum Passwords {
    private static let service = "solen.passwords"

    /// The same for www.example.com and example.com; other subdomains can belong to other people. Without encryption only devices at home, such as routers.
    static func host(of address: String) -> String? {
        guard let url = URL(string: address), let host = url.host()?.lowercased(), url.scheme == "https" || (url.scheme == "http" && isNear(host)) else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    private static func isNear(_ host: String) -> Bool {
        if host == "localhost" || host.hasSuffix(".local") || host.hasSuffix(".localhost") { return true }
        let parts = host.split(separator: ".").compactMap { Int($0) }
        return parts.count == 4 && host.allSatisfy { $0.isNumber || $0 == "." } && (parts[0] == 10 || parts[0] == 127 || (parts[0] == 192 && parts[1] == 168) || (parts[0] == 172 && (16...31).contains(parts[1])))
    }

    private static func query(_ login: Login) -> [CFString: Any] { [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: login.id] }

    // iOS asks for Face ID even for the name of a protected entry, so the names have an entry of their own.
    private static let names: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "solen.password-names", kSecAttrAccount: "all"]

    static func all() -> [Login] {
        var found: CFTypeRef?
        guard SecItemCopyMatching(names.merging([kSecReturnData: true]) { $1 } as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return [] }
        return (try? JSONDecoder().decode([Login].self, from: data)) ?? []
    }

    private static func keep(_ logins: [Login]) {
        guard let data = try? JSONEncoder().encode(logins.sorted { ($0.host, $0.user) < ($1.host, $1.user) }) else { return }
        SecItemDelete(names as CFDictionary)
        SecItemAdd(names.merging([kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]) { $1 } as CFDictionary, nil)
    }

    /// Without a passcode iOS keeps nothing that only its owner may read.
    static var arePossible: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) }

    static func save(_ login: Login, _ password: String) -> Bool { save([login: password]) == 1 }

    static func save(_ passwords: [Login: String]) -> Int {
        guard arePossible, let guarded = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .userPresence, nil) else { return 0 }
        let saved = passwords.filter { login, password in
            SecItemDelete(query(login) as CFDictionary)
            return SecItemAdd(query(login).merging([kSecValueData: Data(password.utf8), kSecAttrAccessControl: guarded]) { $1 } as CFDictionary, nil) == errSecSuccess
        }
        keep(Array(Set(all()).union(saved.keys)))
        return saved.count
    }

    static func remove(_ gone: [Login]) {
        gone.forEach { SecItemDelete(query($0) as CFDictionary) }
        keep(all().filter { !gone.contains($0) })
    }

    /// iOS asks the user first. `context` lets one answer serve several passwords.
    static func read(_ login: Login, _ context: LAContext = LAContext()) async -> String? {
        var query = query(login)
        query[kSecReturnData] = true
        context.localizedReason = String(format: L("Use the password for %@"), login.host)
        query[kSecUseAuthenticationContext] = context
        let wanted = query as CFDictionary
        return await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                var found: CFTypeRef?
                let result = SecItemCopyMatching(wanted, &found)
                done.resume(returning: result == errSecSuccess ? (found as? Data).flatMap { String(data: $0, encoding: .utf8) } : nil)
            }
        }
    }

    /// The table that Chrome, Safari, Firefox and password managers export. Returns how many were saved.
    static func importTable(_ text: String) -> Int {
        let rows = table(text)
        guard let names = rows.first?.map({ $0.lowercased() }) else { return 0 }
        func column(_ wanted: [String]) -> Int? { names.firstIndex { wanted.contains($0) } }
        guard let site = column(["url", "website", "login_uri", "web site"]), let user = column(["username", "login_username", "user name", "login name"]), let password = column(["password", "login_password"]) else { return 0 }
        var passwords: [Login: String] = [:]
        for row in rows.dropFirst() {
            guard row.count > max(site, user, password), !row[password].isEmpty, let host = host(of: row[site].contains("://") ? row[site].replacingOccurrences(of: "http://", with: "https://") : "https://" + row[site]) else { continue }
            passwords[Login(host: host, user: row[user])] = row[password]
        }
        return save(passwords)
    }

    static func table(_ text: String) -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], cell = "", quoted = false
        let signs = Array(text.replacingOccurrences(of: "\r\n", with: "\n"))
        var index = 0
        while index < signs.count {
            let sign = signs[index]
            if quoted {
                if sign != "\"" { cell.append(sign) } else if index + 1 < signs.count, signs[index + 1] == "\"" { cell.append("\""); index += 1 } else { quoted = false }
            } else if sign == "\"" { quoted = true } else if sign == "," { row.append(cell); cell = "" } else if sign == "\n" {
                row.append(cell); rows.append(row); row = []; cell = ""
            } else { cell.append(sign) }
            index += 1
        }
        if !cell.isEmpty || !row.isEmpty { row.append(cell); rows.append(row) }
        return rows
    }
}

/// Watches the page in front for a sign-in form: offers a saved password, and offers to save what the user typed.
@MainActor final class LoginWatcher {
    private struct Typed: Equatable { let host, user, password: String }
    private weak var tab: Tab?
    private var address = ""
    /// The document that showed the form. The address of the tab alone is no proof: it can name a page that never opened.
    private var origin = ""
    private var typed: Typed?
    /// Many websites ask for the name on one page and for the password on the next.
    private var lastUser: (host: String, name: String)?
    private var watching: Task<Void, Never>?
    /// The sign-ins that fit the form on the page; empty if there is none.
    var onOffer: ([Login]) -> Void = { _ in }
    /// Whether the page has a form for the user's own details.
    var onDetails: (Bool) -> Void = { _ in }
    /// Ask whether to save; the answer runs the closure.
    var onSave: (Login, @escaping () -> Void) -> Void = { _, _ in }
    var onProblem: (String) -> Void = { _ in }

    /// Another page is in front, or it finished loading.
    func look(at tab: Tab?) {
        if tab === self.tab, tab?.address == address, watching != nil { return }
        watching?.cancel()
        watching = nil
        if self.tab !== tab { typed = nil; lastUser = nil } else { settle() }
        self.tab = tab
        address = tab?.address ?? ""
        origin = ""
        onOffer([])
        onDetails(false)
        guard let tab, tab.canRunScripts, !tab.loading, tab.failure == 0, !tab.crashed, let host = Passwords.host(of: address) else { return }
        watching = Task { [weak self] in
            var offered = false
            while !Task.isCancelled {
                let form = await tab.run(Self.find) as? [String: Any] ?? [:]
                guard let self, !Task.isCancelled else { return }
                let origin = form["origin"] as? String ?? ""
                let details = form["details"] as? Bool == true && Passwords.host(of: origin) == host && tab.failure == 0
                if details { self.origin = origin }
                onDetails(details)
                if form["there"] as? Bool == true, Passwords.host(of: origin) == host, tab.failure == 0 {
                    self.origin = origin
                    if !offered { offered = true; onOffer(Passwords.all().filter { $0.host == host }) }
                    note(form, host)
                } else if offered {
                    // The form is gone without a new address: the page signed in by itself.
                    offered = false
                    onOffer([])
                    settle()
                }
                // The page answers when the user does something in a field or the form goes away. Until then nothing runs.
                let changed = await tab.run(Self.change) as? Bool == true
                if Task.isCancelled { return }
                // The document is gone; the next one calls look(at:).
                if !changed { return watching = nil }
            }
        }
    }

    private func note(_ form: [String: Any], _ host: String) {
        if let user = form["user"] as? String, !user.isEmpty { lastUser = (host, user) }
        let password = form["password"] as? String ?? ""
        // Solen filled it, or the user emptied it. A page that empties it by itself is signing in.
        if form["filled"] as? Bool == true || (password.isEmpty && form["emptied"] as? Bool == true) { typed = nil; return }
        guard !password.isEmpty else { return }
        // While keys are pressed nothing counts; a part of a password would be worse than none.
        typed = form["busy"] as? Bool == true ? nil : Typed(host: host, user: lastUser.flatMap { $0.host == host ? $0.name : nil } ?? "", password: password)
    }

    private func settle() {
        guard let typed, let tab, !tab.isPrivate, Passwords.arePossible else { self.typed = nil; return }
        self.typed = nil
        onSave(Login(host: typed.host, user: typed.user)) { [weak self] in
            if !Passwords.save(Login(host: typed.host, user: typed.user), typed.password) { self?.onProblem(L("The password could not be saved.")) }
        }
    }

    func fill(_ login: Login) async {
        guard let tab, Passwords.host(of: origin) == login.host, let password = await Passwords.read(login),
              // The page may have changed while iOS asked; the script itself looks at the document it is in.
              tab === self.tab, Passwords.host(of: origin) == login.host,
              let data = try? JSONSerialization.data(withJSONObject: [origin, login.user, password]), let values = String(data: data, encoding: .utf8) else { return }
        typed = nil
        _ = await tab.run("(\(Self.put))(...\(values))")
    }

    func fillDetails() async {
        guard let tab, !origin.isEmpty, let data = try? JSONSerialization.data(withJSONObject: [origin, Details.saved.values] as [Any]), let values = String(data: data, encoding: .utf8) else { return }
        _ = await tab.run("(\(Details.put))(...\(values))")
    }

    // With several password fields a page changes a password: the new one counts, not the current one.
    private static let field = """
    const seen = e => { const box = e.getBoundingClientRect(); return box.width > 20 && box.height > 8 && !e.disabled && getComputedStyle(e).visibility !== 'hidden'; };
      const secrets = [...document.querySelectorAll('input[type=password]')].filter(seen), others = secrets.filter(e => !/current-password/.test(e.autocomplete));
      const twice = secrets.find((e, i) => e.value && secrets.some((o, k) => k > i && o.value === e.value));
      const secret = secrets.length < 2 ? secrets[0] : others.find(e => /new-password/.test(e.autocomplete)) ?? twice ?? (secrets.length > 2 ? secrets[1] : others.at(-1) ?? secrets[0]);
      const names = [...(secret?.form ?? document).querySelectorAll('input')].filter(e => ['text', 'email', 'tel', 'url', ''].includes(e.type) && seen(e));
      const before = secret ? names.filter(e => e.compareDocumentPosition(secret) & 4) : [];
      const name = names.find(e => /username|email/.test(e.autocomplete)) ?? before.at(-1);
    """
    private static let find = """
    (() => { \(field)
      \(Details.fields)
      if (!globalThis.solenKeys) { globalThis.solenKeys = { at: -1e9 }; addEventListener('input', e => { if (e.isTrusted && e.target?.type === 'password') solenKeys = { at: performance.now(), empty: !e.target.value }; }, true); }
      const origin = location.origin; let details = false; try { details = !!detailFields(); } catch {}
      if (!secret && !(name && /username/.test(name.autocomplete))) return { there: false, origin, details };
      const password = secret?.value ?? '';
      return { there: true, origin, details, user: name?.value ?? '', password, filled: !!password && globalThis.solenFilled === password, busy: performance.now() - solenKeys.at < 150, emptied: solenKeys.empty === true };
    })()
    """
    private static let change = """
    new Promise(done => { \(field)
      globalThis.solenStop?.();
      const box = secret ?? name; let timer, watch;
      const end = () => { solenStop(); done(true); }, soon = time => { clearTimeout(timer); timer = setTimeout(end, time); };
      const typed = e => { if (e.target?.matches?.('input')) soon(200); };
      // Sending the form counts at once, even right after the last key.
      const sent = e => { if (e.type === 'keydown' && e.key !== 'Enter' || !globalThis.solenKeys) return; solenKeys.at = -1e9; end(); };
      const focused = e => { if (e.target !== box && e.target?.matches?.('input, select, textarea')) soon(50); };
      const events = [['input', typed], ['focusin', focused], ['submit', sent], ['keydown', sent]];
      for (const [kind, act] of events) addEventListener(kind, act, true);
      if (box) {
        let waiting = false;
        watch = new MutationObserver(() => { if (waiting) return; waiting = true; setTimeout(() => { waiting = false; if (!box.isConnected || !seen(box)) end(); }, 300); });
        watch.observe(document, { subtree: true, childList: true, attributes: true, attributeFilter: ['class', 'style', 'hidden', 'disabled'] });
      }
      globalThis.solenStop = () => { clearTimeout(timer); watch?.disconnect(); for (const [kind, act] of events) removeEventListener(kind, act, true); };
    })
    """
    private static let put = """
    (origin, user, password) => { if (location.origin !== origin) return; \(field)
      const target = secrets.find(e => /current-password/.test(e.autocomplete)) ?? secrets[0];
      const set = (e, value) => { if (!e) return; e.focus(); Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set.call(e, value);
        for (const kind of ['input', 'change']) e.dispatchEvent(new Event(kind, { bubbles: true })); };
      if (user) set(name, user); globalThis.solenFilled = password; set(target, password); }
    """
}

// MARK: Screens

/// Asks whether a sign-in is to be kept, in the same way as the question for an extension.
struct SaveLogin: View {
    let login: Login
    let icon: UIImage?
    let done: (Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var answered = false

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 14) {
                Icon(image: icon, name: login.host, size: 60)
                Text(L("Save Password?")).font(.title3.bold())
                VStack(spacing: 4) {
                    Text(login.host).font(.headline).lineLimit(1).truncationMode(.middle)
                    if !login.user.isEmpty { Text(login.user).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
                }
                Label(L("It stays on this device, behind Face ID, Touch ID or the passcode."), systemImage: "lock.fill").font(.footnote).foregroundStyle(.secondary)
            }
            .padding(24)
            .frame(maxHeight: .infinity)
            HStack(spacing: 12) {
                Button { answer(false) } label: { Text(L("Not Now")).frame(maxWidth: .infinity) }.buttonStyle(.bordered)
                Button { answer(true) } label: { Text(L("Save")).frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
            .padding([.horizontal, .bottom], 20)
        }
        .onDisappear { if !answered { done(false) } }
    }

    private func answer(_ yes: Bool) {
        answered = true
        done(yes)
        dismiss()
    }
}

/// Floats beside the bar while a page asks for a password that Solen knows.
struct LoginOffer: View {
    var logins: [Login] = []
    var details = false
    let fill: (Login?) -> Void
    var body: some View {
        if let first = logins.first {
            Group {
                if logins.count == 1 { Button { fill(first) } label: { label(first.user) } } else {
                    Menu { ForEach(logins) { login in Button(login.user.isEmpty ? login.host : login.user) { fill(login) } } } label: { label(L("Passwords")) }
                }
            }
            .buttonStyle(.glass)
        } else if details {
            Button { fill(nil) } label: { Label(L("Fill In My Details"), systemImage: "person.text.rectangle").lineLimit(1).padding(.vertical, 4) }.buttonStyle(.glass)
        }
    }
    private func label(_ text: String) -> some View { Label(text.isEmpty ? L("Password") : text, systemImage: "key.fill").lineLimit(1).padding(.vertical, 4) }
}

struct PasswordList: View {
    /// Nil where the list is a page of something that has a button of its own.
    var close: (() -> Void)?
    @State private var logins = Passwords.all()
    @State private var search = ""
    @State private var shown: [Login: String] = [:]
    @State private var importing = false
    @State private var note: String?
    @Environment(\.scenePhase) private var phase
    private var found: [Login] { search.isEmpty ? logins : logins.filter { $0.host.localizedCaseInsensitiveContains(search) || $0.user.localizedCaseInsensitiveContains(search) } }

    var body: some View {
        List {
            Section {
                ForEach(found) { login in
                    HStack(spacing: 12) {
                        Icon(image: Icons.image(for: "https://" + login.host), name: login.host, size: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(login.host).lineLimit(1)
                            Text(shown[login] ?? login.user).font(shown[login] == nil ? .caption : .caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                        }
                        Spacer(minLength: 0)
                        Button(L(shown[login] == nil ? "Show Password" : "Hide Password"), systemImage: shown[login] == nil ? "eye" : "eye.slash") {
                            if shown[login] != nil { shown[login] = nil } else { Task { shown[login] = await Passwords.read(login) } }
                        }
                        .labelStyle(.iconOnly).buttonStyle(.borderless).frame(width: 36, height: 36)
                    }
                }
                .onDelete { offsets in
                    Passwords.remove(offsets.map { found[$0] })
                    logins = Passwords.all()
                }
            } footer: { if !logins.isEmpty { Text(L("Passwords stay on this device, protected by its passcode.")) } }
        }
        .searchable(text: $search)
        .overlay { if logins.isEmpty { ContentUnavailableView(L("No passwords yet"), systemImage: "key", description: Text(L("Solen offers to save a password when you sign in. You can also import the file that another browser exports."))) } }
        .navigationTitle(L("Passwords"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { Button(L("Import from a File"), systemImage: "square.and.arrow.down") { importing = true } }
            if let close { ToolbarItem(placement: .confirmationAction) { Button(L("Done"), action: close) } }
        }
        .choosesFile($importing, [.commaSeparatedText]) { file in
            let count = (try? Data(contentsOf: file)).map { Passwords.importTable(String(decoding: $0, as: UTF8.self)) } ?? 0
            logins = Passwords.all()
            note = count > 0 ? String(format: L("%d passwords imported. Delete the file now; anyone can read it."), count) : L("There are no passwords in this file, or this device has no passcode.")
        }
        .alert(note ?? "", isPresented: Binding(get: { note != nil }, set: { if !$0 { note = nil } })) { Button(L("OK")) {} }
        .onChange(of: phase) { _, now in if now != .active { shown = [:] } }
    }
}
