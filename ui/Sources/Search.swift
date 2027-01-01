import SwiftUI

/// Where words from the address field go: one of the known engines, or one that the user added.
struct SearchEngine: Codable, Identifiable, Hashable {
    var id = UUID().uuidString
    var name: String
    /// The address with %s in the place of the words.
    var address: String
    /// Where it completes what is typed, also with %s; empty without that.
    var suggestions = ""

    static let known = [
        SearchEngine(id: "Google", name: "Google", address: "https://www.google.com/search?q=%s", suggestions: "https://suggestqueries.google.com/complete/search?client=firefox&q=%s"),
        SearchEngine(id: "DuckDuckGo", name: "DuckDuckGo", address: "https://duckduckgo.com/?q=%s", suggestions: "https://duckduckgo.com/ac/?type=list&q=%s"),
        SearchEngine(id: "Bing", name: "Bing", address: "https://www.bing.com/search?q=%s", suggestions: "https://api.bing.com/osjson.aspx?query=%s"),
        SearchEngine(id: "Yandex", name: "Yandex", address: "https://yandex.com/search/?text=%s", suggestions: "https://suggest.yandex.com/suggest-ff.cgi?part=%s"),
        SearchEngine(id: "Brave", name: "Brave", address: "https://search.brave.com/search?q=%s", suggestions: "https://search.brave.com/api/suggest?q=%s"),
    ]

    static func filled(_ address: String, with text: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return address.replacingOccurrences(of: "%s", with: text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text)
    }

    /// What a user typed as an address, completed; nil if it cannot be one.
    static func address(from typed: String) -> String? {
        var text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.contains("://") { text = "https://" + text }
        guard text.contains("%s"), let url = URL(string: filled(text, with: "x")), url.scheme == "https" || url.scheme == "http", url.host()?.isEmpty == false else { return nil }
        return text
    }
}

extension Model {
    var ownSearchEngines: [SearchEngine] {
        get { UserDefaults.standard.data(forKey: "ownSearchEngines").flatMap { try? JSONDecoder().decode([SearchEngine].self, from: $0) } ?? [] }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "ownSearchEngines"); objectWillChange.send() }
    }

    var searchEngine: SearchEngine {
        get {
            let id = UserDefaults.standard.string(forKey: "searchEngine")
            return (SearchEngine.known + ownSearchEngines).first { $0.id == id } ?? SearchEngine.known[0]
        }
        set { UserDefaults.standard.set(newValue.id, forKey: "searchEngine"); objectWillChange.send() }
    }

    func search(for text: String) -> String { SearchEngine.filled(searchEngine.address, with: text) }
}

struct SearchEngineList: View {
    @ObservedObject var model: Model
    @State private var edited: SearchEngine?

    var body: some View {
        List {
            Section { ForEach(SearchEngine.known, content: row) }
            Section {
                ForEach(model.ownSearchEngines) { one in
                    row(one).swipeActions {
                        Button(L("Delete"), role: .destructive) { model.ownSearchEngines.removeAll { $0.id == one.id } }
                        Button(L("Edit")) { edited = one }
                    }
                    .contextMenu {
                        Button(L("Edit"), systemImage: "pencil") { edited = one }
                        Button(L("Delete"), systemImage: "trash", role: .destructive) { model.ownSearchEngines.removeAll { $0.id == one.id } }
                    }
                }
                Button(L("Add Search Engine"), systemImage: "plus") { edited = SearchEngine(name: "", address: "") }
            } footer: { Text(L("You can add any website that has its own search.")) }
        }
        .navigationTitle(L("Search Engine"))
        .sheet(item: $edited) { SearchEngineEditor(model: model, engine: $0) }
    }

    private func row(_ one: SearchEngine) -> some View { SearchEngineRow(model: model, one: one) }
}

struct SearchEngineRow: View {
    @ObservedObject var model: Model
    let one: SearchEngine

    var body: some View {
        Button { model.searchEngine = one } label: {
            HStack(spacing: 12) {
                Icon(image: Icons.image(for: one.address.replacingOccurrences(of: "%s", with: "")), name: one.name, size: 28)
                Text(one.name).foregroundStyle(Color.primary)
                Spacer(minLength: 0)
                if model.searchEngine.id == one.id { Image(systemName: "checkmark").fontWeight(.semibold) }
            }
            .contentShape(.rect)
        }
        .accessibilityLabel(one.name)
        .accessibilityAddTraits(model.searchEngine.id == one.id ? .isSelected : [])
    }
}

private struct SearchEngineEditor: View {
    @ObservedObject var model: Model
    @State var engine: SearchEngine
    @Environment(\.dismiss) private var dismiss

    private var checked: SearchEngine? {
        var one = engine
        one.name = one.name.trimmingCharacters(in: .whitespaces)
        guard !one.name.isEmpty, let address = SearchEngine.address(from: one.address) else { return nil }
        one.address = address
        if !one.suggestions.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let more = SearchEngine.address(from: one.suggestions) else { return nil }
            one.suggestions = more
        }
        return one
    }

    var body: some View {
        NavigationStack {
            Form {
                Section { TextField(L("Name"), text: $engine.name) }
                Section {
                    address("https://example.com/search?q=%s", $engine.address)
                } header: { Text(L("Address")) } footer: { Text(L("Search for something on the website, copy the address and put %s in the place of your words.")) }
                Section {
                    address("https://example.com/suggest?q=%s", $engine.suggestions)
                } header: { Text(L("Suggestions (optional)")) } footer: { Text(L("An address that answers in the OpenSearch format.")) }
            }
            .navigationTitle(L(model.ownSearchEngines.contains { $0.id == engine.id } ? "Edit Search Engine" : "Add Search Engine"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Save")) {
                        guard let checked else { return }
                        if let index = model.ownSearchEngines.firstIndex(where: { $0.id == checked.id }) { model.ownSearchEngines[index] = checked } else {
                            model.ownSearchEngines.append(checked)
                            model.searchEngine = checked
                        }
                        dismiss()
                    }
                    .disabled(checked == nil)
                }
            }
        }
    }

    private func address(_ example: String, _ text: Binding<String>) -> some View {
        TextField(example, text: text, axis: .vertical).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
    }
}
