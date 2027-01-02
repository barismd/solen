import SwiftUI
import UIKit

/// Icons of visited sites, kept for the start page, bookmarks and history.
enum Icons {
    /// In place of a name: Solen's own mark.
    static let own = "solen:"
    private static let folder = URL.cachesDirectory.appending(path: "SolenIcons")
    private static let memory = NSCache<NSString, UIImage>()
    private static func key(_ address: String) -> String? { URL(string: address)?.host() }

    static func image(for address: String) -> UIImage? {
        guard let key = key(address) else { return nil }
        if let known = memory.object(forKey: key as NSString) { return known.size == .zero ? nil : known }
        var image = UIImage(contentsOfFile: folder.appending(path: key + ".png").path)
        if let some = image, look(of: some).faint { image = nil }
        memory.setObject(image ?? UIImage(), forKey: key as NSString)
        return image
    }

    /// The longer side in pixels.
    static func pixels(_ image: UIImage) -> CGFloat { max(image.size.width, image.size.height) * image.scale }

    /// A larger icon that is already there stays: many sites have a small one on some pages.
    static func keep(_ image: UIImage, for address: String) {
        guard let key = key(address), memory.object(forKey: key as NSString) !== image, !look(of: image).faint else { return }
        if let old = self.image(for: address), pixels(old) > pixels(image) || same(old, image) { return }
        memory.setObject(image, forKey: key as NSString)
        DispatchQueue.global(qos: .utility).async {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? image.pngData()?.write(to: folder.appending(path: key + ".png"), options: .atomic)
        }
    }

    /// Every visit brings the picture again. With a new object the start page would make its tile again, and SwiftUI keeps the old one.
    private static func same(_ one: UIImage, _ other: UIImage) -> Bool {
        guard let one = one.cgImage, let other = other.cgImage, one.width == other.width, one.height == other.height, one.bytesPerRow == other.bytesPerRow else { return false }
        return one.dataProvider?.data == other.dataProvider?.data
    }

    // MARK: Better ones

    /// Large enough for the tiles of the start page.
    static let enough = 120.0
    private static var asked = Set<String>()

    /// Looks for a larger icon among all that the shown page names, once per website and start.
    @MainActor static func improve(for tab: Tab) async {
        let address = tab.address
        guard !tab.isPrivate, address.hasPrefix("http"), let key = key(address), (image(for: address).map(pixels) ?? 0) < enough, asked.insert(key).inserted else { return }
        let found = await tab.run("""
        [document.querySelector('link[rel~="manifest" i]')?.href ?? '',
         ...[...document.querySelectorAll('link[rel~="icon" i], link[rel^="apple-touch-icon" i]')]
           .map(l => [parseInt(l.sizes?.value) || (/^apple/i.test(l.rel) ? 180 : 0), l.href])
           .filter(l => l[0] >= 64 && /^https?:/.test(l[1]) && !/\\.svg([?#]|$)/i.test(l[1]))
           .sort((a, b) => Math.abs(a[0] - 192) - Math.abs(b[0] - 192)).map(l => l[1])]
        """) as? [String] ?? []
        guard key == self.key(tab.address) else { return }
        var places = Array(found.dropFirst().prefix(2))
        if places.isEmpty, let manifest = found.first, !manifest.isEmpty { places = await Manifest(manifest)?.icons ?? [] }
        // Many sites have this one without naming it.
        if places.isEmpty, let usual = URL(string: "/apple-touch-icon.png", relativeTo: URL(string: address))?.absoluteString { places = [usual] }
        for place in places {
            guard let url = URL(string: place), let data = await load(url), let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else { continue }
            let small = pixels(image) > 256 ? await image.byPreparingThumbnail(ofSize: CGSize(width: 192, height: 192 * image.size.height / image.size.width)) ?? image : image
            keep(small, for: address)
            return
        }
    }

    /// Without the user's cookies, and never more than an icon needs.
    static func load(_ url: URL) async -> Data? {
        guard url.scheme == "https" || url.scheme == "http" else { return nil }
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        guard let (data, answer) = try? await session.data(for: URLRequest(url: url, timeoutInterval: 8)), (answer as? HTTPURLResponse)?.statusCode == 200, data.count < 5_000_000 else { return nil }
        return data
    }

    /// What a website says about itself as an app.
    struct Manifest {
        let values: JSON, url: URL
        init?(_ address: String) async {
            guard let url = URL(string: address), let data = await Icons.load(url), let values = (try? JSONSerialization.jsonObject(with: data)) as? JSON else { return nil }
            (self.values, self.url) = (values, url)
        }
        /// The two that are nearest to the size of an app's icon.
        var icons: [String] {
            let pictures = (values["icons"] as? [JSON] ?? []).filter { ($0["purpose"] as? String ?? "any").contains("any") && !($0["type"] as? String ?? "").contains("svg") }
            func size(_ icon: JSON) -> Int { (icon["sizes"] as? String)?.split(whereSeparator: { !$0.isNumber }).first.flatMap { Int($0) } ?? 0 }
            return pictures.sorted { abs(size($0) - 192) < abs(size($1) - 192) }.compactMap { ($0["src"] as? String).flatMap { URL(string: $0, relativeTo: url)?.absoluteString } }.prefix(2).map { $0 }
        }
    }

    // MARK: Look

    /// What kind of picture a website gives: some fill their square, others are signs without a ground.
    struct Look {
        /// Filled up to the edge, at most with round corners.
        var fills = false
        /// How bright a sign without a ground is, 0 to 1.
        var light = 0.5
        /// How much of the longer side the sign takes, and where its middle is, in parts of the picture.
        var extent = 1.0, middle = CGPoint(x: 0.5, y: 0.5)
        /// The one colour around the sign, if the picture fills its square with one.
        var ground: UIColor?
        /// Nearly nothing to see: some files are read with a wrong transparency.
        var faint = false
    }

    private final class Known { let look: Look; init(_ look: Look) { self.look = look } }
    private static let looks = NSMapTable<UIImage, Known>.weakToStrongObjects()

    static func look(of image: UIImage) -> Look {
        if let known = looks.object(forKey: image) { return known.look }
        let side = 64
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        if let picture = image.cgImage {
            CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
                .draw(picture, in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        var light = 0, cover = 0, most = 0
        for index in 0..<side * side {
            let red = Int(pixels[index * 4]), green = Int(pixels[index * 4 + 1]), blue = Int(pixels[index * 4 + 2]), alpha = Int(pixels[index * 4 + 3])
            light += (red * 3 + green * 6 + blue) / 10
            cover += alpha
            most = max(most, alpha)
        }
        var look = Look()
        // A circle covers 0.785 of its square, one with the round corners of an app 0.95.
        look.fills = Double(cover) > 0.92 * 255 * Double(side * side) && abs(image.size.width - image.size.height) < 2
        look.faint = image.cgImage != nil && most < 64
        if cover > 0 { look.light = Double(light) / Double(cover) }
        func color(_ x: Int, _ y: Int) -> SIMD4<Int16> { let at = (y * side + x) * 4; return SIMD4(Int16(pixels[at]), Int16(pixels[at + 1]), Int16(pixels[at + 2]), Int16(pixels[at + 3])) }
        func differs(_ one: SIMD4<Int16>, _ other: SIMD4<Int16>) -> Bool { let away = one &- other; return max(away.max(), -away.min()) > 24 }
        // The outermost pixels are mixed with what is beyond, and round corners are not seen.
        let edge = (1..<side - 1).flatMap { [color($0, 1), color($0, side - 2), color(1, $0), color(side - 2, $0)] }.filter { $0[3] > 250 }
        let even = look.fills ? edge.first.flatMap { first in edge.contains { differs($0, first) } ? nil : first } : nil
        if let even { look.ground = UIColor(red: Double(even[0]) / 255, green: Double(even[1]) / 255, blue: Double(even[2]) / 255, alpha: 1) }
        // Many files hold their sign a little beside the middle. What counts is what is seen.
        if even != nil || !look.fills {
            var left = side, right = -1, top = side, bottom = -1
            for y in 0..<side { for x in 0..<side {
                let one = color(x, y)
                guard one[3] > (even == nil ? 40 : 250), even.map({ differs(one, $0) }) ?? true else { continue }
                (left, right, top, bottom) = (min(left, x), max(right, x), min(top, y), max(bottom, y))
            } }
            if right > left, bottom > top {
                let parts = Double(side), longer = max(image.size.width, image.size.height, 1)
                look.middle = CGPoint(x: Double(left + right + 1) / 2 / parts, y: Double(top + bottom + 1) / 2 / parts)
                look.extent = max(Double(right + 1 - left) * image.size.width, Double(bottom + 1 - top) * image.size.height) / parts / longer
            }
        }
        looks.setObject(Known(look), forKey: image)
        return look
    }

    /// Dark signs on a transparent ground.
    static func isDark(_ image: UIImage) -> Bool { let look = look(of: image); return !look.fills && look.light < 0.3 }

    /// Icons of websites that nothing refers to any more go, so that the folder follows the history.
    static func keepOnly(_ addresses: [String]) {
        DispatchQueue.global(qos: .utility).async {
            let names = Set(addresses.compactMap(key).map { $0 + ".png" })
            for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where !names.contains(name) { try? FileManager.default.removeItem(at: folder.appending(path: name)) }
        }
    }

    static func clear() {
        memory.removeAllObjects()
        asked = []
        try? FileManager.default.removeItem(at: folder)
    }
}

struct Icon: View {
    let image: UIImage?
    let name: String
    var size: CGFloat = 24
    /// Large ones look like the icons of apps: all have the same shape and size.
    var tiled: Bool?
    @Environment(\.displayScale) private var scale
    /// White as on paper; in light mode the tile needs an edge.
    private static let paper = Color(UIColor { $0.userInterfaceStyle == .dark ? .white : .systemGray6 })

    var body: some View {
        if let image, !Icons.look(of: image).faint {
            let look = Icons.look(of: image), pixels = Icons.pixels(image)
            // One that is too small for its place stands in the middle instead of being blown up.
            // Beside a line of text all have the same size.
            let isTile = tiled ?? (size >= 28), sharp = !isTile || pixels >= size * scale * 0.55, most = sharp ? size : min(size * 0.6, max(pixels / scale * 1.5, size * 0.4))
            let bare = !look.fills || !sharp
            let own = !isTile ? (look.light < 0.3 && !look.fills ? size * 0.8 : most) : bare ? min(most, size * 0.68 / max(look.extent, 0.5)) : size * 1.04
            let longer = max(image.size.width, image.size.height, 1)
            Image(uiImage: image).resizable().interpolation(.high).scaledToFit().frame(width: own, height: own)
                .offset(x: isTile ? (0.5 - look.middle.x) * own * image.size.width / longer : 0, y: isTile ? (0.5 - look.middle.y) * own * image.size.height / longer : 0)
                .frame(width: size, height: size)
                .background(ground(look, bare: bare, isTile: isTile)).clipShape(.rect(cornerRadius: size / 4))
        } else if name == Icons.own {
            Mark().fill(Color(.solenLine)).frame(width: size * 0.9, height: size * 0.9).frame(width: size, height: size)
        } else {
            Text(name.first.map { String($0).uppercased() } ?? "•")
                .font(.system(size: size * 0.55, weight: .semibold, design: .rounded))
                .frame(width: size, height: size)
                .background(.tint.opacity(0.18), in: .rect(cornerRadius: size / 4))
        }
    }

    /// Some signs are white, others black; the tile keeps both visible.
    private func ground(_ look: Icons.Look, bare: Bool, isTile: Bool) -> Color {
        if isTile { return look.ground.map { Color($0) } ?? (!bare ? .clear : look.light > 0.85 && !look.fills ? Color(white: 0.2) : Self.paper) }
        return look.fills ? .clear : look.light < 0.3 ? .white : look.light > 0.9 ? Color(white: 0.35) : .clear
    }
}
