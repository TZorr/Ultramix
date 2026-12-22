//
//  LanePalettes.swift
//  Ultramix
//
//  The palettes a lane's colour is chosen from, and which of a palette's
//  colours the lanes take by themselves. Taken over from FreeBus: all but
//  Classic are made in OKLCH, a space in which equal numbers look equally
//  light - in a row only the hue changes, so yellow is as light as blue.
//
//  A colour is kept as itself, never as a place in a palette: a lane keeps
//  the colour it was given whatever palette it came from.
//

import Foundation

/// Rows of eight colours, as "RRGGBB".
nonisolated struct LanePalette: Identifiable, Sendable, Equatable {
    let id: String
    let name: String
    let colors: [String]
    /// The colours of lanes that were given none, by their place.
    let automatic: [String]

    static let columns = 8

    /// The colour of a lane by its place; the list repeats past its end.
    func automaticColor(_ lane: Int) -> String {
        automatic[((lane % automatic.count) + automatic.count) % automatic.count]
    }
}

nonisolated enum LanePalettes {
    /// Ultramix's own colours, and what a mix without a palette shows: the
    /// lanes' in the first row, with two more; the muted ones they had up to
    /// 1.7.0, with a grey, in the second.
    static let classic = LanePalette(id: "classic", name: "Classic",
                                     colors: LaneSettings.defaultColors + ["E8484D", "2EC4C4"]
                                         + LaneSettings.mutedColors + ["8A8F98"],
                                     automatic: LaneSettings.defaultColors)

    /// Degrees of OKLCH: red, orange, yellow, green, teal, blue, violet,
    /// magenta.
    private static let hues: [Double] = [25, 55, 95, 145, 185, 255, 290, 330]

    /// Blue, orange, teal, yellow, violet, green - the order of the classic
    /// colours, for the same reasons (LaneSettings.defaultColors): neighbours
    /// far apart, and none the red of a clip whose tempo is out of range.
    private static let chromaticOrder = [5, 1, 4, 2, 6, 3]

    /// Lightness and chroma of each of the three rows.
    private static func chromatic(_ id: String, _ name: String, _ rows: [(Double, Double)]) -> LanePalette {
        let colors = rows.flatMap { row in hues.map { OKLCH.hex(lightness: row.0, chroma: row.1, hue: $0) } }
        return LanePalette(id: id, name: name, colors: colors, automatic: chromaticOrder.map { colors[$0] })
    }

    /// White to dark grey: neutral, warm and cool. Light and dark by turns
    /// for the lanes, and none so dark that it is lost on the timeline.
    private static let grays: LanePalette = {
        let steps: [Double] = [0.98, 0.88, 0.78, 0.68, 0.58, 0.48, 0.38, 0.28]
        let tints: [(chroma: Double, hue: Double)] = [(0, 0), (0.02, 70), (0.02, 250)]
        let colors = tints.flatMap { tint in
            steps.map { OKLCH.hex(lightness: $0, chroma: tint.chroma, hue: tint.hue) }
        }
        return LanePalette(id: "grays", name: "Grays", colors: colors,
                           automatic: [1, 12, 18, 4, 9, 20].map { colors[$0] })
    }()

    static let all: [LanePalette] = [
        classic,
        chromatic("standard", "Standard", [(0.66, 0.17), (0.56, 0.12), (0.80, 0.08)]),
        chromatic("pastel", "Pastel", [(0.90, 0.06), (0.84, 0.08), (0.77, 0.10)]),
        chromatic("bold", "Bold", [(0.68, 0.22), (0.58, 0.20), (0.48, 0.17)]),
        chromatic("earthy", "Earthy", [(0.72, 0.07), (0.60, 0.08), (0.48, 0.07)]),
        chromatic("neon", "Neon", [(0.82, 0.30), (0.74, 0.30), (0.66, 0.30)]),
        grays,
    ]

    /// The palette of an id; Classic for none, and for one this version does
    /// not know.
    static func palette(_ id: String?) -> LanePalette {
        all.first { $0.id == id } ?? classic
    }

    // MARK: - Recent colours

    /// The colours used last, newest first, one row of them, in the
    /// preferences as "RRGGBB,RRGGBB".
    static let recentKey = "recentLaneColors"

    static func recent(_ stored: String) -> [String] {
        Array(stored.split(separator: ",").compactMap { HexColor.normalized(String($0)) }.prefix(LanePalette.columns))
    }

    static func remembering(_ hex: String, in stored: String) -> String {
        guard let hex = HexColor.normalized(hex) else { return stored }
        return ([hex] + recent(stored).filter { $0 != hex }).prefix(LanePalette.columns).joined(separator: ",")
    }
}

/// OKLCH to sRGB (Björn Ottosson's OKLab).
nonisolated enum OKLCH {
    /// Lightness 0...1, chroma, and hue in degrees; chroma is taken away
    /// until the colour fits into sRGB.
    static func hex(lightness: Double, chroma: Double, hue: Double) -> String {
        func linear(_ c: Double) -> [Double] {
            let a = c * cos(hue * .pi / 180), b = c * sin(hue * .pi / 180)
            let l = pow(lightness + 0.3963377774 * a + 0.2158037573 * b, 3)
            let m = pow(lightness - 0.1055613458 * a - 0.0638541728 * b, 3)
            let s = pow(lightness - 0.0894841775 * a - 1.2914855480 * b, 3)
            return [4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
                    -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
                    -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s]
        }
        func fits(_ rgb: [Double]) -> Bool { rgb.allSatisfy { $0 >= -1e-4 && $0 <= 1 + 1e-4 } }
        var rgb = linear(chroma)
        if !fits(rgb) {
            // The most chroma that fits, by halving.
            var low = 0.0, high = chroma
            for _ in 0..<24 {
                let middle = (low + high) / 2
                if fits(linear(middle)) { low = middle } else { high = middle }
            }
            rgb = linear(low)
        }
        let bytes = rgb.map { x -> Int in
            let v = min(max(x, 0), 1)
            let encoded = v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055
            return Int((min(max(encoded, 0), 1) * 255).rounded())
        }
        return String(format: "%02X%02X%02X", bytes[0], bytes[1], bytes[2])
    }
}
