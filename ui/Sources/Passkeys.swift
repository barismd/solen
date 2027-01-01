import CryptoKit
import SwiftUI

/// Passkeys instead of passwords. Solen keeps none itself: `PhonePasskey` asks another device, and here is what a website wants and gets.
enum Passkeys {
    /// What the passkey of another device signed.
    static func answer(_ id: Data, signature: Data, over data: Data, user: Data?, _ request: Request) -> String? {
        var response = ["clientDataJSON": request.clientData.web, "authenticatorData": data.web, "signature": signature.web]
        response["userHandle"] = user?.web
        return answer(id, response, [:])
    }

    /// A passkey that another device made. `data` holds its number and its public key.
    static func answer(attesting data: Data, _ request: Request) -> String? {
        guard data.count > 55 else { return nil }
        let length = Int(data[53]) << 8 | Int(data[54])
        guard data.count > 55 + length, let (cose, _) = CBOR.read(Data(data.dropFirst(55 + length))), case .bytes(let x)? = cose[-2], case .bytes(let y)? = cose[-3],
              let key = try? P256.Signing.PublicKey(rawRepresentation: x + y) else { return nil }
        let id = Data(data[55..<55 + length]), attestation = CBOR.map([(.text("fmt"), .text("none")), (.text("attStmt"), .map([])), (.text("authData"), .bytes(data))]).data
        return answer(id, [
            "clientDataJSON": request.clientData.web, "attestationObject": attestation.web, "authenticatorData": data.web,
            "publicKey": key.derRepresentation.web, "publicKeyAlgorithm": -7, "transports": ["hybrid", "internal"],
        ], request.wantsProperties ? ["credProps": ["rk": true]] : [:])
    }

    private static func answer(_ id: Data, _ response: [String: Any], _ extensions: [String: Any]) -> String? {
        let whole: [String: Any] = ["type": "public-key", "id": id.web, "rawId": id.web, "authenticatorAttachment": "cross-platform", "response": response, "clientExtensionResults": extensions]
        return (try? JSONSerialization.data(withJSONObject: whole)).map { String(decoding: $0, as: UTF8.self) }
    }

    struct Request {
        let site, name: String
        /// The number the engine gave it.
        let number: String
        let user: Data
        /// Passkeys that must not exist (create) or of which one is wanted (get).
        let listed: Set<Data>
        let clientData: Data
        let wantsProperties: Bool
        /// Not every website takes these keys, and some want one that this device keeps.
        let fits, wantsThis: Bool

        init?(_ kind: String, _ json: String) {
            guard let options = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any], let challenge = options["challenge"] as? String,
                  let extensions = options["extensions"] as? [String: Any], let page = extensions["remoteDesktopClientOverride"] as? [String: Any],
                  let origin = page["origin"] as? String, let same = page["sameOriginWithAncestors"] as? Bool else { return nil }
            let account = options["user"] as? [String: Any]
            guard let site = kind == "create" ? (options["rp"] as? [String: Any])?["id"] as? String : options["rpId"] as? String else { return nil }
            self.site = site
            number = options["solenRequest"] as? String ?? ""
            name = [account?["name"], account?["displayName"]].compactMap { $0 as? String }.first { !$0.isEmpty } ?? ""
            user = (account?["id"] as? String).flatMap(Data.init(web:)) ?? Data()
            listed = Set((options[kind == "create" ? "excludeCredentials" : "allowCredentials"] as? [[String: Any]] ?? []).compactMap { ($0["id"] as? String).flatMap(Data.init(web:)) })
            wantsProperties = extensions["credProps"] as? Bool == true
            let kinds = (options["pubKeyCredParams"] as? [[String: Any]] ?? []).compactMap { $0["alg"] as? Int }
            let place = (options["authenticatorSelection"] as? [String: Any])?["authenticatorAttachment"] as? String
            fits = kind != "create" || kinds.isEmpty || kinds.contains(-7)
            wantsThis = kind == "create" && place == "platform"
            // The order of the parts is a rule: some websites compare the text.
            func text(_ value: String) -> String { (try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .withoutEscapingSlashes])).map { String(decoding: $0, as: UTF8.self) } ?? "\"\"" }
            let top = same ? "" : ",\"topOrigin\":\(text(options["topOrigin"] as? String ?? ""))"
            clientData = Data("{\"type\":\"webauthn.\(kind)\",\"challenge\":\(text(challenge)),\"origin\":\(text(origin)),\"crossOrigin\":\(!same)\(top)}".utf8)
        }
    }
}

private extension Data {
    /// Base64 as in addresses, without the signs at the end.
    var web: String { base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "") }
    init?(web text: String) {
        let plain = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        self.init(base64Encoded: plain.padding(toLength: (plain.count + 3) / 4 * 4, withPad: "=", startingAt: 0))
    }
}

extension BrowserController {
    /// The answer: the credential, the name of an error, or nil.
    func passkey(_ kind: String, _ options: String, of page: any SolenTab, _ done: @escaping (String?) -> Void) {
        // Whether this device keeps passkeys itself.
        guard kind != "available" else { return done(nil) }
        guard kind != "cancel" else {
            passkeyPhones[options]?.finish(nil)
            return done(nil)
        }
        // As in Chrome a page that nobody sees gets nothing.
        guard let request = Passkeys.Request(kind, options), [model.current, model.beside].contains(where: { $0?.page === page }) else { return done(nil) }
        guard request.fits else { return done("NotSupportedError") }
        guard !request.wantsThis else {
            showNote(L("This website wants a passkey that stays on this device. Solen can only use those of another device."))
            return done(nil)
        }
        var panel: UIViewController?, isShown = false, isOver = false
        let phone = PhonePasskey(kind, request) { [weak self] answer in
            self?.passkeyPhones[request.number] = nil
            isOver = true
            if isShown { panel?.dismiss(animated: true) }
            panel = nil
            done(answer)
        }
        passkeyPhones[request.number] = phone
        let host = UIHostingController(rootView: PhonePasskeyView(phone: phone, site: request.site, isNew: kind == "create"))
        host.modalPresentationStyle = .formSheet
        host.preferredContentSize = CGSize(width: 440, height: 620)
        host.isModalInPresentation = true
        panel = host
        // The page may take its request back before the panel is there.
        presentOnTop(host) { [weak host] in
            isShown = true
            if isOver { host?.dismiss(animated: true) }
        }
    }
}
