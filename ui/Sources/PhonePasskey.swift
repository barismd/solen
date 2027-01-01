import CommonCrypto
import CoreBluetooth
import CryptoKit
import SwiftUI

/// Passkeys of another device: a phone or tablet reads a code from the screen, and its own system asks there and signs, on an iPhone
/// with those in iCloud Keychain. FIDO calls it hybrid transport; this follows Chromium's `device/fido/cable`.
///
/// The code holds a secret. The phone proves with a Bluetooth signal that it is near, which also says at which server on the internet
/// it waits. Everything that goes over that server is encrypted between the two devices.
@MainActor @Observable final class PhonePasskey: NSObject {
    enum Step { case off, denied, waiting, connecting, onPhone, failed }
    private(set) var step = Step.waiting
    private(set) var code: UIImage?

    @ObservationIgnored private let request: Passkeys.Request
    @ObservationIgnored private let kind: String
    @ObservationIgnored private var secret = Data()
    @ObservationIgnored private var key = P256.KeyAgreement.PrivateKey()
    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var talk: Task<Void, Never>?
    @ObservationIgnored private var done: ((String?) -> Void)?

    init(_ kind: String, _ request: Passkeys.Request, done: @escaping (String?) -> Void) {
        self.kind = kind
        self.request = request
        self.done = done
        super.init()
        start()
    }

    /// Every try has a code of its own.
    func start() {
        talk?.cancel()
        secret = Data((0..<16).map { _ in UInt8.random(in: 0...255) })
        key = P256.KeyAgreement.PrivateKey()
        code = Self.picture(of: address)
        if let central { step = .waiting; centralManagerDidUpdateState(central) } else { central = CBCentralManager(delegate: self, queue: .main) }
    }

    func finish(_ answer: String?) {
        talk?.cancel()
        if central?.state == .poweredOn { central?.stopScan() }
        central = nil
        done?(answer)
        done = nil
    }

    // MARK: The code

    private var address: String {
        let content = CBOR.map([(.int(0), .bytes(key.publicKey.compressedRepresentation)), (.int(1), .bytes(secret)), (.int(2), .int(2)), (.int(3), .int(Int(Date.now.timeIntervalSince1970))),
                                (.int(4), .bool(false)), (.int(5), .text(kind == "create" ? "mc" : "ga"))]).data
        let widths = [0, 3, 5, 8, 10, 13, 15, 17]
        return "FIDO:/" + stride(from: 0, to: content.count, by: 7).map { start -> String in
            let part = content[start..<min(start + 7, content.count)], number = String(part.reversed().reduce(UInt64(0)) { $0 << 8 | UInt64($1) })
            return String(repeating: "0", count: widths[part.count] - number.count) + number
        }.joined()
    }

    /// Drawn with round corners. What a camera looks for stays: the dark and light places and the three squares.
    private static func picture(of text: String) -> UIImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        guard let image = filter.outputImage else { return nil }
        // One pixel for each place, with a light edge around them.
        let size = Int(image.extent.width), side = size - 2
        var pixels = [UInt8](repeating: 255, count: size * size * 4)
        CIContext().render(image, toBitmap: &pixels, rowBytes: size * 4, bounds: image.extent, format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        func isDark(_ x: Int, _ y: Int) -> Bool { x >= 0 && y >= 0 && x < side && y < side && pixels[((y + 1) * size + x + 1) * 4] < 128 }
        let unit = 12.0
        return UIGraphicsImageRenderer(size: CGSize(width: Double(side) * unit, height: Double(side) * unit)).image { _ in
            UIColor.black.setFill()
            let corners = [(0, 0), (side - 7, 0), (0, side - 7)]
            for (x, y) in corners {
                let place = CGRect(x: Double(x) * unit, y: Double(y) * unit, width: 7 * unit, height: 7 * unit)
                let ring = UIBezierPath(roundedRect: place, cornerRadius: 2 * unit)
                ring.append(UIBezierPath(roundedRect: place.insetBy(dx: unit, dy: unit), cornerRadius: 1.2 * unit))
                ring.usesEvenOddFillRule = true
                ring.fill()
                UIBezierPath(roundedRect: place.insetBy(dx: 2 * unit, dy: 2 * unit), cornerRadius: 0.8 * unit).fill()
            }
            for y in 0..<side {
                for x in 0..<side where isDark(x, y) && !corners.contains(where: { (0..<7).contains(x - $0.0) && (0..<7).contains(y - $0.1) }) {
                    let left = isDark(x - 1, y), right = isDark(x + 1, y), above = isDark(x, y - 1), below = isDark(x, y + 1)
                    var round: UIRectCorner = []
                    if !left, !above { round.insert(.topLeft) }
                    if !right, !above { round.insert(.topRight) }
                    if !left, !below { round.insert(.bottomLeft) }
                    if !right, !below { round.insert(.bottomRight) }
                    UIBezierPath(roundedRect: CGRect(x: Double(x) * unit, y: Double(y) * unit, width: unit, height: unit), byRoundingCorners: round, cornerRadii: CGSize(width: unit / 2, height: unit / 2)).fill()
                }
            }
        }
    }

    /// The values that both devices make of the secret in the code.
    private func derived(_ number: UInt8, salt: Data = Data(), count: Int) -> Data { hkdf(secret, salt: salt, info: Data([number, 0, 0, 0]), count: count) }


    // MARK: Near

    /// What the signal of the phone says, if it answers this code.
    private func read(_ signal: Data) -> Data? {
        let keys = derived(1, count: 64), hidden = signal.prefix(16)
        guard signal.count >= 20, Data(HMAC<SHA256>.authenticationCode(for: hidden, using: SymmetricKey(data: keys.suffix(32)))).prefix(4) == signal.dropFirst(16).prefix(4) else { return nil }
        var plain = [UInt8](repeating: 0, count: 16), count = 0
        let result = CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionECBMode), [UInt8](keys.prefix(32)), 32, nil, [UInt8](hidden), 16, &plain, 16, &count)
        return result == kCCSuccess && count == 16 && plain[0] == 0 ? Data(plain) : nil
    }

    private static func server(_ number: UInt16) -> String? {
        guard number > 255 else { return number < 2 ? ["cable.ua5v.com", "cable.auth.com"][Int(number)] : nil }
        let hash = SHA256.hash(data: Data("caBLEv2 tunnel server domain".utf8) + Data([UInt8(number & 255), UInt8(number >> 8), 0]))
        var rest = hash.prefix(8).reversed().reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        let end = ["com", "org", "net", "info"][Int(rest & 3)], letters = Array("abcdefghijklmnopqrstuvwxyz234567")
        rest >>= 2
        var name = ""
        while rest != 0 { name.append(letters[Int(rest & 31)]); rest >>= 5 }
        return "cable.\(name).\(end)"
    }

    // MARK: The conversation

    private func connect(_ signal: Data) {
        step = .connecting
        talk = Task {
            do {
                let answer = try await converse(signal)
                if !Task.isCancelled { finish(answer) }
            } catch {
                if !Task.isCancelled { step = .failed }
            }
        }
    }

    private struct Broken: Error {}

    private func converse(_ signal: Data) async throws -> String? {
        guard let server = Self.server(UInt16(signal[14]) | UInt16(signal[15]) << 8),
              let url = URL(string: "wss://\(server)/cable/connect/\(signal[11..<14].hex)/\(derived(2, count: 16).hex)") else { throw Broken() }
        var opening = URLRequest(url: url)
        opening.setValue("fido.cable", forHTTPHeaderField: "Sec-WebSocket-Protocol")
        opening.setValue("wss://\(server)", forHTTPHeaderField: "Origin")
        let session = URLSession(configuration: .ephemeral), socket = session.webSocketTask(with: opening)
        defer { session.finishTasksAndInvalidate() }
        return try await withTaskCancellationHandler {
            socket.resume()
            func receive() async throws -> Data {
                guard case .data(let data) = try await socket.receive() else { throw Broken() }
                return data
            }
            var hello = Hello(secret: derived(3, salt: signal, count: 32), identity: key)
            try await socket.send(.data(try hello.first()))
            var line = try hello.second(try await receive())
            // First the phone says what it is. Older ones fill that up with zeros and then leave out the kind of each message.
            guard let (about, rest) = CBOR.read(try line.open(try await receive())), about[1] != nil else { throw Broken() }
            let hasKinds = rest.isEmpty
            step = .onPhone
            try await socket.send(.data(try line.close((hasKinds ? Data([1]) : Data()) + question)))
            while true {
                var message = try line.open(try await receive())
                if hasKinds {
                    guard let first = message.first else { throw Broken() }
                    message = Data(message.dropFirst())
                    // It may offer to be remembered.
                    if first == 2 { continue }
                    guard first == 1 else { throw Broken() }
                    try? await socket.send(.data(try line.close(Data([0]))))
                }
                socket.cancel(with: .normalClosure, reason: nil)
                return try answer(message)
            }
        } onCancel: { socket.cancel(with: .goingAway, reason: nil) }
    }

    /// CTAP: authenticatorMakeCredential or authenticatorGetAssertion.
    private var question: Data {
        func keys(_ list: Set<Data>) -> CBOR { .list(list.sorted { $0.lexicographicallyPrecedes($1) }.map { .map([(.text("id"), .bytes($0)), (.text("type"), .text("public-key"))]) }) }
        let hash = CBOR.bytes(Data(SHA256.hash(data: request.clientData)))
        guard kind == "create" else {
            var parts: [(CBOR, CBOR)] = [(.int(1), .text(request.site)), (.int(2), hash)]
            if !request.listed.isEmpty { parts.append((.int(3), keys(request.listed))) }
            parts.append((.int(5), .map([(.text("uv"), .bool(true))])))
            return Data([2]) + CBOR.map(parts).data
        }
        let name = request.name.isEmpty ? request.site : request.name
        var parts: [(CBOR, CBOR)] = [
            (.int(1), hash), (.int(2), .map([(.text("id"), .text(request.site)), (.text("name"), .text(request.site))])),
            (.int(3), .map([(.text("id"), .bytes(request.user)), (.text("name"), .text(name)), (.text("displayName"), .text(name))])),
            (.int(4), .list([.map([(.text("alg"), .int(-7)), (.text("type"), .text("public-key"))])])),
        ]
        if !request.listed.isEmpty { parts.append((.int(5), keys(request.listed))) }
        parts.append((.int(7), .map([(.text("rk"), .bool(true)), (.text("uv"), .bool(true))])))
        return Data([1]) + CBOR.map(parts).data
    }

    private func answer(_ message: Data) throws -> String? {
        guard message.first == 0 else { return message.first == 0x19 ? "InvalidStateError" : nil }
        guard let (content, _) = CBOR.read(Data(message.dropFirst())) else { throw Broken() }
        if kind == "create" {
            guard case .bytes(let data)? = content[2], let made = Passkeys.answer(attesting: data, request) else { throw Broken() }
            return made
        }
        guard case .bytes(let data)? = content[2], case .bytes(let signature)? = content[3] else { throw Broken() }
        var id = request.listed.count == 1 ? request.listed.first : nil, user: Data?
        if case .bytes(let used)? = content[1]?["id"] { id = used }
        if case .bytes(let named)? = content[4]?["id"] { user = named }
        guard let id else { throw Broken() }
        return Passkeys.answer(id, signature: signature, over: data, user: user, request)
    }
}

extension PhonePasskey: @preconcurrency CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            if step == .off || step == .denied { step = .waiting }
            if step == .waiting { central.scanForPeripherals(withServices: [CBUUID(string: "FFF9")], options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]) }
        case .unauthorized: step = .denied
        case .poweredOff: if step == .waiting { step = .off }
        default: break
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        guard step == .waiting, let said = (advertisementData[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data])?[CBUUID(string: "FFF9")], let signal = read(said) else { return }
        central.stopScan()
        connect(signal)
    }
}


// MARK: Encryption

private func hkdf(_ secret: Data, salt: Data, info: Data = Data(), count: Int) -> Data {
    let start = SymmetricKey(data: Data(HMAC<SHA256>.authenticationCode(for: secret, using: SymmetricKey(data: salt.isEmpty ? Data(count: 32) : salt))))
    var whole = Data(), last = Data(), number: UInt8 = 1
    while whole.count < count {
        last = Data(HMAC<SHA256>.authenticationCode(for: last + info + [number], using: start))
        whole += last
        number += 1
    }
    return whole.prefix(count)
}

/// The start of the conversation: Noise_KNpsk0_P256_AESGCM_SHA256. Only who read the code and gave the signal can answer it.
private struct Hello {
    private var chain: Data, hash: Data, key = SymmetricKey(size: .bits256), number: UInt32 = 0
    private let identity: P256.KeyAgreement.PrivateKey, once = P256.KeyAgreement.PrivateKey()

    init(secret: Data, identity: P256.KeyAgreement.PrivateKey) {
        self.identity = identity
        let name = Data("Noise_KNpsk0_P256_AESGCM_SHA256".utf8)
        chain = name + Data(count: 32 - name.count)
        hash = chain
        mix(hash: Data([1]))
        mix(hash: identity.publicKey.x963Representation)
        let parts = hkdf(secret, salt: chain, count: 96)
        chain = Data(parts[0..<32])
        mix(hash: Data(parts[32..<64]))
        use(Data(parts[64..<96]))
    }

    private mutating func mix(hash more: Data) { hash = Data(SHA256.hash(data: hash + more)) }
    private mutating func mix(key more: Data) {
        let parts = hkdf(more, salt: chain, count: 64)
        chain = Data(parts[0..<32])
        use(Data(parts[32..<64]))
    }
    private mutating func use(_ new: Data) { (key, number) = (SymmetricKey(data: new), 0) }
    private mutating func nonce() throws -> AES.GCM.Nonce {
        defer { number += 1 }
        return try AES.GCM.Nonce(data: withUnsafeBytes(of: number.bigEndian) { Data($0) } + Data(count: 8))
    }

    mutating func first() throws -> Data {
        let own = once.publicKey.x963Representation
        mix(hash: own)
        mix(key: own)
        let box = try AES.GCM.seal(Data(), using: key, nonce: nonce(), authenticating: hash)
        mix(hash: box.ciphertext + box.tag)
        return own + box.ciphertext + box.tag
    }

    mutating func second(_ message: Data) throws -> Line {
        let theirs = Data(message.prefix(65)), other = try P256.KeyAgreement.PublicKey(x963Representation: theirs)
        mix(hash: theirs)
        mix(key: theirs)
        for own in [once, identity] { mix(key: try own.sharedSecretFromKeyAgreement(with: other).withUnsafeBytes { Data($0) }) }
        _ = try AES.GCM.open(AES.GCM.SealedBox(nonce: nonce(), ciphertext: Data(), tag: Data(message.dropFirst(65))), using: key, authenticating: hash)
        let parts = hkdf(Data(), salt: chain, count: 64)
        return Line(writing: SymmetricKey(data: Data(parts[0..<32])), reading: SymmetricKey(data: Data(parts[32..<64])))
    }
}

/// Everything after it. Messages are filled up, so that their length says little.
private struct Line {
    private let writing, reading: SymmetricKey
    private var written: UInt32 = 0, read: UInt32 = 0
    init(writing: SymmetricKey, reading: SymmetricKey) { (self.writing, self.reading) = (writing, reading) }

    private static func nonce(_ number: inout UInt32) throws -> AES.GCM.Nonce {
        defer { number += 1 }
        return try AES.GCM.Nonce(data: Data(count: 8) + withUnsafeBytes(of: number.bigEndian) { Data($0) })
    }

    mutating func close(_ message: Data) throws -> Data {
        let zeros = 31 - message.count % 32, box = try AES.GCM.seal(message + Data(count: zeros) + [UInt8(zeros)], using: writing, nonce: Self.nonce(&written))
        return box.ciphertext + box.tag
    }

    mutating func open(_ message: Data) throws -> Data {
        guard message.count > 16 else { throw CryptoKitError.incorrectParameterSize }
        let plain = try AES.GCM.open(AES.GCM.SealedBox(nonce: Self.nonce(&read), ciphertext: Data(message.dropLast(16)), tag: Data(message.suffix(16))), using: reading)
        guard let zeros = plain.last, Int(zeros) < plain.count else { throw CryptoKitError.incorrectParameterSize }
        return Data(plain.dropLast(Int(zeros) + 1))
    }
}

/// As much of CBOR as passkeys need.
indirect enum CBOR {
    case int(Int), bytes(Data), text(String), list([CBOR]), map([(CBOR, CBOR)]), bool(Bool), null

    subscript(_ key: Int) -> CBOR? { if case .map(let parts) = self { parts.first { if case .int(key) = $0.0 { true } else { false } }?.1 } else { nil } }
    subscript(_ key: String) -> CBOR? { if case .map(let parts) = self { parts.first { if case .text(key) = $0.0 { true } else { false } }?.1 } else { nil } }

    /// The parts of a map have to come in the right order: short keys first.
    var data: Data {
        func head(_ kind: UInt8, _ value: Int) -> Data {
            switch value {
            case ..<24: Data([kind << 5 | UInt8(value)])
            case ..<256: Data([kind << 5 | 24, UInt8(value)])
            case ..<65536: Data([kind << 5 | 25, UInt8(value >> 8), UInt8(value & 255)])
            default: Data([kind << 5 | 26]) + withUnsafeBytes(of: UInt32(value).bigEndian) { Data($0) }
            }
        }
        switch self {
        case .int(let value): return value < 0 ? head(1, -1 - value) : head(0, value)
        case .bytes(let bytes): return head(2, bytes.count) + bytes
        case .text(let text): return head(3, text.utf8.count) + Data(text.utf8)
        case .list(let parts): return parts.reduce(head(4, parts.count)) { $0 + $1.data }
        case .map(let parts): return parts.reduce(head(5, parts.count)) { $0 + $1.0.data + $1.1.data }
        case .bool(let value): return Data([value ? 0xF5 : 0xF4])
        case .null: return Data([0xF6])
        }
    }

    /// The first value and what comes after it.
    static func read(_ data: Data, depth: Int = 0) -> (CBOR, Data)? {
        guard let first = data.first, depth < 8 else { return nil }
        var rest = Data(data.dropFirst()), value = Int(first & 31)
        if first >> 5 == 7 {
            guard value >= 20, value < 24 else { return nil }
            return (value == 20 ? .bool(false) : value == 21 ? .bool(true) : .null, rest)
        }
        if value > 23 {
            guard value < 27, rest.count >= 1 << (value - 24) else { return nil }
            let size = 1 << (value - 24)
            value = rest.prefix(size).reduce(0) { $0 << 8 | Int($1) }
            rest = Data(rest.dropFirst(size))
        }
        switch first >> 5 {
        case 0: return (.int(value), rest)
        case 1: return (.int(-1 - value), rest)
        case 2, 3:
            guard rest.count >= value else { return nil }
            let part = Data(rest.prefix(value))
            return (first >> 5 == 2 ? .bytes(part) : .text(String(decoding: part, as: UTF8.self)), Data(rest.dropFirst(value)))
        case 4, 5:
            var parts: [CBOR] = []
            for _ in 0..<(first >> 5 == 4 ? value : 2 * value) {
                guard let (part, more) = read(rest, depth: depth + 1) else { return nil }
                parts.append(part)
                rest = more
            }
            return (first >> 5 == 4 ? .list(parts) : .map(stride(from: 0, to: parts.count, by: 2).map { (parts[$0], parts[$0 + 1]) }), rest)
        default: return nil
        }
    }
}

private extension Data {
    var hex: String { map { String(format: "%02X", $0) }.joined() }
}

// MARK: The panel

struct PhonePasskeyView: View {
    let phone: PhonePasskey, site: String, isNew: Bool
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        Group {
            // A phone on its side has no room for one below the other.
            if height == .compact {
                HStack(spacing: 28) { card; VStack(spacing: 14) { head; words; buttons }.frame(maxWidth: 340) }
            } else {
                VStack(spacing: 22) { head; card; words; Spacer(minLength: 0); buttons }
            }
        }
        .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
        .tint(Color(.solen))
        .animation(still ? nil : .snappy, value: phone.step)
    }

    private var head: some View {
        VStack(spacing: 10) {
            if height != .compact {
                Icon(image: Icons.image(for: "https://" + site), name: site, size: 56)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "key.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(.white).frame(width: 24, height: 24).background(Color(.solen), in: .circle).offset(x: 8, y: 8)
                    }
                    .accessibilityHidden(true)
            }
            VStack(spacing: 3) {
                Text(L(isNew ? "Create a Passkey" : "Sign In with a Passkey")).font(.title2.bold())
                Text(site).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
        }
        .multilineTextAlignment(.center)
    }

    /// White in dark mode too: cameras want dark on light.
    private var card: some View {
        ZStack {
            if let code = phone.code { Image(uiImage: code).resizable().interpolation(.high).scaledToFit().opacity(phone.step == .waiting ? 1 : 0).accessibilityLabel(L("Code for the camera of the other device")) }
            switch phone.step {
            case .waiting: EmptyView()
            case .connecting: ProgressView().controlSize(.extraLarge).tint(.black)
            case .onPhone: symbol("iphone.radiowaves.left.and.right")
            case .off, .denied: symbol("antenna.radiowaves.left.and.right.slash")
            case .failed: symbol("exclamationmark.triangle")
            }
        }
        .padding(20).frame(maxWidth: 264, maxHeight: 264).aspectRatio(1, contentMode: .fit)
        .background(.white, in: .rect(cornerRadius: 28)).shadow(color: .black.opacity(0.12), radius: 16, y: 6)
    }
    private func symbol(_ name: String) -> some View { Image(systemName: name).font(.system(size: 64, weight: .light)).foregroundStyle(.black).symbolEffect(.pulse, isActive: phone.step == .onPhone && !still) }

    private var words: some View {
        VStack(spacing: 8) {
            Text(explanation)
            if phone.step == .waiting { Label(L("Bluetooth has to be on, on both devices."), systemImage: "antenna.radiowaves.left.and.right").font(.footnote).foregroundStyle(.secondary) }
        }
        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 340)
    }

    private var buttons: some View {
        VStack(spacing: 10) {
            if phone.step == .failed { Button { phone.start() } label: { Text(L("Try Again")).frame(maxWidth: .infinity) }.buttonStyle(.glassProminent) }
            if phone.step == .denied { Button { SolenBrowser.openSettings() } label: { Text(L("Open Settings")).frame(maxWidth: .infinity) }.buttonStyle(.glassProminent) }
            Button { phone.finish(nil) } label: { Text(L("Cancel")).frame(maxWidth: .infinity) }.buttonStyle(.glass)
        }
        .controlSize(.large).buttonBorderShape(.capsule).frame(maxWidth: 340)
    }

    private var explanation: String {
        switch phone.step {
        case .waiting: L("Scan this with the camera of the iPhone, iPad or Android device that has your passkeys.")
        case .connecting: L("Connecting to the other device…")
        case .onPhone: L("Go on with the other device.")
        case .off: L("Turn on Bluetooth. With it the other device shows that it is near.")
        case .denied: L("Solen may not use Bluetooth. With it the other device shows that it is near.")
        case .failed: L("The other device could not be reached.")
        }
    }
}
