// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI

extension Color {
    /// OKLCH lightness under which white text at 62 % opacity still has 4.5:1 on any hue.
    static let deepLightness = 0.30

    /// The same hue at a lightness of at most `maxLightness` (OKLCH). Darker colours come back as they are;
    /// chroma only drops where sRGB has no such colour (a deep yellow does not exist).
    func deepened(maxLightness: Double = Color.deepLightness) -> Color {
        guard let (r, g, b) = CassetteColors.sRGBComponents(of: self) else { return self }
        let lab = OKLab(red: r, green: g, blue: b)
        guard lab.lightness > maxLightness else { return self }

        var chroma = 1.0
        var rgb = OKLab(lightness: maxLightness, a: lab.a, b: lab.b).linearRGB
        while chroma > 0, rgb.contains(where: { $0 < -0.0001 || $0 > 1 }) {
            chroma -= 0.02
            rgb = OKLab(lightness: maxLightness, a: lab.a * max(0, chroma), b: lab.b * max(0, chroma)).linearRGB
        }
        let encoded = rgb.map { CassetteColors.gammaEncode(min(max($0, 0), 1)) }
        return Color(.sRGB, red: encoded[0], green: encoded[1], blue: encoded[2])
    }
}

/// Björn Ottosson's OKLab, both ways from sRGB.
nonisolated struct OKLab {
    var lightness: Double
    var a: Double
    var b: Double

    init(lightness: Double, a: Double, b: Double) {
        self.lightness = lightness
        self.a = a
        self.b = b
    }

    /// Gamma-encoded sRGB components.
    init(red: Double, green: Double, blue: Double) {
        let r = CassetteColors.linearize(red), g = CassetteColors.linearize(green), b = CassetteColors.linearize(blue)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        lightness = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        self.b = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
    }

    /// Linear sRGB; components fall outside 0…1 when sRGB cannot show the colour.
    var linearRGB: [Double] {
        let l = pow(lightness + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m = pow(lightness - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s = pow(lightness - 0.0894841775 * a - 1.2914855480 * b, 3)
        return [
            4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
            -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
            -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s,
        ]
    }
}
