import Foundation
import ImageIO

/// EXIF summary used for the frame caption and the info panel.
struct PhotoInfo {
    var make = ""
    var model = ""
    var lens = ""
    var shutter = ""
    var aperture = ""
    var iso = ""
    var focal = ""
    var date = ""
    var width = 0
    var height = 0

    /// "ILCE-6700" → "A6700", "ILCE-7C" → "A7C"
    var cameraName: String {
        var m = model.trimmingCharacters(in: .whitespaces)
        if m.hasPrefix("ILCE-") { m = "A" + m.dropFirst(5) }
        else if m.hasPrefix("ILME-") { m = String(m.dropFirst(5)) }
        let mk = make.uppercased()
        if m.isEmpty { return mk }
        return mk.isEmpty || m.uppercased().hasPrefix(mk) ? m : "\(mk) \(m)"
    }

    static func read(_ url: URL) -> PhotoInfo {
        var info = PhotoInfo()
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else { return info }
        info.width = props[kCGImagePropertyPixelWidth] as? Int ?? 0
        info.height = props[kCGImagePropertyPixelHeight] as? Int ?? 0
        if let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            info.make = (tiff[kCGImagePropertyTIFFMake] as? String ?? "").trimmingCharacters(in: .whitespaces)
            info.model = (tiff[kCGImagePropertyTIFFModel] as? String ?? "").trimmingCharacters(in: .whitespaces)
        }
        if let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            if let t = exif[kCGImagePropertyExifExposureTime] as? Double, t > 0 {
                info.shutter = t >= 0.5 ? String(format: "%gs", (t * 10).rounded() / 10) : "1/\(Int((1 / t).rounded()))s"
            }
            if let f = exif[kCGImagePropertyExifFNumber] as? Double, f > 0 { info.aperture = String(format: "f/%g", f) }
            if let iso = (exif[kCGImagePropertyExifISOSpeedRatings] as? [Int])?.first { info.iso = "ISO \(iso)" }
            if let fl = exif[kCGImagePropertyExifFocalLength] as? Double, fl > 0 { info.focal = "\(Int(fl.rounded()))mm" }
            if let lens = exif[kCGImagePropertyExifLensModel] as? String {
                let l = lens.trimmingCharacters(in: .whitespaces)
                if !l.isEmpty && !l.hasPrefix("--") { info.lens = l }
            }
            info.date = exif[kCGImagePropertyExifDateTimeOriginal] as? String ?? ""
        }
        return info
    }
}
