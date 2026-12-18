import Foundation

/// Layer colours as the editor draws them: a layer's own colour can be anything (it is also the controller's light),
/// so black or a very dark colour on the dark appearance, or white or yellow on the light one, would hide the mapping
/// text, chips and outlines tinted with it. `readable` keeps the colour's hue and saturation and only moves its
/// lightness until it stands out from the window background; colours that already do are returned unchanged.
/// That readable colour is for text; shapes keep the chosen colour and get a readable `edge` where they need one.
/// The stored colour and the controller's light are never changed.
public enum LayerInk {
    public typealias RGB = (r: Double, g: Double, b: Double)

    /// What the colour is checked against: the editor's background in each appearance (window and panel
    /// backgrounds sit around these values on macOS).
    public static let darkBackground: RGB = (0.157, 0.157, 0.157)   // #282828
    public static let lightBackground: RGB = (0.925, 0.925, 0.925)  // #ECECEC
    /// Contrast ratio a layer colour needs against the background. Between WCAG's 3:1 for interface parts and
    /// 4.5:1 for text, so the default palette keeps its look in the dark appearance while black becomes a
    /// clearly visible grey.
    public static let minimumContrast = 3.5

    /// WCAG relative luminance, 0 (black) … 1 (white), from sRGB components.
    public static func luminance(_ c: RGB) -> Double {
        func lin(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b)
    }
    /// WCAG contrast ratio between two colours, 1 … 21.
    public static func contrast(_ a: RGB, _ b: RGB) -> Double {
        let la = luminance(a), lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    /// The colour to draw a layer in on the given appearance.
    public static func readable(_ c: RGB, dark: Bool, minimum: Double = minimumContrast) -> RGB {
        let bg = dark ? darkBackground : lightBackground
        guard contrast(c, bg) < minimum else { return c }
        var (h, s, l) = hsl(c)
        // Lighter on dark, darker on light; the lightness that just reaches the contrast, found by halving.
        var lo = l, hi = dark ? 1.0 : 0.0
        for _ in 0..<24 {
            let mid = (lo + hi) / 2
            if contrast(rgb(h, s, mid), bg) >= minimum { hi = mid } else { lo = mid }
        }
        l = hi
        return rgb(h, s, l)
    }

    /// Lines, outlines, dots and fills keep the colour as chosen (a black layer's selection outline is black), so they
    /// look like the layer. Where that colour alone wouldn't stand out from the background, they get a thin edge in
    /// the readable colour: this returns that edge, or nil when the colour shows by itself. Text never uses the
    /// chosen colour directly; it uses `readable`.
    public static func edge(_ c: RGB, dark: Bool, minimum: Double = minimumContrast) -> RGB? {
        contrast(c, dark ? darkBackground : lightBackground) < minimum ? readable(c, dark: dark, minimum: minimum) : nil
    }

    /// Black or white, whichever reads better on a fill of this colour (0.179 is where both have equal contrast).
    public static func inkIsBlack(on fill: RGB) -> Bool { luminance(fill) > 0.179 }

    // MARK: HSL

    static func hsl(_ c: RGB) -> (h: Double, s: Double, l: Double) {
        let mx = max(c.r, c.g, c.b), mn = min(c.r, c.g, c.b), l = (mx + mn) / 2
        guard mx > mn else { return (0, 0, l) }
        let d = mx - mn
        let s = l > 0.5 ? d / (2 - mx - mn) : d / (mx + mn)
        var h: Double
        if mx == c.r { h = (c.g - c.b) / d + (c.g < c.b ? 6 : 0) } else if mx == c.g { h = (c.b - c.r) / d + 2 } else { h = (c.r - c.g) / d + 4 }
        h /= 6
        return (h, s, l)
    }
    static func rgb(_ h: Double, _ s: Double, _ l: Double) -> RGB {
        guard s > 0 else { return (l, l, l) }
        func f(_ p: Double, _ q: Double, _ t0: Double) -> Double {
            var t = t0
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            if t < 1 / 6 { return p + (q - p) * 6 * t }
            if t < 1 / 2 { return q }
            if t < 2 / 3 { return p + (q - p) * (2 / 3 - t) * 6 }
            return p
        }
        let q = l < 0.5 ? l * (1 + s) : l + s - l * s, p = 2 * l - q
        return (f(p, q, h + 1 / 3), f(p, q, h), f(p, q, h - 1 / 3))
    }
}
