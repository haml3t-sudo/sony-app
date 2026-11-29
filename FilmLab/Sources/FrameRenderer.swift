import UIKit

/// Draws the processed photo with dust / date stamp, inside a film-print style border with
/// the EXIF caption + watermark.
enum FrameRenderer {
    static func caption(info: PhotoInfo, settings: EditSettings) -> String {
        let lens = !settings.lensOverride.isEmpty ? settings.lensOverride : (info.lens.isEmpty ? AppSettings.shared.lensFallback : info.lens)
        let film = settings.film == "orig" ? "" : settings.preset.label
        let parts = [info.cameraName.uppercased(), lens, film, info.shutter, info.aperture, info.iso]
        return parts.filter { !$0.isEmpty }.joined(separator: "   ")
    }

    /// "2026:11:29 10:22:33" → "'26 11 29" (classic camera date imprint)
    static func dateImprint(_ exifDate: String) -> String {
        let p = exifDate.split(whereSeparator: { $0 == ":" || $0 == " " })
        if p.count >= 3, p[0].count == 4 { return "'\(p[0].suffix(2)) \(p[1]) \(p[2])" }
        let f = DateFormatter(); f.dateFormat = "''yy MM dd"
        return f.string(from: Date())
    }

    // MARK: overlays drawn on the photo

    private struct RNG {
        var s: UInt64
        mutating func next() -> UInt64 {
            s &+= 0x9E3779B97F4A7C15
            var z = s
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
        mutating func unit() -> CGFloat { return CGFloat(next() % 1_000_000) / 1_000_000 }
    }

    private static func drawDust(in r: CGRect, amount: Double, seed: UInt64) {
        guard amount > 0.001 else { return }
        var rng = RNG(s: seed ^ 0xD057)
        let short = min(r.width, r.height)
        for _ in 0..<Int(amount * 160) {
            let x = r.minX + rng.unit() * r.width, y = r.minY + rng.unit() * r.height
            let d = short * (0.0012 + rng.unit() * 0.004)
            let light = rng.unit() < 0.7
            (light ? UIColor(white: 1, alpha: 0.35 + rng.unit() * 0.45) : UIColor(white: 0, alpha: 0.3 + rng.unit() * 0.3)).setFill()
            UIBezierPath(ovalIn: CGRect(x: x, y: y, width: d, height: d * (0.6 + rng.unit() * 0.8))).fill()
        }
        // hairs
        for _ in 0..<Int(amount * 6) {
            let p0 = CGPoint(x: r.minX + rng.unit() * r.width, y: r.minY + rng.unit() * r.height)
            let len = short * (0.03 + rng.unit() * 0.06)
            let p = UIBezierPath()
            p.move(to: p0)
            p.addCurve(to: CGPoint(x: p0.x + (rng.unit() - 0.5) * len * 2, y: p0.y + (rng.unit() - 0.5) * len * 2),
                       controlPoint1: CGPoint(x: p0.x + (rng.unit() - 0.5) * len * 2, y: p0.y + (rng.unit() - 0.5) * len * 2),
                       controlPoint2: CGPoint(x: p0.x + (rng.unit() - 0.5) * len * 2, y: p0.y + (rng.unit() - 0.5) * len * 2))
            p.lineWidth = max(1, short * 0.0012)
            UIColor(white: 1, alpha: 0.5).setStroke()
            p.stroke()
        }
        // long vertical scratches
        for _ in 0..<Int(amount * 3) {
            let x = r.minX + rng.unit() * r.width
            let p = UIBezierPath()
            p.move(to: CGPoint(x: x, y: r.minY + rng.unit() * r.height * 0.3))
            p.addLine(to: CGPoint(x: x + (rng.unit() - 0.5) * short * 0.02, y: r.maxY - rng.unit() * r.height * 0.3))
            p.lineWidth = max(1, short * 0.0008)
            UIColor(white: 1, alpha: 0.25).setStroke()
            p.stroke()
        }
    }

    private static func drawDateStamp(in r: CGRect, text: String) {
        let short = min(r.width, r.height)
        let size = max(10, short * 0.042)
        let font = UIFont(name: "Courier-Bold", size: size) ?? UIFont.monospacedDigitSystemFont(ofSize: size, weight: .bold)
        let orange = UIColor(red: 1, green: 0.55, blue: 0.12, alpha: 0.92)
        let glow = NSShadow(); glow.shadowColor = UIColor(red: 1, green: 0.35, blue: 0, alpha: 0.9); glow.shadowBlurRadius = size * 0.45
        let s = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: orange, .shadow: glow, .kern: size * 0.12])
        let sz = s.size()
        s.draw(at: CGPoint(x: r.maxX - short * 0.06 - sz.width, y: r.maxY - short * 0.06 - sz.height))
    }

    // MARK: compose

    static func compose(_ photo: CGImage, info: PhotoInfo, settings: EditSettings,
                        watermark: String?, seedName: String = "") -> UIImage {
        let w = CGFloat(photo.width), h = CGFloat(photo.height)
        let short = min(w, h)
        let style = settings.frame
        let side: CGFloat, top: CGFloat, bottom: CGFloat
        switch style {
        case .none: side = 0; top = 0; bottom = 0
        case .polaroid: side = short * 0.05; top = short * 0.05; bottom = short * 0.2
        case .negative: side = short * 0.03; top = short * 0.13; bottom = short * 0.13
        default: side = short * 0.035; top = short * 0.035; bottom = short * 0.1
        }
        let size = CGSize(width: w + side * 2, height: h + top + bottom)
        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.scale = 1
        fmt.opaque = true
        if #available(iOS 12.0, *) { fmt.preferredRange = .standard }
        let bg: UIColor
        let fg: UIColor
        switch style {
        case .black: bg = UIColor(white: 0.06, alpha: 1); fg = UIColor(white: 0.62, alpha: 1)
        case .negative: bg = UIColor(red: 0.07, green: 0.05, blue: 0.04, alpha: 1); fg = UIColor(red: 1, green: 0.62, blue: 0.25, alpha: 0.9)
        default: bg = UIColor(white: 0.97, alpha: 1); fg = UIColor(white: 0.52, alpha: 1)
        }
        let fontSize = max(9, short * (style == .polaroid ? 0.03 : 0.022))
        let captionText = settings.showInfo ? caption(info: info, settings: settings) : ""
        let seed = FilmEngine.seed(for: seedName)
        let photoRect = CGRect(x: side, y: top, width: w, height: h)

        return UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
            bg.setFill(); ctx.fill(CGRect(origin: .zero, size: size))
            UIImage(cgImage: photo).draw(in: photoRect)
            drawDust(in: photoRect, amount: settings.dust, seed: seed)
            if settings.dateStamp { drawDateStamp(in: photoRect, text: dateImprint(info.date)) }

            let font = UIFont.systemFont(ofSize: fontSize, weight: .regular)
            let para = NSMutableParagraphStyle(); para.lineBreakMode = .byTruncatingTail
            if style == .none {
                // overlay on the photo itself
                let shadow = NSShadow(); shadow.shadowColor = UIColor(white: 0, alpha: 0.6); shadow.shadowBlurRadius = fontSize * 0.4
                let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor(white: 1, alpha: 0.9), .shadow: shadow]
                let pad = short * 0.03
                if let wm = watermark, !wm.isEmpty {
                    let s = NSAttributedString(string: wm, attributes: attrs)
                    s.draw(at: CGPoint(x: pad, y: h - pad - s.size().height))
                }
                if !captionText.isEmpty && !settings.dateStamp {
                    let s = NSAttributedString(string: captionText, attributes: attrs)
                    s.draw(at: CGPoint(x: w - pad - s.size().width, y: h - pad - s.size().height))
                }
                return
            }
            if style == .negative {
                // sprocket holes in both bands + edge print
                let holeW = short * 0.04, holeH = short * 0.055, pitch = short * 0.085
                UIColor(white: 0.93, alpha: 0.95).setFill()
                var x = side + pitch * 0.3
                while x + holeW < size.width - side * 0.5 {
                    for bandY in [top * 0.42, top + h + bottom * 0.36] {   // bottom holes sit high: caption goes below them
                        UIBezierPath(roundedRect: CGRect(x: x, y: bandY - holeH / 2, width: holeW, height: holeH),
                                     cornerRadius: holeW * 0.22).fill()
                    }
                    x += pitch
                }
                let digits = seedName.filter { $0.isNumber }
                let frameNo = (Int(digits.suffix(3)) ?? 0) % 36 + 1
                let edge = NSAttributedString(string: "\(settings.preset.label)    ▸ \(frameNo)    \(frameNo)A", attributes: [
                    .font: UIFont.systemFont(ofSize: fontSize * 0.9, weight: .bold), .foregroundColor: fg, .kern: fontSize * 0.15])
                edge.draw(at: CGPoint(x: side + short * 0.02, y: top * 0.82 - edge.size().height / 2))
            }
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: fg, .kern: fontSize * 0.08, .paragraphStyle: para]
            let y = style == .negative
                ? size.height - bottom * 0.08 - font.lineHeight
                : top + h + (bottom - font.lineHeight) / 2
            var leftWidth: CGFloat = 0
            if let wm = watermark, !wm.isEmpty {
                let s = NSAttributedString(string: wm, attributes: attrs)
                leftWidth = s.size().width + fontSize * 2
                s.draw(at: CGPoint(x: side, y: y))
            }
            if !captionText.isEmpty {
                let s = NSAttributedString(string: captionText, attributes: attrs)
                let maxW = w - leftWidth
                let sw = min(s.size().width, maxW)
                s.draw(with: CGRect(x: side + w - sw, y: y, width: sw, height: font.lineHeight * 1.2),
                       options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
            }
        }
    }

    /// Full export pipeline: decode at export size → film → frame → JPEG file in tmp.
    static func export(item: PhotoItem, settings: EditSettings) -> URL? {
        let app = AppSettings.shared
        let info = PhotoInfo.read(item.url)
        let longEdge = app.exportLong > 0 ? app.exportLong : max(info.width, info.height, 2000)
        guard let src = FilmEngine.loadImage(item.url, maxPixel: longEdge) else { return nil }
        let engine = FilmEngine.shared
        let seed = FilmEngine.seed(for: item.name)
        guard let processed = engine.render(engine.process(CIImage(cgImage: src), settings, seed: seed)) else { return nil }
        let wm = settings.watermarkOn ? app.watermark : nil
        let image = compose(processed, info: info, settings: settings, watermark: wm, seedName: item.name)
        guard let data = image.jpegData(compressionQuality: CGFloat(app.jpegQuality)) else { return nil }
        let stem = item.url.deletingPathExtension().lastPathComponent
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("\(stem)_\(settings.retro.isEmpty ? settings.film : settings.retro).jpg")
        try? FileManager.default.removeItem(at: out)
        do { try data.write(to: out) } catch { return nil }
        return out
    }
}
