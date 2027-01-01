import SwiftUI

/// What the user is asked for in most forms. Kept in the Keychain of this device; a page gets it only by a tap.
struct Details: Codable, Equatable {
    var given = "", family = "", company = "", email = "", phone = "", street = "", more = "", postal = "", city = "", region = "", country = ""

    private static let place: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "solen.details", kSecAttrAccount: "own"]
    static var saved: Details {
        get {
            var found: CFTypeRef?
            guard SecItemCopyMatching(place.merging([kSecReturnData: true]) { $1 } as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return Details() }
            return (try? JSONDecoder().decode(Details.self, from: data)) ?? Details()
        }
        set {
            SecItemDelete(place as CFDictionary)
            guard newValue != Details(), let data = try? JSONEncoder().encode(newValue) else { return }
            SecItemAdd(place.merging([kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]) { $1 } as CFDictionary, nil)
        }
    }

    /// By the names that HTML gives to these fields. A country has several, because a list can use any of them.
    var values: [String: [String]] {
        let names = country.isEmpty ? [] : [Locale.current, Locale(identifier: "en")].compactMap { $0.localizedString(forRegionCode: country) } + [country]
        let all = [
            "given-name": [given], "family-name": [family], "name": [[given, family].filter { !$0.isEmpty }.joined(separator: " ")], "organization": [company], "email": [email], "tel": [phone],
            "address-line1": [street], "address-line2": [more], "street-address": [[street, more].filter { !$0.isEmpty }.joined(separator: "\n")], "postal-code": [postal], "address-level2": [city], "address-level1": [region], "country": names,
        ]
        return all.filter { $0.value.contains { !$0.isEmpty } }
    }

    /// Finds the fields of the form in use. Only fields that the user can see count: a page could hide others to get more than it shows.
    static let fields = """
    const detailFields = () => {
      const tokens = { 'name': 'name', 'given-name': 'given-name', 'family-name': 'family-name', 'organization': 'organization', 'email': 'email', 'tel': 'tel', 'tel-national': 'tel', 'street-address': 'street-address',
        'address-line1': 'address-line1', 'address-line2': 'address-line2', 'postal-code': 'postal-code', 'address-level2': 'address-level2', 'address-level1': 'address-level1', 'country': 'country', 'country-name': 'country' };
      const letter = 'a-z0-9çğıöşü', word = text => new RegExp(`(?<![${letter}])(?:${text})(?![${letter}])`);
      const guesses = [[/search|coupon|promo|gift|card|cvv|cvc|iban|captcha|otp|password|parola|şifre|user ?name|kullanıcı|nick|login|birth|doğum/, null], [/zip|post(al)? ?code|posta ?kodu/, 'postal-code'], [/e-? ?mail|e-? ?posta/, 'email'],
        [/phone|mobile|telefon|gsm/, 'tel'], [word('tel|cep'), 'tel'], [/company|organi[sz]ation|şirket|firma/, 'organization'], [/full ?name|ad(ınız)?,? (ve |& ?)?soyad/, 'name'], [/last ?name|surname|family ?name|lname|soyad|soyisim/, 'family-name'],
        [/first ?name|given ?name|fname/, 'given-name'], [word('ad|adı|adınız'), 'given-name'], [/address ?(line)? ?2|apartment|suite/, 'address-line2'], [/country|ülke/, 'country'], [/ilçe|city|town|şehir/, 'address-level2'],
        [/state|province|region|eyalet/, 'address-level1'], [word('il'), 'address-level1'], [/address|adres|street|sokak|cadde/, 'address-line1'], [word('name|your name|isim'), 'name']];
      const shown = e => { for (let up = e; up; up = up.parentElement) if (+getComputedStyle(up).opacity < 0.1) return false; const box = e.getBoundingClientRect(); return seen(e) && box.right > 0 && box.left < innerWidth && box.bottom + scrollY > 0; };
      const kind = e => {
        if (e.readOnly || ['password', 'hidden', 'checkbox', 'radio', 'submit', 'button', 'search', 'file', 'range', 'color', 'date', 'number'].includes(e.type)) return;
        const own = (e.getAttribute('autocomplete') ?? '').toLowerCase().split(/\\s+/).at(-1);
        if (tokens[own]) return tokens[own];
        if (own && own !== 'on' && own !== 'off') return;
        const text = [e.labels?.[0]?.innerText, e.name, e.id, e.placeholder, e.ariaLabel].filter(Boolean).join(' | ').replace(/([a-z])([A-Z])/g, '$1 $2').replace(/[_-]+/g, ' ').toLowerCase().replace(/\\u0307/g, '').slice(0, 300);
        return guesses.find(([sign]) => sign.test(text))?.[1];
      };
      const groups = new Map();
      for (const e of document.querySelectorAll('input, select, textarea')) {
        const name = kind(e); if (!name || !shown(e)) continue;
        const group = groups.get(e.form) ?? new Map(); groups.set(e.form, group); if (!group.has(name)) group.set(name, e);
      }
      const enough = [...groups].filter(([, group]) => group.size > 1);
      return (enough.find(([form]) => form?.contains(document.activeElement)) ?? enough[0])?.[1];
    };
    """

    /// Leaves alone what the user already wrote.
    static let put = """
    (origin, values) => { if (location.origin !== origin) return 0;
      const seen = e => { const box = e.getBoundingClientRect(); return box.width > 20 && box.height > 8 && !e.disabled && getComputedStyle(e).visibility !== 'hidden'; };
      \(fields)
      const fields = detailFields(); let count = 0; if (!fields) return 0;
      if (values['address-line2'] && !fields.has('address-line2') && values['address-line1']) values['address-line1'] = [values['address-line1'][0] + ', ' + values['address-line2'][0]];
      for (const [name, e] of fields) {
        const wanted = values[name]; if (!wanted) continue;
        let value = wanted[0];
        if (e instanceof HTMLSelectElement) {
          const same = text => wanted.some(w => w && w.toLocaleLowerCase() === text.trim().toLocaleLowerCase()), option = [...e.options].find(o => same(o.value) || same(o.text));
          if (!option) continue; value = option.value;
        } else if (e.value.trim()) continue; else if (e instanceof HTMLInputElement) value = value.replace(/\\n/g, ', ');
        e.focus(); Object.getOwnPropertyDescriptor(Object.getPrototypeOf(e), 'value').set.call(e, value);
        for (const kind of ['input', 'change']) e.dispatchEvent(new Event(kind, { bubbles: true }));
        count++;
      }
      document.activeElement?.blur(); return count; }
    """
}

struct DetailsEditor: View {
    @State private var details = Details.saved
    private static let countries = Locale.Region.isoRegions.filter { $0.subRegions.isEmpty && $0.identifier.count == 2 }.map(\.identifier)
        .map { (code: $0, name: Locale.current.localizedString(forRegionCode: $0) ?? $0) }.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }

    var body: some View {
        Form {
            Section {
                field("First Name", \.given, .givenName)
                field("Last Name", \.family, .familyName)
                field("Company", \.company, .organizationName)
            }
            Section {
                field("Email", \.email, .emailAddress).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                field("Phone", \.phone, .telephoneNumber).keyboardType(.phonePad)
            }
            Section {
                field("Street and Number", \.street, .streetAddressLine1)
                field("Apartment, Floor", \.more, .streetAddressLine2)
                field("Postal Code", \.postal, .postalCode)
                field("City or District", \.city, .addressCity)
                field("State or Province", \.region, .addressState)
                Picker(L("Country"), selection: $details.country) {
                    Text("–").tag("")
                    ForEach(Self.countries, id: \.code) { Text($0.name).tag($0.code) }
                }
            } footer: { Text(L("Solen offers to fill in forms with these. They stay on this device, and a website gets them only when you tap.")) }
            if details != Details() { Button(L("Delete"), role: .destructive) { details = Details() } }
        }
        .navigationTitle(L("My Details"))
        // The settings may have made this view long before it is shown, and deleted details must not come back.
        .onAppear { details = Details.saved }
        .onChange(of: details) { Details.saved = details }
    }

    private func field(_ name: String, _ path: WritableKeyPath<Details, String>, _ type: UITextContentType) -> some View {
        TextField(L(name), text: $details[dynamicMember: path]).textContentType(type)
    }
}
