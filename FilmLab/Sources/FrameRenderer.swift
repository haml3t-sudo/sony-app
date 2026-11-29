import UIKit

/// Draws the processed photo inside a film-print style border with the EXIF caption + watermark.
enum FrameRenderer {
    static func caption(info: PhotoInfo, settings: EditSettings) -> String {
        let lens = !settings.lensOverride.isEmpty ? settings.lensOverride : (info.lens.isEmpty ? AppSettings.shared.lensFallback : info.lens)
        let film = settings.film == "orig" ? "" : settings.preset.label
        let parts = [info.cameraName.uppercased(), lens, film, info.shutter, info.aperture, info.iso]
        return parts.filter { !$0.isEmpty }.joined(separator: "   ")
    }

    static func compose(_ photo: CGImage, info: PhotoInfo, settings: EditSettings,
                        watermark: String?) -> UIImage {
        let w = CGFloat(photo.width), h = CGFloat(photo.height)
        let short = min(w, h)
        let style = settings.frame
        let side: CGFloat, top: CGFloat, bottom: CGFloat
        switch style {
        case .none: side = 0; top = 0; bottom = 0
        case .polaroid: side = short * 0.05; top = short * 0.05; bottom = short * 0.2
        default: side = short * 0.035; top = short * 0.035; bottom = short * 0.1
        }
        let size = CGSize(width: w + side * 2, height: h + top + bottom)
        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.scale = 1
        fmt.opaque = true
        if #available(iOS 12.0, *) { fmt.preferredRange = .standard }
        let bg: UIColor = style == .black ? UIColor(white: 0.06, alpha: 1) : UIColor(white: 0.97, alpha: 1)
        let fg: UIColor = style == .black ? UIColor(white: 0.62, alpha: 1) : UIColor(white: 0.52, alpha: 1)
        let fontSize = max(9, short * (style == .polaroid ? 0.03 : 0.022))
        let captionText = settings.showInfo ? caption(info: info, settings: settings) : ""

        return UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
            bg.setFill(); ctx.fill(CGRect(origin: .zero, size: size))
            UIImage(cgImage: photo).draw(in: CGRect(x: side, y: top, width: w, height: h))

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
                if !captionText.isEmpty {
                    let s = NSAttributedString(string: captionText, attributes: attrs)
                    s.draw(at: CGPoint(x: w - pad - s.size().width, y: h - pad - s.size().height))
                }
                return
            }
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: fg, .kern: fontSize * 0.08, .paragraphStyle: para]
            let y = top + h + (bottom - font.lineHeight) / 2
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
        guard let processed = engine.render(engine.process(CIImage(cgImage: src), settings)) else { return nil }
        let wm = settings.watermarkOn ? app.watermark : nil
        let image = compose(processed, info: info, settings: settings, watermark: wm)
        guard let data = image.jpegData(compressionQuality: CGFloat(app.jpegQuality)) else { return nil }
        let stem = item.url.deletingPathExtension().lastPathComponent
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("\(stem)_\(settings.film).jpg")
        try? FileManager.default.removeItem(at: out)
        do { try data.write(to: out) } catch { return nil }
        return out
    }
}
