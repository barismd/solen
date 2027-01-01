import CoreText
import Foundation

/// Roboto, which Chrome finds on every Android device and Google's websites ask for by name. iOS does not have it, so their lines had another width.
enum Fonts {
    static let folder = Bundle(for: SolenBrowser.self).url(forResource: "Fonts", withExtension: nil)

    /// For this app only, and before the first page is drawn.
    static func add() {
        for name in ["Roboto.ttf", "Roboto-Italic.ttf"] {
            guard let file = folder?.appending(path: name) else { return }
            CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
        }
    }
}
