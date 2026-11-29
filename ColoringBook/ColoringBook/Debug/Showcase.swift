import Foundation
import UIKit
import CoreImage

#if DEBUG && targetEnvironment(simulator)
/// Data for App Store screenshots and previews: pages colored like a child
/// would and books with a name, made from a folder on the Mac with fictional
/// families (AI photos, never real ones, MarketingAssets/README.md).
///
/// `-showcaseDir <folder>` names the folder; `-seedShowcase` wipes My pages
/// and My books and fills them from `showcase.json` there. The folder also
/// replaces `tempdrawing_img` for `-sketchTest` and the simulated generator.
enum Showcase {
    struct Manifest: Decodable {
        struct Page: Decodable {
            let art: String
            let photo: String?
            /// Share of the areas colored: 1 is finished, 0 is blank.
            let colored: Double
            /// Light background color, hex, for the area around the people.
            let background: String?
        }
        struct Book: Decodable {
            /// The child's name by language code ("en", "es", "ja"…).
            let name: [String: String]
            let pages: [Int]
            let cover: String?
            let layout: String?
        }
        let pages: [Page]
        let books: [Book]
        /// The photo and page the Create screen shows (`-sketchTest`).
        let createPhoto: String?
        let createCartoon: String?
        let createChibi: String?
    }

    static var folder: URL? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-showcaseDir"), i + 1 < args.count else { return nil }
        return URL(fileURLWithPath: args[i + 1], isDirectory: true)
    }

    /// The number after a flag (`-openPage 2`).
    static func index(after flag: String) -> Int? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return Int(args[i + 1])
    }

    /// A decimal after a flag (`-curlShot 0.4`).
    static func number(after flag: String) -> Double? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return Double(args[i + 1])
    }

    /// A sheet as the reader shows it (white paper, the picture inset unless
    /// it is full-page, CurlPageController), turning from its bottom-right
    /// corner onto the next one. The back of the paper shows the front
    /// faintly, mirrored, as UIKit's curl does.
    static func curl(_ front: UIImage?, _ next: UIImage?, progress: Double) -> UIImage? {
        let size = CGSize(width: 1224, height: 1224 / CurlPageController.sheetRatio)
        func sheet(_ image: UIImage?) -> CIImage? {
            let drawn = UIGraphicsImageRenderer(size: size, format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }()).image { ctx in
                UIColor.white.setFill(); ctx.fill(CGRect(origin: .zero, size: size))
                guard let image else { return }
                let fullPage = abs(image.size.width / image.size.height - CurlPageController.sheetRatio) < 0.02
                let box = CGRect(origin: .zero, size: size).insetBy(dx: fullPage ? 0 : size.width * CurlPageController.margin,
                                                                    dy: fullPage ? 0 : size.width * CurlPageController.margin)
                let scale = min(box.width / image.size.width, box.height / image.size.height)
                let fit = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                image.draw(in: CGRect(x: box.midX - fit.width / 2, y: box.midY - fit.height / 2, width: fit.width, height: fit.height))
            }
            return drawn.cgImage.map { CIImage(cgImage: $0) }
        }
        guard let a = sheet(front), let b = sheet(next), let filter = CIFilter(name: "CIPageCurlWithShadowTransition") else { return nil }
        let extent = a.extent
        let mirrored = a.transformed(by: CGAffineTransform(scaleX: -1, y: 1).translatedBy(x: -extent.width, y: 0))
        let back = CIImage(color: CIColor(red: 1, green: 1, blue: 1, alpha: 0.82)).cropped(to: extent).composited(over: mirrored)
        filter.setValue(a, forKey: kCIInputImageKey)
        filter.setValue(b, forKey: kCIInputTargetImageKey)
        filter.setValue(back, forKey: "inputBacksideImage")
        filter.setValue(CIVector(cgRect: extent), forKey: kCIInputExtentKey)
        filter.setValue(progress, forKey: kCIInputTimeKey)
        filter.setValue(2.5, forKey: kCIInputAngleKey)   // from the bottom-right corner
        filter.setValue(size.width * 0.21, forKey: kCIInputRadiusKey)
        filter.setValue(0.6, forKey: "inputShadowAmount")
        filter.setValue(size.width * 0.085, forKey: "inputShadowSize")
        guard let out = filter.outputImage?.cropped(to: extent),
              let cg = CIContext().createCGImage(out, from: extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    /// The Nth book's child name in the app's language.
    static func childName(_ book: Int) -> String? {
        guard let manifest, manifest.books.indices.contains(book) else { return nil }
        let language = Bundle.main.preferredLocalizations.first ?? "en"
        let names = manifest.books[book].name
        return names[language] ?? names[String(language.prefix(2))] ?? names["en"]
    }

    static var manifest: Manifest? {
        guard let folder, let data = try? Data(contentsOf: folder.appendingPathComponent("showcase.json")) else { return nil }
        return try? JSONDecoder().decode(Manifest.self, from: data)
    }

    static func file(_ name: String?) -> Data? {
        guard let folder, let name else { return nil }
        return try? Data(contentsOf: folder.appendingPathComponent(name))
    }

    @MainActor
    static func seedIfRequested() async {
        guard ProcessInfo.processInfo.arguments.contains("-seedShowcase"), let manifest else { return }
        // A clean shelf.
        PageStore.shared.delete(Set(PageStore.shared.pages.map(\.id)))
        BookStore.shared.delete(Set(BookStore.shared.books.map(\.id)))

        var ids: [UUID] = []
        for page in manifest.pages {
            guard let data = file(page.art), let art = try? LineArt.load(data) else { ids.append(UUID()); continue }
            let photo = file(page.photo).flatMap { try? PhotoPrep.prepare($0, lighten: false) }?.jpeg
            let session = ColoringSession(art: art, photo: photo)
            color(session, photo: file(page.photo), share: page.colored,
                  background: page.background.flatMap { UInt32($0, radix: 16) }.map(RGBA.init(hex:)))
            ids.append(session.pageID)
            PageStore.shared.save(session, force: true)
            // Saved one after another, so My pages lists them in this order
            // (newest first: the last page in the file shows first).
            try? await Task.sleep(for: .milliseconds(400))
        }
        try? await Task.sleep(for: .seconds(1))
        PageStore.shared.refresh()

        let language = Bundle.main.preferredLocalizations.first ?? "en"
        for book in manifest.books.reversed() {
            let name = book.name[language] ?? book.name[String(language.prefix(2))] ?? book.name["en"] ?? ""
            var stored = StoredBook(name: name, pageIDs: book.pages.compactMap { ids.indices.contains($0) ? ids[$0] : nil })
            stored.coverArt = book.cover
            if let layout = book.layout.flatMap(BookLayout.init(rawValue:)) { stored.layout = layout }
            BookStore.shared.save(stored)
            try? await Task.sleep(for: .milliseconds(200))
        }
        print("Showcase: seeded \(ids.count) pages, \(manifest.books.count) books (\(language))")
    }

    /// Fills the page's areas with the photo's own colors, a little brighter,
    /// as a child coloring "like the photo" would: skin, hair and clothes come
    /// out right without hand-picking a color per area.
    @MainActor
    private static func color(_ session: ColoringSession, photo: Data?, share: Double, background: RGBA?) {
        for (point, color) in plan(session, photo: photo, share: share, background: background) {
            session.color = color
            session.pattern = nil
            session.fill(atPage: point)
        }
    }

    /// The same coloring, one area at a time, for the App Preview video:
    /// the background first, then the big areas, then the small ones.
    @MainActor
    static func colorAnimated(_ session: ColoringSession, background: RGBA? = RGBA(hex: 0xFFF1C9), step: Duration = .milliseconds(140)) async {
        session.tool = .fill
        for (point, color) in plan(session, photo: session.photoData, share: 1, background: background) {
            session.color = color
            session.pattern = nil
            session.fill(atPage: point)
            try? await Task.sleep(for: step)
        }
    }

    @MainActor
    private static func plan(_ session: ColoringSession, photo: Data?, share: Double, background: RGBA?) -> [(CGPoint, RGBA)] {
        let art = session.art
        let w = art.width, h = art.height
        var label = [Int32](repeating: -1, count: w * h)
        var regions: [(seed: Int, area: Int, touchesEdge: Bool, touchesDrawing: Bool, sum: (Int, Int, Int), count: Int)] = []
        // The drawing's own border: the area around the people reaches it.
        let box = (art.drawing == .zero ? CGRect(x: 0, y: 0, width: w, height: h) : art.drawing).insetBy(dx: 4, dy: 4)
        let pixels = photoPixels(photo, in: art)
        var stack: [Int] = []
        for start in 0..<(w * h) where art.barrier[start] == 0 && label[start] < 0 {
            let id = Int32(regions.count)
            var area = 0, edge = false, rim = false, r = 0, g = 0, b = 0, n = 0
            label[start] = id
            stack.append(start)
            while let p = stack.popLast() {
                area += 1
                let x = p % w, y = p / w
                if x == 0 || y == 0 || x == w - 1 || y == h - 1 { edge = true }
                if !box.contains(CGPoint(x: x, y: y)) { rim = true }
                if let pixels, area % 7 == 0 {
                    let q = p * 4
                    if pixels[q + 3] > 0 { r += Int(pixels[q]); g += Int(pixels[q + 1]); b += Int(pixels[q + 2]); n += 1 }
                }
                for q in [p - 1, p + 1, p - w, p + w] where q >= 0 && q < w * h {
                    if (q == p - 1 && x == 0) || (q == p + 1 && x == w - 1) { continue }
                    if art.barrier[q] == 0 && label[q] < 0 { label[q] = id; stack.append(q) }
                }
            }
            regions.append((start, area, edge, rim, (r, g, b), n))
        }
        var steps: [(area: Int, point: CGPoint, color: RGBA, isBackground: Bool)] = []
        let minArea = w * h / 2500
        // The area around the people is the biggest one reaching the
        // drawing's border; bodies cut off by the border are smaller.
        let largestRim = regions.filter { $0.touchesDrawing && !$0.touchesEdge }.map(\.area).max() ?? 0
        var generator = SplitMix(seed: UInt64(w * 31 + regions.count))
        for region in regions where region.area >= minArea {
            let point = CGPoint(x: region.seed % w, y: region.seed / w)
            if region.touchesEdge {
                // The paper margin around the frame stays white.
                continue
            } else if region.touchesDrawing && (region.area == largestRim || region.area > w * h / 20) {
                // The space around the people: a soft color, or left white.
                guard let background else { continue }
                steps.append((region.area, point, background, true))
            } else {
                guard Double.random(in: 0..<1, using: &generator) < share, region.count > 0 else { continue }
                steps.append((region.area, point, crayon(region.sum.0 / region.count, region.sum.1 / region.count, region.sum.2 / region.count), false))
            }
        }
        return steps.sorted { ($0.isBackground ? 1 : 0, $0.area) > ($1.isBackground ? 1 : 0, $1.area) }.map { ($0.point, $0.color) }
    }

    /// The photo drawn into the page's drawing area, RGBA at page size.
    private static func photoPixels(_ data: Data?, in art: LineArt) -> [UInt8]? {
        guard let data, let image = UIImage(data: data)?.cgImage else { return nil }
        var buffer = [UInt8](repeating: 0, count: art.width * art.height * 4)
        let drawn = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: art.width, height: art.height, bitsPerComponent: 8,
                                      bytesPerRow: art.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            // Page pixels count from the top; Core Graphics from the bottom.
            let rect = art.drawing == .zero ? CGRect(x: 0, y: 0, width: art.width, height: art.height) : art.drawing
            // Aspect-fill the photo into the drawing, as the model framed it.
            let scale = max(rect.width / CGFloat(image.width), rect.height / CGFloat(image.height))
            let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
            let target = CGRect(x: rect.midX - size.width / 2, y: CGFloat(art.height) - rect.midY - size.height / 2,
                                width: size.width, height: size.height)
            ctx.clip(to: CGRect(x: rect.minX, y: CGFloat(art.height) - rect.maxY, width: rect.width, height: rect.height))
            ctx.draw(image, in: target)
            return true
        }
        return drawn ? buffer : nil
    }

    /// A photo color as a crayon would give it: brighter and a bit more
    /// saturated, never muddy.
    private static func crayon(_ r: Int, _ g: Int, _ b: Int) -> RGBA {
        var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
        UIColor(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
            .getHue(&h, saturation: &s, brightness: &v, alpha: &a)
        let out = UIColor(hue: h, saturation: min(1, s * 1.25 + 0.05), brightness: min(1, v * 1.1 + 0.08), alpha: 1)
        var rr: CGFloat = 0, gg: CGFloat = 0, bb: CGFloat = 0
        out.getRed(&rr, green: &gg, blue: &bb, alpha: &a)
        return RGBA(UInt8(rr * 255), UInt8(gg * 255), UInt8(bb * 255))
    }

    /// A tiny repeatable random source, so a page colors the same each run.
    private struct SplitMix: RandomNumberGenerator {
        var seed: UInt64
        mutating func next() -> UInt64 {
            seed &+= 0x9E3779B97F4A7C15
            var z = seed
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
    }
}
#endif
