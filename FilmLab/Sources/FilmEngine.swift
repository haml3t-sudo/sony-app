import Foundation
import CoreImage
import CoreGraphics
import ImageIO

// MARK: - Film presets

enum FilmCategory: Int, CaseIterable {
    case color, slide, cine, bw, retro
    var title: String {
        switch self {
        case .color: return "Renkli"
        case .slide: return "Slayt"
        case .cine: return "Sinema"
        case .bw: return "S/B"
        case .retro: return "Retro"
        }
    }
}

struct FilmPreset {
    let id: String
    let name: String
    var category = FilmCategory.color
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
    var colorGrain = 0.25                   // chroma share of grain (0 = monochrome grain)
    var label: String { return name.uppercased() }

    init(_ id: String, _ name: String, _ category: FilmCategory = .color) {
        self.id = id; self.name = name; self.category = category
    }

    func with(_ f: (inout FilmPreset) -> Void) -> FilmPreset { var c = self; f(&c); return c }

    private static func mono(_ id: String, _ name: String, _ f: (inout FilmPreset) -> Void) -> FilmPreset {
        return FilmPreset(id, name, .bw).with { $0.mono = true; $0.colorGrain = 0; f(&$0) }
    }

    /// Visible film stocks (own approximations of each stock's character).
    static let all: [FilmPreset] = {
        var l: [FilmPreset] = []
        l.append(FilmPreset("orig", "Orijinal").with { $0.grain = 0 })
        // --- colour negative
        l.append(FilmPreset("portra160", "Portra 160").with {
            $0.r = [(0, 0.035), (0.25, 0.27), (0.5, 0.52), (0.75, 0.77), (1, 0.97)]
            $0.g = [(0, 0.03), (0.25, 0.26), (0.5, 0.51), (0.75, 0.76), (1, 0.96)]
            $0.b = [(0, 0.045), (0.25, 0.25), (0.5, 0.48), (0.75, 0.73), (1, 0.93)]
            $0.sat = 0.82; $0.grain = 0.12
        })
        l.append(FilmPreset("portra", "Portra 400").with {
            $0.r = [(0, 0.04), (0.25, 0.27), (0.5, 0.53), (0.75, 0.78), (1, 0.98)]
            $0.g = [(0, 0.035), (0.25, 0.26), (0.5, 0.51), (0.75, 0.76), (1, 0.97)]
            $0.b = [(0, 0.05), (0.25, 0.24), (0.5, 0.47), (0.75, 0.72), (1, 0.93)]
            $0.sat = 0.88; $0.highTint = (0.02, 0.01, -0.01); $0.grain = 0.2
        })
        l.append(FilmPreset("portra800", "Portra 800").with {
            $0.r = [(0, 0.05), (0.25, 0.29), (0.5, 0.55), (0.75, 0.79), (1, 0.98)]
            $0.g = [(0, 0.045), (0.25, 0.27), (0.5, 0.52), (0.75, 0.77), (1, 0.96)]
            $0.b = [(0, 0.06), (0.25, 0.25), (0.5, 0.47), (0.75, 0.71), (1, 0.91)]
            $0.sat = 0.95; $0.grain = 0.35
        })
        l.append(FilmPreset("gold", "Gold 200").with {
            $0.r = [(0, 0.03), (0.25, 0.29), (0.5, 0.56), (0.75, 0.81), (1, 1)]
            $0.g = [(0, 0.02), (0.25, 0.26), (0.5, 0.52), (0.75, 0.77), (1, 0.97)]
            $0.b = [(0, 0.03), (0.25, 0.2), (0.5, 0.43), (0.75, 0.68), (1, 0.88)]
            $0.sat = 1.08; $0.grain = 0.28
        })
        l.append(FilmPreset("colorplus", "ColorPlus 200").with {
            $0.r = [(0, 0.05), (0.25, 0.29), (0.5, 0.55), (0.75, 0.79), (1, 0.97)]
            $0.g = [(0, 0.045), (0.25, 0.27), (0.5, 0.52), (0.75, 0.76), (1, 0.95)]
            $0.b = [(0, 0.05), (0.25, 0.22), (0.5, 0.44), (0.75, 0.68), (1, 0.87)]
            $0.sat = 1.02; $0.fade = 0.02; $0.grain = 0.32
        })
        l.append(FilmPreset("ektar", "Ektar 100").with {
            $0.r = [(0, 0), (0.25, 0.22), (0.5, 0.52), (0.75, 0.8), (1, 1)]
            $0.g = [(0, 0), (0.25, 0.21), (0.5, 0.5), (0.75, 0.78), (1, 1)]
            $0.b = [(0, 0.01), (0.25, 0.21), (0.5, 0.48), (0.75, 0.76), (1, 0.97)]
            $0.sat = 1.3; $0.grain = 0.1
        })
        l.append(FilmPreset("superia", "Superia 400").with {
            $0.r = [(0, 0.02), (0.25, 0.23), (0.5, 0.5), (0.75, 0.77), (1, 0.98)]
            $0.g = [(0, 0.04), (0.25, 0.27), (0.5, 0.53), (0.75, 0.79), (1, 0.99)]
            $0.b = [(0, 0.05), (0.25, 0.26), (0.5, 0.5), (0.75, 0.75), (1, 0.95)]
            $0.sat = 1.1; $0.shadowTint = (-0.02, 0.02, 0.01); $0.grain = 0.3
        })
        l.append(FilmPreset("vista", "Vista 200").with {
            $0.r = [(0, 0.02), (0.25, 0.24), (0.5, 0.51), (0.75, 0.78), (1, 0.99)]
            $0.g = [(0, 0.04), (0.25, 0.27), (0.5, 0.53), (0.75, 0.79), (1, 0.99)]
            $0.b = [(0, 0.05), (0.25, 0.26), (0.5, 0.5), (0.75, 0.75), (1, 0.95)]
            $0.sat = 1.12; $0.shadowTint = (-0.01, 0.02, 0.01); $0.grain = 0.25
        })
        l.append(FilmPreset("metropolis", "Metropolis").with {
            $0.r = [(0, 0.02), (0.25, 0.19), (0.5, 0.5), (0.75, 0.82), (1, 0.98)]
            $0.g = [(0, 0.02), (0.25, 0.2), (0.5, 0.5), (0.75, 0.81), (1, 0.97)]
            $0.b = [(0, 0.03), (0.25, 0.2), (0.5, 0.48), (0.75, 0.78), (1, 0.94)]
            $0.sat = 0.55; $0.shadowTint = (0.0, 0.01, 0.02); $0.highTint = (0.03, 0.02, 0.0); $0.grain = 0.2
        })
        // --- slide (reversal)
        l.append(FilmPreset("velvia", "Velvia 50", .slide).with {
            $0.r = [(0, 0), (0.25, 0.18), (0.5, 0.5), (0.75, 0.83), (1, 1)]
            $0.g = [(0, 0), (0.25, 0.18), (0.5, 0.5), (0.75, 0.83), (1, 1)]
            $0.b = [(0, 0.02), (0.25, 0.2), (0.5, 0.5), (0.75, 0.82), (1, 0.98)]
            $0.sat = 1.45; $0.grain = 0.05; $0.colorGrain = 0.15
        })
        l.append(FilmPreset("provia", "Provia 100F", .slide).with {
            $0.r = [(0, 0), (0.25, 0.2), (0.5, 0.5), (0.75, 0.81), (1, 1)]
            $0.g = [(0, 0), (0.25, 0.2), (0.5, 0.5), (0.75, 0.81), (1, 1)]
            $0.b = [(0, 0.01), (0.25, 0.21), (0.5, 0.51), (0.75, 0.81), (1, 0.99)]
            $0.sat = 1.15; $0.grain = 0.06; $0.colorGrain = 0.15
        })
        l.append(FilmPreset("e100", "Ektachrome E100", .slide).with {
            $0.r = [(0, 0), (0.25, 0.19), (0.5, 0.49), (0.75, 0.8), (1, 0.99)]
            $0.g = [(0, 0), (0.25, 0.2), (0.5, 0.5), (0.75, 0.81), (1, 1)]
            $0.b = [(0, 0.02), (0.25, 0.23), (0.5, 0.53), (0.75, 0.83), (1, 1)]
            $0.sat = 1.1; $0.highTint = (-0.01, 0.0, 0.02); $0.grain = 0.06; $0.colorGrain = 0.15
        })
        // --- motion picture
        l.append(FilmPreset("50d", "Cine 50D", .cine).with {
            $0.r = [(0, 0.02), (0.25, 0.24), (0.5, 0.51), (0.75, 0.78), (1, 0.98)]
            $0.g = [(0, 0.02), (0.25, 0.24), (0.5, 0.5), (0.75, 0.77), (1, 0.97)]
            $0.b = [(0, 0.03), (0.25, 0.24), (0.5, 0.49), (0.75, 0.75), (1, 0.95)]
            $0.sat = 1.0; $0.grain = 0.1
        })
        l.append(FilmPreset("250d", "Cine 250D", .cine).with {
            $0.r = [(0, 0.04), (0.25, 0.27), (0.5, 0.52), (0.75, 0.76), (1, 0.95)]
            $0.g = [(0, 0.04), (0.25, 0.27), (0.5, 0.51), (0.75, 0.75), (1, 0.94)]
            $0.b = [(0, 0.05), (0.25, 0.27), (0.5, 0.5), (0.75, 0.73), (1, 0.92)]
            $0.sat = 0.9; $0.fade = 0.03; $0.grain = 0.22
        })
        l.append(FilmPreset("400d", "400D", .cine).with {
            $0.r = [(0, 0.03), (0.25, 0.26), (0.5, 0.52), (0.75, 0.77), (1, 0.97)]
            $0.g = [(0, 0.03), (0.25, 0.25), (0.5, 0.51), (0.75, 0.76), (1, 0.96)]
            $0.b = [(0, 0.04), (0.25, 0.25), (0.5, 0.5), (0.75, 0.74), (1, 0.94)]
            $0.sat = 0.92; $0.fade = 0.02; $0.grain = 0.3
        })
        l.append(FilmPreset("800t", "800T", .cine).with {
            $0.r = [(0, 0.03), (0.25, 0.22), (0.5, 0.49), (0.75, 0.77), (1, 0.98)]
            $0.g = [(0, 0.05), (0.25, 0.25), (0.5, 0.51), (0.75, 0.78), (1, 0.98)]
            $0.b = [(0, 0.09), (0.25, 0.31), (0.5, 0.56), (0.75, 0.8), (1, 1)]
            $0.sat = 0.95; $0.shadowTint = (-0.03, 0.02, 0.05); $0.highTint = (0.04, 0.0, -0.02); $0.grain = 0.35
        })
        // --- black & white
        l.append(mono("acros", "Acros 100") {
            $0.mix = (0.25, 0.62, 0.13)
            $0.r = [(0, 0.01), (0.25, 0.22), (0.5, 0.5), (0.75, 0.79), (1, 1)]
            $0.grain = 0.15; $0.grainSize = 0.8
        })
        l.append(mono("trix", "Tri-X 400") {
            $0.mix = (0.35, 0.55, 0.10)
            $0.r = [(0, 0), (0.2, 0.12), (0.5, 0.5), (0.8, 0.9), (1, 1)]
            $0.grain = 0.45; $0.grainSize = 1.3
        })
        l.append(mono("doublex", "Double-X") {
            $0.mix = (0.4, 0.5, 0.1)
            $0.r = [(0, 0.05), (0.25, 0.23), (0.5, 0.5), (0.75, 0.8), (1, 0.96)]
            $0.grain = 0.35; $0.grainSize = 1.1
        })
        l.append(mono("hp5", "HP5 Plus") {
            $0.mix = (0.3, 0.58, 0.12)
            $0.r = [(0, 0.04), (0.25, 0.26), (0.5, 0.52), (0.75, 0.78), (1, 0.97)]
            $0.grain = 0.4; $0.grainSize = 1.2
        })
        l.append(mono("delta3200", "Delta 3200") {
            $0.mix = (0.3, 0.6, 0.1)
            $0.r = [(0, 0.07), (0.25, 0.28), (0.5, 0.52), (0.75, 0.76), (1, 0.94)]
            $0.grain = 0.75; $0.grainSize = 1.6
        })
        l.append(mono("fomapan", "Fomapan 100") {
            $0.mix = (0.33, 0.56, 0.11)
            $0.r = [(0, 0.01), (0.2, 0.13), (0.5, 0.5), (0.8, 0.89), (1, 0.99)]
            $0.highTint = (0.025, 0.012, -0.012)   // slightly warm paper tone
            $0.grain = 0.3
        })
        l.append(mono("leicamono", "Leica Mono") {
            $0.r = [(0, 0), (0.15, 0.08), (0.5, 0.5), (0.85, 0.93), (1, 1)]
            $0.grain = 0.05
        })
        return l
    }()

    /// Looks used only by retro camera presets.
    static let hidden: [FilmPreset] = [
        FilmPreset("disp", "Tek Kullanımlık", .retro).with {
            $0.r = [(0, 0.02), (0.25, 0.27), (0.5, 0.56), (0.75, 0.82), (1, 1)]
            $0.g = [(0, 0.03), (0.25, 0.26), (0.5, 0.53), (0.75, 0.79), (1, 0.98)]
            $0.b = [(0, 0.04), (0.25, 0.22), (0.5, 0.45), (0.75, 0.7), (1, 0.9)]
            $0.sat = 1.15; $0.shadowTint = (-0.01, 0.02, 0.0); $0.grain = 0.45
        },
        FilmPreset("ccd", "CCD", .retro).with {
            $0.r = [(0, 0), (0.25, 0.2), (0.5, 0.5), (0.75, 0.8), (1, 1)]
            $0.g = [(0, 0), (0.25, 0.21), (0.5, 0.51), (0.75, 0.81), (1, 1)]
            $0.b = [(0, 0.02), (0.25, 0.24), (0.5, 0.54), (0.75, 0.83), (1, 1)]
            $0.sat = 1.2; $0.highTint = (-0.01, 0.0, 0.03); $0.grain = 0.06; $0.colorGrain = 0.6
        },
        FilmPreset("instant", "Anlık", .retro).with {
            $0.r = [(0, 0.1), (0.25, 0.3), (0.5, 0.55), (0.75, 0.78), (1, 0.93)]
            $0.g = [(0, 0.1), (0.25, 0.31), (0.5, 0.55), (0.75, 0.77), (1, 0.92)]
            $0.b = [(0, 0.12), (0.25, 0.3), (0.5, 0.5), (0.75, 0.7), (1, 0.84)]
            $0.sat = 0.8; $0.shadowTint = (-0.02, 0.01, 0.03); $0.highTint = (0.03, 0.02, -0.01); $0.grain = 0.2
        },
        FilmPreset("toy", "Oyuncak", .retro).with {
            $0.r = [(0, 0), (0.25, 0.18), (0.5, 0.52), (0.75, 0.85), (1, 1)]
            $0.g = [(0, 0.02), (0.25, 0.24), (0.5, 0.56), (0.75, 0.86), (1, 1)]
            $0.b = [(0, 0.15), (0.25, 0.3), (0.5, 0.45), (0.75, 0.6), (1, 0.72)]
            $0.sat = 1.35; $0.grain = 0.35
        },
    ]

    /// Print-film stage (applied after the negative stock).
    static let prints: [FilmPreset] = [
        FilmPreset("p_cinema", "Sinema baskı").with {
            $0.r = [(0, 0), (0.2, 0.12), (0.5, 0.5), (0.8, 0.88), (1, 0.98)]
            $0.g = [(0, 0), (0.2, 0.12), (0.5, 0.5), (0.8, 0.87), (1, 0.97)]
            $0.b = [(0, 0.03), (0.2, 0.15), (0.5, 0.5), (0.8, 0.86), (1, 0.96)]
            $0.sat = 1.05; $0.shadowTint = (-0.02, 0.0, 0.02); $0.highTint = (0.03, 0.01, -0.02)
        },
        FilmPreset("p_paper", "Sıcak kâğıt").with {
            $0.r = [(0, 0.03), (0.5, 0.52), (1, 0.97)]
            $0.g = [(0, 0.03), (0.5, 0.51), (1, 0.96)]
            $0.b = [(0, 0.04), (0.5, 0.48), (1, 0.92)]
            $0.sat = 0.95
        },
    ]

    static func byId(_ id: String) -> FilmPreset {
        return all.first { $0.id == id } ?? hidden.first { $0.id == id } ?? all[0]
    }
    static func inCategory(_ c: FilmCategory) -> [FilmPreset] {
        return all.filter { $0.category == c || ($0.id == "orig" && c == .color) }
    }
}

/// Retro camera looks: a film + effect bundle applied in one tap.
struct RetroPreset {
    let id: String
    let name: String
    let apply: (inout EditSettings) -> Void

    static let all: [RetroPreset] = [
        RetroPreset(id: "disp", name: "Tek Kullanımlık") {
            $0.film = "disp"; $0.grain = 0.45; $0.grainSize = 1.2; $0.vignette = 0.45; $0.leak = 0.25
            $0.dust = 0.2; $0.dateStamp = true; $0.frame = .none; $0.showInfo = false; $0.halation = 0.15; $0.bloom = 0.1
        },
        RetroPreset(id: "ccd", name: "CCD 2005") {
            $0.film = "ccd"; $0.grain = 0.06; $0.bloom = 0.35; $0.vignette = 0.1; $0.dateStamp = true
            $0.frame = .none; $0.showInfo = false
        },
        RetroPreset(id: "instant", name: "Anlık Film") {
            $0.film = "instant"; $0.grain = 0.2; $0.vignette = 0.3; $0.frame = .polaroid; $0.showInfo = false
            $0.halation = 0.1; $0.bloom = 0.15
        },
        RetroPreset(id: "toy", name: "Oyuncak") {
            $0.film = "toy"; $0.vignette = 0.85; $0.leak = 0.55; $0.grain = 0.35; $0.frame = .none; $0.showInfo = false
        },
        RetroPreset(id: "cine35", name: "Sinema 35") {
            $0.film = "800t"; $0.print = "p_cinema"; $0.halation = 0.55; $0.bloom = 0.2; $0.grain = 0.35
            $0.frame = .negative; $0.showInfo = true
        },
        RetroPreset(id: "slide98", name: "Slayt '98") {
            $0.film = "velvia"; $0.grain = 0.15; $0.dust = 0.45; $0.frame = .negative; $0.vignette = 0.2
        },
        RetroPreset(id: "nightbw", name: "Gece S/B") {
            $0.film = "delta3200"; $0.grain = 0.7; $0.grainSize = 1.6; $0.bloom = 0.3; $0.vignette = 0.4; $0.frame = .black
        },
    ]
}

// MARK: - Per-photo edit settings

enum FrameStyle: String, Codable, CaseIterable {
    case white, black, polaroid, negative, none
    var title: String {
        switch self {
        case .white: return "Beyaz"
        case .black: return "Siyah"
        case .polaroid: return "Polaroid"
        case .negative: return "Negatif"
        case .none: return "Yok"
        }
    }
}

struct EditSettings: Codable, Equatable {
    var film = "trix"
    var retro = ""           // RetroPreset id that produced these settings ("" = none)
    var strength = 1.0       // 0...1
    var grain: Double? = nil // nil = preset default
    var grainSize = 1.0
    var exposure = 0.0       // EV -2...2
    var temperature = 0.0    // -100...100
    var tint = 0.0           // -100...100
    var contrast = 0.0       // -50...50
    var saturation = 0.0     // -100...100
    var highlights = 0.0     // -100...0
    var shadows = 0.0        // -100...100
    var vignette = 0.0       // 0...1
    // film effects
    var halation = 0.0       // 0...1 red glow around highlights
    var bloom = 0.0          // 0...1 neutral glow
    var leak = 0.0           // 0...1 light leak
    var dust = 0.0           // 0...1 dust & scratches
    var dateStamp = false
    var cyan = 0.0           // CMY colour head, -50...50
    var magenta = 0.0
    var yellow = 0.0
    var print = "none"       // FilmPreset.prints id or "none"
    // frame
    var frame = FrameStyle.white
    var showInfo = true
    var lensOverride = ""
    var watermarkOn = true

    var preset: FilmPreset { return FilmPreset.byId(film) }
    var effectiveGrain: Double { return grain ?? preset.grain }

    /// Defaults for photos received from another device (already edited there).
    static var received: EditSettings {
        var e = EditSettings(); e.film = "orig"; e.grain = 0; e.frame = .none; e.showInfo = false; e.watermarkOn = false
        return e
    }

    /// Resets film/effect fields before a retro preset is applied (tone sliders are kept).
    mutating func resetLook() {
        let d = EditSettings()
        strength = d.strength; grain = nil; grainSize = d.grainSize; vignette = 0
        halation = 0; bloom = 0; leak = 0; dust = 0; dateStamp = false
        cyan = 0; magenta = 0; yellow = 0; print = "none"; frame = .white; showInfo = true
    }

    init() {}

    // Tolerant decoding: settings saved by older versions miss newer keys.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = EditSettings()
        func v<T: Decodable>(_ k: CodingKeys, _ def: T) -> T { return ((try? c.decodeIfPresent(T.self, forKey: k)) ?? nil) ?? def }
        film = v(.film, d.film); retro = v(.retro, d.retro); strength = v(.strength, d.strength)
        grain = (try? c.decodeIfPresent(Double.self, forKey: .grain)) ?? nil
        grainSize = v(.grainSize, d.grainSize); exposure = v(.exposure, d.exposure)
        temperature = v(.temperature, d.temperature); tint = v(.tint, d.tint); contrast = v(.contrast, d.contrast)
        saturation = v(.saturation, d.saturation); highlights = v(.highlights, d.highlights); shadows = v(.shadows, d.shadows)
        vignette = v(.vignette, d.vignette); halation = v(.halation, d.halation); bloom = v(.bloom, d.bloom)
        leak = v(.leak, d.leak); dust = v(.dust, d.dust); dateStamp = v(.dateStamp, d.dateStamp)
        cyan = v(.cyan, d.cyan); magenta = v(.magenta, d.magenta); yellow = v(.yellow, d.yellow); print = v(.print, d.print)
        frame = v(.frame, d.frame); showInfo = v(.showInfo, d.showInfo); lensOverride = v(.lensOverride, d.lensOverride)
        watermarkOn = v(.watermarkOn, d.watermarkOn)
    }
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
        if n > 2 { for i in 1..<(n - 1) { m[i] = d[i - 1] * d[i] <= 0 ? 0 : (d[i - 1] + d[i]) / 2 } }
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

    private func applyCube(_ img: CIImage, _ p: FilmPreset, _ strength: Double) -> CIImage {
        return img.applyingFilter("CIColorCubeWithColorSpace", parameters: [
            "inputCubeDimension": cubeSize,
            "inputCubeData": cube(for: p, strength: strength),
            "inputColorSpace": CGColorSpace(name: CGColorSpace.sRGB)!,
        ])
    }

    /// Highlight glow (halation when tinted red, bloom when neutral). Blurred at 1/4 resolution for speed.
    private func glow(_ img: CIImage, extent: CGRect, threshold: CGFloat, radius: CGFloat,
                      tint: (CGFloat, CGFloat, CGFloat), amount: CGFloat) -> CIImage {
        let k: CGFloat = 1 / max(0.05, 1 - threshold)
        let s: CGFloat = 0.25
        func row(_ t: CGFloat) -> CIVector {
            return CIVector(x: 0.2126 * k * t * amount, y: 0.7152 * k * t * amount, z: 0.0722 * k * t * amount, w: 0)
        }
        let mask = img
            .transformed(by: CGAffineTransform(scaleX: s, y: s))
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": row(tint.0), "inputGVector": row(tint.1), "inputBVector": row(tint.2),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                "inputBiasVector": CIVector(x: -threshold * k * tint.0 * amount, y: -threshold * k * tint.1 * amount,
                                            z: -threshold * k * tint.2 * amount, w: 0),
            ])
            .applyingFilter("CIColorClamp", parameters: [:])
        let small = CGRect(x: extent.minX * s, y: extent.minY * s, width: extent.width * s, height: extent.height * s)
        let blurred = mask.clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: max(1, radius * s)])
            .cropped(to: small)
            .transformed(by: CGAffineTransform(scaleX: 1 / s, y: 1 / s))
            .cropped(to: extent)
        return blurred.applyingFilter("CIScreenBlendMode", parameters: [kCIInputBackgroundImageKey: img])
    }

    private func lightLeak(_ img: CIImage, extent: CGRect, amount: CGFloat, seed: UInt64) -> CIImage {
        let long = max(extent.width, extent.height)
        let spots: [(CGFloat, CGFloat)] = [(0, 0.3), (1, 0.72), (1, 1), (0, 0)]
        let (fx, fy) = spots[Int(seed % UInt64(spots.count))]
        let center = CIVector(x: extent.minX + fx * extent.width, y: extent.minY + fy * extent.height)
        func grad(_ r: CGFloat, _ c: (CGFloat, CGFloat, CGFloat)) -> CIImage {
            return CIFilter(name: "CIRadialGradient", parameters: [
                kCIInputCenterKey: center, "inputRadius0": 0, "inputRadius1": r,
                "inputColor0": CIColor(red: c.0 * amount, green: c.1 * amount, blue: c.2 * amount, alpha: 1),
                "inputColor1": CIColor(red: 0, green: 0, blue: 0, alpha: 1),
            ])!.outputImage!.cropped(to: extent)
        }
        let wide = grad(long * 0.6, (0.95, 0.38, 0.06))
        let hot = grad(long * 0.22, (0.6, 0.45, 0.25))
        return hot.applyingFilter("CIAdditionCompositing", parameters: [
            kCIInputBackgroundImageKey: wide.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: img]),
        ])
    }

    /// Procedural grain, strongest in midtones; `color` adds per-channel (chroma) variation.
    private func grain(_ img: CIImage, extent: CGRect, amount g: Double, size: Double, color c: Double) -> CIImage {
        let long = max(extent.width, extent.height)
        let scale = max(1, long / 1400) * CGFloat(size)
        let k = CGFloat(g * 0.26), cc = CGFloat(c)
        let noise = CIFilter(name: "CIRandomGenerator")!.outputImage!
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: k, y: k * cc, z: 0, w: 0),
                "inputGVector": CIVector(x: k, y: 0, z: k * cc, w: 0),
                "inputBVector": CIVector(x: k, y: 0, z: 0, w: k * cc),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputBiasVector": CIVector(x: -0.5 * k * (1 + cc), y: -0.5 * k * (1 + cc), z: -0.5 * k * (1 + cc), w: 0),
            ])
            .cropped(to: extent)
        let grained = noise.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: img])
        let luma = CIVector(x: 0.2126, y: 0.7152, z: 0.0722, w: 0)
        let poly = CIVector(x: 0.3, y: 2.8, z: -2.8, w: 0)    // 0.3 at black/white, 1.0 at mid-grey
        let mask = img
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": luma, "inputGVector": luma, "inputBVector": luma,
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            ])
            .applyingFilter("CIColorPolynomial", parameters: [
                "inputRedCoefficients": poly, "inputGreenCoefficients": poly, "inputBlueCoefficients": poly,
            ])
        return grained.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: img, kCIInputMaskImageKey: mask,
        ])
    }

    func process(_ input: CIImage, _ s: EditSettings, seed: UInt64 = 0) -> CIImage {
        let extent = input.extent
        let long = max(extent.width, extent.height)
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
        if p.id != "orig" { img = applyCube(img, p, s.strength) }
        // Subtractive CMY colour head: a cyan filter holds back red, magenta green, yellow blue.
        if s.cyan != 0 || s.magenta != 0 || s.yellow != 0 {
            let f: (Double) -> CGFloat = { CGFloat(1 - $0 / 100 * 0.35) }
            img = img.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: f(s.cyan), y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: f(s.magenta), z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: f(s.yellow), w: 0),
            ])
        }
        if let pr = FilmPreset.prints.first(where: { $0.id == s.print }) { img = applyCube(img, pr, 1) }
        if s.halation > 0.001 && !p.mono {
            img = glow(img, extent: extent, threshold: 0.72, radius: long * 0.012,
                       tint: (1.0, 0.22, 0.05), amount: CGFloat(s.halation) * 1.4)
        }
        if s.bloom > 0.001 {
            img = glow(img, extent: extent, threshold: 0.6, radius: long * 0.025,
                       tint: (1, 1, 1), amount: CGFloat(s.bloom) * 0.9)
        }
        if s.vignette > 0 {
            img = img.applyingFilter("CIVignetteEffect", parameters: [
                kCIInputCenterKey: CIVector(x: extent.midX, y: extent.midY),
                kCIInputRadiusKey: hypot(extent.width, extent.height) * 0.42,
                kCIInputIntensityKey: s.vignette * 0.9,
                "inputFalloff": 0.6,
            ])
        }
        if s.leak > 0.001 { img = lightLeak(img, extent: extent, amount: CGFloat(s.leak), seed: seed) }
        let g = s.effectiveGrain
        if g > 0.001 { img = grain(img.cropped(to: extent), extent: extent, amount: g, size: s.grainSize * p.grainSize, color: p.colorGrain) }
        return img.cropped(to: extent)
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

    /// Stable per-photo seed (light-leak position, dust pattern) so preview and export match.
    static func seed(for name: String) -> UInt64 {
        var h: UInt64 = 0xcbf29ce484222325
        for b in name.utf8 { h ^= UInt64(b); h = h &* 0x100000001b3 }
        return h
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
