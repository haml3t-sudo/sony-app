import Foundation
import CoreImage
import CoreGraphics
import ImageIO

// MARK: - Film presets

struct FilmPreset {
    let id: String
    let name: String
    var mono = false
    /// Tone curves (input, output) in 0...1. For mono only `r` is used.
    var r: [(Double, Double)] = [(0, 0), (1, 1)]
    var g: [(Double, Double)] = [(0, 0), (1, 1)]
    var b: [(Double, Double)] = [(0, 0), (1, 1)]
    var sat = 1.0
    var mix = (0.30, 0.59, 0.11)            // mono channel mixer
    var shadowTint = (0.0, 0.0, 0.0)        // added to shadows
    var highTint = (0.0, 0.0, 0.0)          // added to highlights
    var fade = 0.0                          // lifted blacks
    var grain = 0.25                        // default grain 0...1
    var grainSize = 1.0
    var label: String { return name.uppercased() }

    init(_ id: String, _ name: String) { self.id = id; self.name = name }

    static let all: [FilmPreset] = {
        var list: [FilmPreset] = []
        list.append(FilmPreset("orig", "Orijinal").with { $0.grain = 0 })

        list.append(FilmPreset("portra", "Portra 400").with {
            $0.r = [(0, 0.04), (0.25, 0.27), (0.5, 0.53), (0.75, 0.78), (1, 0.98)]
            $0.g = [(0, 0.035), (0.25, 0.26), (0.5, 0.51), (0.75, 0.76), (1, 0.97)]
            $0.b = [(0, 0.05), (0.25, 0.24), (0.5, 0.47), (0.75, 0.72), (1, 0.93)]
            $0.sat = 0.88; $0.highTint = (0.02, 0.01, -0.01); $0.grain = 0.2
        })
        list.append(FilmPreset("gold", "Gold 200").with {
            $0.r = [(0, 0.03), (0.25, 0.29), (0.5, 0.56), (0.75, 0.81), (1, 1)]
            $0.g = [(0, 0.02), (0.25, 0.26), (0.5, 0.52), (0.75, 0.77), (1, 0.97)]
            $0.b = [(0, 0.03), (0.25, 0.2), (0.5, 0.43), (0.75, 0.68), (1, 0.88)]
            $0.sat = 1.08; $0.grain = 0.28
        })
        list.append(FilmPreset("ektar", "Ektar 100").with {
            $0.r = [(0, 0), (0.25, 0.22), (0.5, 0.52), (0.75, 0.8), (1, 1)]
            $0.g = [(0, 0), (0.25, 0.21), (0.5, 0.5), (0.75, 0.78), (1, 1)]
            $0.b = [(0, 0.01), (0.25, 0.21), (0.5, 0.48), (0.75, 0.76), (1, 0.97)]
            $0.sat = 1.3; $0.grain = 0.1
        })
        list.append(FilmPreset("800t", "800T").with {
            $0.r = [(0, 0.03), (0.25, 0.22), (0.5, 0.49), (0.75, 0.77), (1, 0.98)]
            $0.g = [(0, 0.05), (0.25, 0.25), (0.5, 0.51), (0.75, 0.78), (1, 0.98)]
            $0.b = [(0, 0.09), (0.25, 0.31), (0.5, 0.56), (0.75, 0.8), (1, 1)]
            $0.sat = 0.95; $0.shadowTint = (-0.03, 0.02, 0.05); $0.highTint = (0.04, 0.0, -0.02); $0.grain = 0.35
        })
        list.append(FilmPreset("400d", "400D").with {
            $0.r = [(0, 0.03), (0.25, 0.26), (0.5, 0.52), (0.75, 0.77), (1, 0.97)]
            $0.g = [(0, 0.03), (0.25, 0.25), (0.5, 0.51), (0.75, 0.76), (1, 0.96)]
            $0.b = [(0, 0.04), (0.25, 0.25), (0.5, 0.5), (0.75, 0.74), (1, 0.94)]
            $0.sat = 0.92; $0.fade = 0.02; $0.grain = 0.3
        })
        list.append(FilmPreset("vista", "Vista 200").with {
            $0.r = [(0, 0.02), (0.25, 0.24), (0.5, 0.51), (0.75, 0.78), (1, 0.99)]
            $0.g = [(0, 0.04), (0.25, 0.27), (0.5, 0.53), (0.75, 0.79), (1, 0.99)]
            $0.b = [(0, 0.05), (0.25, 0.26), (0.5, 0.5), (0.75, 0.75), (1, 0.95)]
            $0.sat = 1.12; $0.shadowTint = (-0.01, 0.02, 0.01); $0.grain = 0.25
        })
        list.append(FilmPreset("metropolis", "Metropolis").with {
            $0.r = [(0, 0.02), (0.25, 0.19), (0.5, 0.5), (0.75, 0.82), (1, 0.98)]
            $0.g = [(0, 0.02), (0.25, 0.2), (0.5, 0.5), (0.75, 0.81), (1, 0.97)]
            $0.b = [(0, 0.03), (0.25, 0.2), (0.5, 0.48), (0.75, 0.78), (1, 0.94)]
            $0.sat = 0.55; $0.shadowTint = (0.0, 0.01, 0.02); $0.highTint = (0.03, 0.02, 0.0); $0.grain = 0.2
        })
        list.append(FilmPreset("acros", "Acros 100").with {
            $0.mono = true; $0.mix = (0.25, 0.62, 0.13)
            $0.r = [(0, 0.01), (0.25, 0.22), (0.5, 0.5), (0.75, 0.79), (1, 1)]
            $0.grain = 0.15; $0.grainSize = 0.8
        })
        list.append(FilmPreset("trix", "Tri-X 400").with {
            $0.mono = true; $0.mix = (0.35, 0.55, 0.10)
            $0.r = [(0, 0), (0.2, 0.12), (0.5, 0.5), (0.8, 0.9), (1, 1)]
            $0.grain = 0.45; $0.grainSize = 1.3
        })
        list.append(FilmPreset("doublex", "Double-X").with {
            $0.mono = true; $0.mix = (0.4, 0.5, 0.1)
            $0.r = [(0, 0.05), (0.25, 0.23), (0.5, 0.5), (0.75, 0.8), (1, 0.96)]
            $0.grain = 0.35; $0.grainSize = 1.1
        })
        list.append(FilmPreset("hp5", "HP5 Plus").with {
            $0.mono = true; $0.mix = (0.3, 0.58, 0.12)
            $0.r = [(0, 0.04), (0.25, 0.26), (0.5, 0.52), (0.75, 0.78), (1, 0.97)]
            $0.grain = 0.4; $0.grainSize = 1.2
        })
        list.append(FilmPreset("leicamono", "Leica Mono").with {
            $0.mono = true; $0.mix = (0.3, 0.59, 0.11)
            $0.r = [(0, 0), (0.15, 0.08), (0.5, 0.5), (0.85, 0.93), (1, 1)]
            $0.grain = 0.05
        })
        return list
    }()

    static func byId(_ id: String) -> FilmPreset { return all.first { $0.id == id } ?? all[0] }

    func with(_ f: (inout FilmPreset) -> Void) -> FilmPreset { var c = self; f(&c); return c }
}

// MARK: - Per-photo edit settings

enum FrameStyle: String, Codable, CaseIterable {
    case white, black, polaroid, none
    var title: String {
        switch self {
        case .white: return "Beyaz"
        case .black: return "Siyah"
        case .polaroid: return "Polaroid"
        case .none: return "Yok"
        }
    }
}

struct EditSettings: Codable, Equatable {
    var film = "trix"
    var strength = 1.0      // 0...1
    var grain: Double? = nil // nil = preset default
    var grainSize = 1.0
    var exposure = 0.0      // EV -2...2
    var temperature = 0.0   // -100...100
    var tint = 0.0          // -100...100
    var contrast = 0.0      // -50...50
    var saturation = 0.0    // -100...100
    var highlights = 0.0    // -100...0
    var shadows = 0.0       // -100...100
    var vignette = 0.0      // 0...1
    var frame = FrameStyle.white
    var showInfo = true
    var lensOverride = ""
    var watermarkOn = true

    /// Defaults for photos received from another device (already edited there).
    static var received: EditSettings {
        var e = EditSettings(); e.film = "orig"; e.grain = 0; e.frame = .none; e.showInfo = false; e.watermarkOn = false
        return e
    }

    var preset: FilmPreset { return FilmPreset.byId(film) }
    var effectiveGrain: Double { return grain ?? preset.grain }
}

// MARK: - Engine

final class FilmEngine {
    static let shared = FilmEngine()
    let context: CIContext
    private var cubeCache: [String: Data] = [:]
    private let lock = NSLock()
    private let cubeSize = 32

    private init() {
        context = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      .cacheIntermediates: false])
    }

    // Monotone cubic (Fritsch–Carlson) curve → 256 entry table
    static func curveTable(_ pts: [(Double, Double)]) -> [Double] {
        let n = pts.count
        if n < 2 { return (0..<256).map { Double($0) / 255 } }
        var d = [Double](repeating: 0, count: n - 1), m = [Double](repeating: 0, count: n)
        for i in 0..<(n - 1) { d[i] = (pts[i + 1].1 - pts[i].1) / max(1e-6, pts[i + 1].0 - pts[i].0) }
        m[0] = d[0]; m[n - 1] = d[n - 2]
        for i in 1..<(n - 1) { m[i] = d[i - 1] * d[i] <= 0 ? 0 : (d[i - 1] + d[i]) / 2 }
        for i in 0..<(n - 1) where d[i] != 0 {
            let a = m[i] / d[i], b = m[i + 1] / d[i], s = a * a + b * b
            if s > 9 { let t = 3 / s.squareRoot(); m[i] = t * a * d[i]; m[i + 1] = t * b * d[i] }
        }
        return (0..<256).map { k -> Double in
            let x = Double(k) / 255
            var i = 0
            while i < n - 2 && x > pts[i + 1].0 { i += 1 }
            let h = pts[i + 1].0 - pts[i].0
            let t = min(1, max(0, (x - pts[i].0) / max(1e-6, h)))
            let t2 = t * t, t3 = t2 * t
            let y = (2 * t3 - 3 * t2 + 1) * pts[i].1 + (t3 - 2 * t2 + t) * h * m[i]
                + (-2 * t3 + 3 * t2) * pts[i + 1].1 + (t3 - t2) * h * m[i + 1]
            return min(1, max(0, y))
        }
    }

    private func cube(for p: FilmPreset, strength: Double) -> Data {
        let key = "\(p.id)-\(Int(strength * 100))"
        lock.lock(); defer { lock.unlock() }
        if let c = cubeCache[key] { return c }
        let cr = FilmEngine.curveTable(p.r), cg = FilmEngine.curveTable(p.g), cb = FilmEngine.curveTable(p.b)
        func lookup(_ t: [Double], _ v: Double) -> Double {
            let f = min(255, max(0, v * 255)); let i = Int(f); let j = min(255, i + 1); let w = f - Double(i)
            return t[i] * (1 - w) + t[j] * w
        }
        let n = cubeSize
        var data = [Float](repeating: 0, count: n * n * n * 4)
        var idx = 0
        for bi in 0..<n {
            for gi in 0..<n {
                for ri in 0..<n {
                    let r0 = Double(ri) / Double(n - 1), g0 = Double(gi) / Double(n - 1), b0 = Double(bi) / Double(n - 1)
                    var r: Double, g: Double, b: Double
                    if p.mono {
                        let l = r0 * p.mix.0 + g0 * p.mix.1 + b0 * p.mix.2
                        let v = lookup(cr, l); r = v; g = v; b = v
                    } else {
                        let l = 0.2126 * r0 + 0.7152 * g0 + 0.0722 * b0
                        r = l + (r0 - l) * p.sat; g = l + (g0 - l) * p.sat; b = l + (b0 - l) * p.sat
                        r = lookup(cr, r); g = lookup(cg, g); b = lookup(cb, b)
                    }
                    let t = 0.2126 * r + 0.7152 * g + 0.0722 * b
                    let ws = (1 - t) * (1 - t), wh = t * t
                    r += p.shadowTint.0 * ws + p.highTint.0 * wh
                    g += p.shadowTint.1 * ws + p.highTint.1 * wh
                    b += p.shadowTint.2 * ws + p.highTint.2 * wh
                    r = p.fade + r * (1 - p.fade); g = p.fade + g * (1 - p.fade); b = p.fade + b * (1 - p.fade)
                    r = r0 + (r - r0) * strength; g = g0 + (g - g0) * strength; b = b0 + (b - b0) * strength
                    data[idx] = Float(min(1, max(0, r)))
                    data[idx + 1] = Float(min(1, max(0, g)))
                    data[idx + 2] = Float(min(1, max(0, b)))
                    data[idx + 3] = 1
                    idx += 4
                }
            }
        }
        let d = data.withUnsafeBufferPointer { Data(buffer: $0) }
        cubeCache[key] = d
        return d
    }

    /// Applies all edits. `referenceLong` keeps grain size visually equal between preview and export.
    func process(_ input: CIImage, _ s: EditSettings, peaking: Bool = false) -> CIImage {
        let extent = input.extent
        var img = input
        if s.exposure != 0 { img = img.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: s.exposure]) }
        if s.temperature != 0 || s.tint != 0 {
            img = img.applyingFilter("CITemperatureAndTint", parameters: [
                "inputNeutral": CIVector(x: CGFloat(6500 + s.temperature * 35), y: CGFloat(s.tint)),
                "inputTargetNeutral": CIVector(x: 6500, y: 0),
            ])
        }
        if s.highlights != 0 || s.shadows != 0 {
            img = img.applyingFilter("CIHighlightShadowAdjust", parameters: [
                "inputHighlightAmount": 1 + s.highlights / 100,
                "inputShadowAmount": s.shadows / 100,
            ])
        }
        if s.contrast != 0 || s.saturation != 0 {
            img = img.applyingFilter("CIColorControls", parameters: [
                kCIInputContrastKey: 1 + s.contrast / 100,
                kCIInputSaturationKey: 1 + s.saturation / 100,
                kCIInputBrightnessKey: 0,
            ])
        }
        let p = s.preset
        if p.id != "orig" {
            img = img.applyingFilter("CIColorCubeWithColorSpace", parameters: [
                "inputCubeDimension": cubeSize,
                "inputCubeData": cube(for: p, strength: s.strength),
                "inputColorSpace": CGColorSpace(name: CGColorSpace.sRGB)!,
            ])
        }
        if s.vignette > 0 {
            let diag = hypot(extent.width, extent.height)
            img = img.applyingFilter("CIVignetteEffect", parameters: [
                kCIInputCenterKey: CIVector(x: extent.midX, y: extent.midY),
                kCIInputRadiusKey: diag * 0.42,
                kCIInputIntensityKey: s.vignette * 0.9,
                "inputFalloff": 0.6,
            ])
        }
        let g = s.effectiveGrain
        if g > 0.001 {
            let long = max(extent.width, extent.height)
            let scale = max(1, long / 1400) * CGFloat(s.grainSize * p.grainSize)
            let noise = CIFilter(name: "CIRandomGenerator")!.outputImage!
                .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: 1, y: 0, z: 0, w: 0),
                    "inputGVector": CIVector(x: 1, y: 0, z: 0, w: 0),
                    "inputBVector": CIVector(x: 1, y: 0, z: 0, w: 0),
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputBiasVector": CIVector(x: -0.5, y: -0.5, z: -0.5, w: 0),
                ])
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: CGFloat(g * 0.22), y: 0, z: 0, w: 0),
                    "inputGVector": CIVector(x: 0, y: CGFloat(g * 0.22), z: 0, w: 0),
                    "inputBVector": CIVector(x: 0, y: 0, z: CGFloat(g * 0.22), w: 0),
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                ])
                .cropped(to: extent)
            img = noise.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: img])
        }
        img = img.cropped(to: extent)
        if peaking {
            let edges = input
                .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0])
                .applyingFilter("CIEdges", parameters: [kCIInputIntensityKey: 6])
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputAVector": CIVector(x: 4, y: 0, z: 0, w: 0),
                    "inputBiasVector": CIVector(x: 1, y: 0.15, z: 0.2, w: -0.6),
                ])
                .applyingFilter("CIColorClamp", parameters: [:])
                .cropped(to: extent)
            img = edges.applyingFilter("CISourceOverCompositing", parameters: [kCIInputBackgroundImageKey: img])
        }
        return img
    }

    func render(_ img: CIImage) -> CGImage? {
        return context.createCGImage(img, from: img.extent, format: .RGBA8,
                                     colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
    }

    /// Orientation-corrected, downscaled decode straight from file (memory friendly on old iPads).
    static func loadImage(_ url: URL, maxPixel: Int) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }

    /// Luma histogram (64 bins, normalized) from a small render.
    func histogram(_ cg: CGImage) -> [Double] {
        let w = 128, h = max(1, Int(Double(cg.height) / Double(cg.width) * 128))
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var bins = [Double](repeating: 0, count: 64)
        var i = 0
        while i < px.count {
            let l = 0.2126 * Double(px[i]) + 0.7152 * Double(px[i + 1]) + 0.0722 * Double(px[i + 2])
            bins[min(63, Int(l / 4))] += 1
            i += 4
        }
        let mx = bins.max() ?? 1
        return bins.map { $0 / max(1, mx) }
    }
}
