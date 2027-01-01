import SwiftUI
import UIKit

struct Licences: View {
    let open: (String) -> Void

    var body: some View {
        Form {
            Section {
                Button(L("Source Code")) { open("https://github.com/barismd/solen") }
                Button("GNU General Public License") { open("https://www.gnu.org/licenses/gpl-3.0.html") }
            } header: { Text(verbatim: "© 2026 Solen contributors") } footer: { Text(L("Solen is free software. You may use, change and pass it on under the GNU General Public License, version 3 or later. It comes without any warranty.")) }
            if let file = Fonts.folder?.appending(path: "OFL.txt"), let text = try? String(contentsOf: file, encoding: .utf8) {
                Section { NavigationLink { LongText(text: text).ignoresSafeArea(edges: .bottom).navigationTitle("Roboto") } label: { Text(verbatim: "Roboto") } }
            }
            if let file = Bundle.main.url(forResource: "Licenses", withExtension: "txt") {
                Section {
                    NavigationLink(L("Engine Licenses")) { EngineLicences(file: file) }
                } footer: { Text(L("Chromium and its libraries have their own licenses.")) }
            }
        }
        .navigationTitle(L("Licenses"))
    }
}

/// One page for each part of the engine: all texts together are megabytes, too much for one view.
private struct EngineLicences: View {
    struct Part: Identifiable {
        let id: Int, name, text: String
    }
    let file: URL
    @State private var parts: [Part] = []
    @State private var search = ""

    var body: some View {
        List(search.isEmpty ? parts : parts.filter { $0.name.localizedCaseInsensitiveContains(search) }) { part in
            NavigationLink(part.name) { LongText(text: part.text).ignoresSafeArea(edges: .bottom).navigationTitle(part.name).navigationBarTitleDisplayMode(.inline) }
        }
        .searchable(text: $search)
        .navigationTitle(L("Engine Licenses"))
        .navigationBarTitleDisplayMode(.inline)
        .task { if parts.isEmpty { parts = await Self.read(file) } }
    }

    /// Chromium writes each name between two lines of dashes.
    private nonisolated static func read(_ file: URL) async -> [Part] {
        let line = String(repeating: "-", count: 20)
        var parts: [Part] = [], name = "", text: [Substring] = []
        func end() { if !name.isEmpty { parts.append(Part(id: parts.count, name: name, text: text.joined(separator: "\n").trimmingCharacters(in: .newlines))) } }
        let lines = ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n", omittingEmptySubsequences: false)
        var index = 0
        while index < lines.count {
            if index + 2 < lines.count, lines[index] == line, lines[index + 2] == line {
                end()
                (name, text) = (String(lines[index + 1]), [])
                index += 3
            } else {
                text.append(lines[index])
                index += 1
            }
        }
        end()
        return parts
    }
}

private struct LongText: UIViewRepresentable {
    let text: String

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        view.textContainerInset = UIEdgeInsets(top: 16, left: 12, bottom: 24, right: 12)
        view.text = text
        return view
    }
    func updateUIView(_ view: UITextView, context: Context) {}
}
