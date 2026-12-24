import Foundation
import CoreGraphics

/// A controller picture of the user's own (GitHub issue 23): an image of the controller and, over it, where each
/// control is, as fractions of the image. The profile editor draws it in place of Nokcandu's built-in pictures, in
/// the compact and schematic views. A layout is plain data (JSON in a `.nokcandu-layout` file), never code, so it
/// can be written by hand or by an AI coding agent, checked, shared and replaced without rebuilding Nokcandu.
///
/// The format is documented in `docs/custom-controller-layouts.md` (with a JSON Schema beside it). Files made for
/// ControllerKeys are accepted as they are: their input names (`leftBumper`, `dpadUp`, `view`…) are read as
/// Nokcandu's (`lb`, `up`, `back`…) when the file is imported.
public struct ControllerLayout: Codable, Hashable, Sendable, Identifiable {
    public static let currentVersion = 1
    public static let fileExtension = "nokcandu-layout"

    public var version: Int
    /// Stable across revisions: importing a file with the same id replaces the layout.
    public var id: String
    public var name: String
    /// The names written on the buttons in the editor (A/B/X/Y, ✕/○/□/△, L/R/ZL/ZR…), whatever controller is
    /// connected. Each control's `label` overrides it.
    public var buttonStyle: ButtonStyle?
    /// Controllers to show this layout for by default, as "VVVV:PPPP" (USB vendor and product IDs in hex).
    public var controllers: [String]?
    public var controls: [Control]
    /// The controller's picture: PNG, JPEG or SVG, Base64 encoded (a `data:` URL prefix is allowed).
    public var image: String
    /// The image's width ÷ height (read from the image when missing).
    public var aspect: Double?

    public enum ButtonStyle: String, Codable, CaseIterable, Sendable {
        case xbox, playstation, nintendo
        public var family: Controllers.Family? { switch self { case .xbox: nil; case .playstation: .playstation; case .nintendo: .nintendo } }
        public var title: String { switch self { case .xbox: "Xbox"; case .playstation: "PlayStation"; case .nintendo: "Nintendo" } }
    }

    /// One control on the picture. `x`, `y` are its box's top-left corner, `width`, `height` its size, all as
    /// fractions (0…1) of the image's width and height.
    public struct Control: Codable, Hashable, Sendable {
        /// Nokcandu's name for it (`ControllerLayout.Target`); `lstick` / `rstick` for a stick (with its click).
        public var input: String
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double
        /// How its region is outlined (nil: the usual shape for its input).
        public var shape: Shape?
        /// Controls with the same group share one mapping panel in the schematic view (the D-pad's four arms).
        public var group: String?
        /// Where the group's mapping panel goes (on any one control of the group).
        public var panel: Panel?
        /// The name shown for it in place of the button style's ("L2" on a trigger).
        public var label: String?
        public init(input: String, x: Double, y: Double, width: Double, height: Double, shape: Shape? = nil,
                    group: String? = nil, panel: Panel? = nil, label: String? = nil) {
            self.input = input; self.x = x; self.y = y; self.width = width; self.height = height
            self.shape = shape; self.group = group; self.panel = panel; self.label = label
        }
        public var rect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
    }

    public enum Shape: String, Codable, CaseIterable, Sendable {
        case circle, rounded, pill, arm
        static let aliases: [String: Shape] = ["circle": .circle, "round": .circle, "ellipse": .circle, "oval": .circle,
            "rounded": .rounded, "roundedrect": .rounded, "roundedrectangle": .rounded, "rect": .rounded, "rectangle": .rounded, "square": .rounded,
            "pill": .pill, "capsule": .pill, "arm": .arm, "dpadarm": .arm, "dpad": .arm]
        public init(from decoder: Decoder) throws {
            let raw = try decoder.singleValueContainer().decode(String.self)
            guard let s = Self.aliases[Self.key(raw)] else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unknown shape “\(raw)” (circle, rounded, pill or arm)"))
            }
            self = s
        }
        static func key(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
    }

    /// Where a group's mapping panel goes in the schematic view, relative to the control: `dx` < 0 puts it in the
    /// left column, > 0 in the right one (0 or none: the side the control is on); `dy` moves it up (−) or down (+)
    /// by that fraction of the picture's height, as near as the other panels allow. Panels never overlap, never
    /// cover a control and never leave the picture, whatever the offsets.
    public struct Panel: Codable, Hashable, Sendable {
        public var dx: Double?
        public var dy: Double?
        public var arrangement: Arrangement?
        /// The group's controls in the order listed (nil: clockwise from the top for the D-pad and face buttons).
        public var order: [String]?
        public init(dx: Double? = nil, dy: Double? = nil, arrangement: Arrangement? = nil, order: [String]? = nil) {
            self.dx = dx; self.dy = dy; self.arrangement = arrangement; self.order = order
        }
    }

    public enum Arrangement: String, Codable, CaseIterable, Sendable {
        /// One row per control (the default).
        case list
        /// Up, then left and right side by side, then down: a D-pad (or four face buttons) drawn as a cross.
        case cross
        public init(from decoder: Decoder) throws {
            let raw = try decoder.singleValueContainer().decode(String.self).lowercased()
            switch raw {
            case "list", "column", "vertical", "stack": self = .list
            case "cross", "plus", "diamond": self = .cross
            default: throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unknown arrangement “\(raw)” (list or cross)"))
            }
        }
    }

    public init(id: String = UUID().uuidString, name: String, buttonStyle: ButtonStyle? = nil, controllers: [String]? = nil,
                controls: [Control], image: String, aspect: Double? = nil) {
        self.version = Self.currentVersion; self.id = id; self.name = name; self.buttonStyle = buttonStyle
        self.controllers = controllers; self.controls = controls; self.image = image; self.aspect = aspect
    }

    // MARK: Inputs

    /// What a control is on the picture: a button or trigger, or a stick (moving it and clicking it).
    public enum Target: Hashable, Sendable {
        case input(PadProfiles.Input)
        case stick(Int)
        /// The name written in files.
        public var name: String {
            switch self { case .input(let i): i.rawValue; case .stick(let s): s == 0 ? "lstick" : "rstick" }
        }
        public init?(name: String) {
            let key = Shape.key(name)
            if let t = ControllerLayout.aliases[key] { self = t; return }
            guard let i = PadProfiles.Input(rawValue: name.lowercased()) ?? PadProfiles.Input.allCases.first(where: { Shape.key($0.rawValue) == key }) else { return nil }
            guard ControllerLayout.placeable.contains(i) else { return nil }
            self = .input(i)
        }
    }

    /// The inputs a layout can place: the controller's own buttons and triggers. (Sticks are `Target.stick`; full
    /// pulls, touch zones, stick directions and the like belong to a control already on the picture.)
    public static let placeable: Set<PadProfiles.Input> = [.a, .b, .x, .y, .back, .guide, .start, .lb, .rb, .lt, .rt,
        .up, .down, .left, .right, .misc, .paddle1, .paddle2, .paddle3, .paddle4, .touchpad]

    /// Other names for controls, as other tools and controllers call them (ControllerKeys's among them), by
    /// `Shape.key` (lowercase letters and digits).
    static let aliases: [String: Target] = {
        var a: [String: Target] = [:]
        func add(_ t: Target, _ names: String...) { for n in names { a[Shape.key(n)] = t } }
        add(.input(.lb), "leftBumper", "leftShoulder", "l1", "l", "lb")
        add(.input(.rb), "rightBumper", "rightShoulder", "r1", "r", "rb")
        add(.input(.lt), "leftTrigger", "l2", "zl", "lt")
        add(.input(.rt), "rightTrigger", "r2", "zr", "rt")
        add(.input(.up), "dpadUp", "up"); add(.input(.down), "dpadDown", "down")
        add(.input(.left), "dpadLeft", "left"); add(.input(.right), "dpadRight", "right")
        add(.input(.a), "buttonA", "a", "cross"); add(.input(.b), "buttonB", "b", "circle")
        add(.input(.x), "buttonX", "x", "square"); add(.input(.y), "buttonY", "y", "triangle")
        add(.input(.back), "view", "back", "select", "minus", "create", "buttonOptions")
        add(.input(.start), "menu", "start", "plus", "options", "buttonMenu")
        add(.input(.guide), "xbox", "guide", "home", "ps", "buttonHome", "steam")
        add(.input(.misc), "share", "capture", "mute", "misc", "buttonShare")
        add(.input(.touchpad), "touchpad", "touchpadButton", "touchpadClick")
        add(.input(.paddle1), "paddle1", "p1", "rightPaddle", "rightPaddle1", "r4")
        add(.input(.paddle2), "paddle2", "p2", "leftPaddle", "leftPaddle1", "l4")
        add(.input(.paddle3), "paddle3", "p3", "rightPaddle2", "r5")
        add(.input(.paddle4), "paddle4", "p4", "leftPaddle2", "l5")
        add(.stick(0), "lstick", "leftStick", "leftThumbstick", "leftThumbstickButton", "ls", "l3", "leftJoystick")
        add(.stick(1), "rstick", "rightStick", "rightThumbstick", "rightThumbstickButton", "rs", "r3", "rightJoystick")
        return a
    }()

    /// The usual outline for a control's input.
    public static func defaultShape(_ t: Target) -> Shape {
        switch t {
        case .stick: .circle
        case .input(let i):
            switch i {
            case .up, .down, .left, .right: .arm
            case .lb, .rb, .lt, .rt, .touchpad: .rounded
            case .back, .start, .misc: .pill
            default: .circle
            }
        }
    }

    // MARK: Reading a file

    public struct Problem: Error, LocalizedError, Equatable {
        public var message: String
        public var errorDescription: String? { message }
        public init(_ message: String) { self.message = message }
    }

    /// A layout read from a file, ready to use: what was dropped or changed is in `warnings`.
    public struct Parsed: Sendable {
        public var layout: ControllerLayout
        public var warnings: [String]
    }

    /// Reads a layout file (Nokcandu's or ControllerKeys's), checks it and returns it with Nokcandu's input
    /// names and every value in range. Controls that can't be used are left out with a warning; a file with no
    /// usable control, no readable image or a newer format version is refused.
    public static func parse(_ data: Data) throws -> Parsed {
        let object: Any
        do { object = try JSONSerialization.jsonObject(with: data) } catch { throw Problem("This isn't a layout file: it isn't valid JSON (\(error.localizedDescription)).") }
        guard let root = object as? [String: Any] else { throw Problem("This isn't a layout file: it should be one JSON object with “controls” and “image”.") }
        var warnings: [String] = []
        let version = (root["version"] as? NSNumber)?.intValue ?? 1
        if version > currentVersion { throw Problem("This layout uses format version \(version), made for a newer Nokcandu. Update Nokcandu to use it.") }
        if version < 1 { throw Problem("Unknown layout format version \(version).") }
        let name = ((root["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? "Custom controller"
        var id = ((root["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? ""
        if id.isEmpty {
            id = "layout-" + name.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined()
            warnings.append("No “id”: using “\(id)”. Give the layout an id so a revised file replaces it.")
        }
        var style: ButtonStyle?
        if let s = root["buttonStyle"] as? String {
            style = ButtonStyle(rawValue: s.lowercased())
            if style == nil { warnings.append("Unknown buttonStyle “\(s)”: using Xbox names (xbox, playstation or nintendo).") }
        }
        guard let imageText = root["image"] as? String, !imageText.isEmpty else { throw Problem("The layout has no “image” (the controller's picture as Base64 PNG, JPEG or SVG).") }
        let image = Self.stripDataPrefix(imageText)
        guard let bytes = Data(base64Encoded: image, options: .ignoreUnknownCharacters), !bytes.isEmpty else { throw Problem("The layout's “image” isn't valid Base64.") }
        guard let kind = ImageKind(bytes) else { throw Problem("The layout's image isn't a PNG, JPEG or SVG.") }
        var aspect = (root["aspect"] as? NSNumber)?.doubleValue
        if let a = aspect, !(a.isFinite && a > 0.1 && a < 10) { warnings.append("“aspect” \(a) is out of range: reading it from the image."); aspect = nil }
        if aspect == nil, let size = kind.size(of: bytes) { aspect = Double(size.width / size.height) }
        if aspect == nil { warnings.append("The image's size couldn't be read: drawing it as wide as it is tall until it is opened.") }

        var controllers: [String]?
        if let list = root["controllers"] as? [String] {
            controllers = list.compactMap { s in
                let ids = normalisedControllerID(s)
                if ids == nil { warnings.append("“\(s)” in “controllers” isn't a vendor:product ID like 2DC8:6006; left out.") }
                return ids
            }
            if controllers?.isEmpty == true { controllers = nil }
        }

        guard let rawControls = root["controls"] as? [[String: Any]], !rawControls.isEmpty else { throw Problem("The layout has no “controls”.") }
        var controls: [Control] = []
        var seen: Set<Target> = []
        for (n, raw) in rawControls.enumerated() {
            let where_ = "Control \(n + 1)"
            guard let inputName = raw["input"] as? String else { warnings.append("\(where_) has no “input”; left out."); continue }
            guard let target = Target(name: inputName) else {
                warnings.append("\(where_): “\(inputName)” isn't a control Nokcandu can place; left out.")
                continue
            }
            guard seen.insert(target).inserted else { warnings.append("\(where_): “\(inputName)” is on the picture already; left out."); continue }
            func number(_ k: String) -> Double? { (raw[k] as? NSNumber)?.doubleValue }
            guard let x = number("x"), let y = number("y"), let w = number("width"), let h = number("height"),
                  [x, y, w, h].allSatisfy(\.isFinite) else {
                warnings.append("\(where_) (\(inputName)) needs numbers for x, y, width and height; left out."); continue
            }
            guard w > 0.002, h > 0.002, w <= 1.01, h <= 1.01 else { warnings.append("\(where_) (\(inputName)): its size isn't a fraction of the image (0…1); left out."); continue }
            guard x > -0.05, y > -0.05, x + w < 1.05, y + h < 1.05 else {
                warnings.append("\(where_) (\(inputName)) lies outside the image (x, y, width and height are fractions of it, from its top-left corner); left out."); continue
            }
            let cx = min(max(x, 0), 1 - min(w, 1)), cy = min(max(y, 0), 1 - min(h, 1))
            var c = Control(input: target.name, x: cx, y: cy, width: min(w, 1), height: min(h, 1))
            if let s = raw["shape"] as? String {
                c.shape = Shape.aliases[Shape.key(s)]
                if c.shape == nil { warnings.append("\(where_) (\(inputName)): unknown shape “\(s)”; using its usual one.") }
            }
            if let g = raw["group"] as? String, !g.isEmpty { c.group = g }
            if let l = raw["label"] as? String, !l.trimmingCharacters(in: .whitespaces).isEmpty { c.label = String(l.prefix(12)) }
            if let p = raw["panel"] as? [String: Any] {
                var panel = Panel()
                func clamp(_ v: Double?) -> Double? { v.flatMap { $0.isFinite ? min(max($0, -1), 1) : nil } }
                panel.dx = clamp((p["dx"] as? NSNumber)?.doubleValue)
                panel.dy = clamp((p["dy"] as? NSNumber)?.doubleValue)
                if let a = p["arrangement"] as? String {
                    switch a.lowercased() {
                    case "list", "column", "vertical", "stack": panel.arrangement = .list
                    case "cross", "plus", "diamond": panel.arrangement = .cross
                    default: warnings.append("\(where_) (\(inputName)): unknown arrangement “\(a)”; using a list.")
                    }
                }
                if let order = p["order"] as? [String] {
                    panel.order = order.compactMap { Target(name: $0)?.name }
                    if panel.order?.isEmpty == true { panel.order = nil }
                }
                c.panel = panel
            }
            controls.append(c)
        }
        guard !controls.isEmpty else { throw Problem("None of the layout's controls can be used:\n" + warnings.joined(separator: "\n")) }
        // A cross needs the four directions of one group.
        for (g, members) in Dictionary(grouping: controls.filter { $0.group != nil }, by: { $0.group! }) where members.contains(where: { $0.panel?.arrangement == .cross }) {
            let targets = Set(members.compactMap { Target(name: $0.input) })
            let dpad: Set<Target> = [.input(.up), .input(.down), .input(.left), .input(.right)]
            let face: Set<Target> = [.input(.a), .input(.b), .input(.x), .input(.y)]
            if targets != dpad && targets != face { warnings.append("Group “\(g)”: a cross needs the four D-pad directions or the four face buttons; listing them in the order given.") }
        }
        var layout = ControllerLayout(id: id, name: name, buttonStyle: style, controllers: controllers, controls: controls, image: image, aspect: aspect)
        layout.version = currentVersion
        return Parsed(layout: layout, warnings: warnings)
    }

    static func stripDataPrefix(_ s: String) -> String {
        guard s.hasPrefix("data:"), let comma = s.firstIndex(of: ",") else { return s }
        return String(s[s.index(after: comma)...])
    }

    /// "2dc8:6006", "0x2DC8:0x6006" and "2DC8-6006" all read as "2DC8:6006".
    public static func normalisedControllerID(_ s: String) -> String? {
        let parts = s.uppercased().replacingOccurrences(of: "0X", with: "").split(whereSeparator: { $0 == ":" || $0 == "-" || $0 == " " || $0 == "/" })
        guard parts.count == 2, let v = Int(parts[0], radix: 16), let p = Int(parts[1], radix: 16), v > 0, v <= 0xFFFF, p >= 0, p <= 0xFFFF else { return nil }
        return String(format: "%04X:%04X", v, p)
    }

    /// The image's bytes (nil if the Base64 is broken; `parse` refuses those).
    public var imageData: Data? { Data(base64Encoded: image, options: .ignoreUnknownCharacters) }
    public var imageKind: ImageKind? { imageData.flatMap(ImageKind.init) }

    public enum ImageKind: String, Sendable {
        case png, jpeg, svg
        public init?(_ d: Data) {
            let b = [UInt8](d.prefix(512))
            if b.starts(with: [0x89, 0x50, 0x4E, 0x47]) { self = .png; return }
            if b.starts(with: [0xFF, 0xD8, 0xFF]) { self = .jpeg; return }
            let text = String(decoding: b, as: UTF8.self).lowercased()
            if text.contains("<svg") { self = .svg; return }
            return nil
        }
        /// The image's size in pixels (PNG, JPEG) or units (SVG's width and height, else its viewBox).
        public func size(of d: Data) -> CGSize? {
            let b = [UInt8](d)
            func be(_ i: Int, _ n: Int) -> Int { (0..<n).reduce(0) { $0 << 8 | Int(b[i + $1]) } }
            switch self {
            case .png:
                guard b.count >= 24 else { return nil }
                let w = be(16, 4), h = be(20, 4)
                return w > 0 && h > 0 ? CGSize(width: w, height: h) : nil
            case .jpeg:
                var i = 2
                while i + 9 < b.count {
                    guard b[i] == 0xFF else { i += 1; continue }
                    let marker = b[i + 1]
                    if (0xC0...0xCF).contains(marker), ![0xC4, 0xC8, 0xCC].contains(marker) {
                        let h = be(i + 5, 2), w = be(i + 7, 2)
                        return w > 0 && h > 0 ? CGSize(width: w, height: h) : nil
                    }
                    if marker == 0xD8 || marker == 0x01 || (0xD0...0xD7).contains(marker) { i += 2; continue }
                    i += 2 + be(i + 2, 2)
                }
                return nil
            case .svg:
                let text = String(decoding: d.prefix(4096), as: UTF8.self)
                guard let open = text.range(of: "<svg") else { return nil }
                let tag = text[open.upperBound...].prefix { $0 != ">" }
                func attribute(_ name: String) -> String? {
                    guard let r = tag.range(of: " \(name)=") ?? tag.range(of: "\n\(name)=") ?? tag.range(of: "\t\(name)="),
                          let q = tag[r.upperBound...].first, q == "\"" || q == "'" else { return nil }
                    let rest = tag[tag.index(after: r.upperBound)...]
                    return String(rest.prefix { $0 != q })
                }
                func length(_ s: String?) -> Double? {
                    guard let s, !s.hasSuffix("%") else { return nil }
                    return Double(s.trimmingCharacters(in: .letters))
                }
                if let w = length(attribute("width")), let h = length(attribute("height")), w > 0, h > 0 { return CGSize(width: w, height: h) }
                if let v = attribute("viewBox") {
                    let n = v.split(whereSeparator: { $0 == " " || $0 == "," }).compactMap { Double($0) }
                    if n.count == 4, n[2] > 0, n[3] > 0 { return CGSize(width: n[2], height: n[3]) }
                }
                return nil
            }
        }
    }

    /// The file's JSON, as Nokcandu writes it (sorted keys, readable).
    public func encoded() throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try e.encode(self)
    }

    // MARK: Using it

    /// The controls by what they are (each target once; `parse` drops repeats).
    public var targets: [(target: Target, control: Control)] {
        controls.compactMap { c in Target(name: c.input).map { ($0, c) } }
    }
    public func control(_ t: Target) -> Control? { targets.first { $0.target == t }?.control }
    public func shape(_ t: Target) -> Shape { control(t)?.shape ?? Self.defaultShape(t) }
    /// The image's proportions, kept within reason (2:1 tall to 4:1 wide).
    public var drawnAspect: CGFloat { CGFloat(min(max(aspect ?? 1.55, 0.5), 4)) }

    /// The image's place in a picture of `size`: as large as fits, centred.
    public func imageRect(in size: CGSize) -> CGRect {
        let a = drawnAspect
        let w = min(size.width, size.height * a), h = w / a
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
    }
    /// A control's box in a picture whose image is drawn in `image`.
    public static func rect(_ c: Control, in image: CGRect) -> CGRect {
        CGRect(x: image.minX + c.x * image.width, y: image.minY + c.y * image.height, width: c.width * image.width, height: c.height * image.height)
    }

    /// A group of controls sharing one mapping panel, and where that panel goes.
    public struct Group: Sendable, Equatable {
        public var id: String
        /// Its controls, in the panel's order.
        public var members: [Target]
        public var panel: Panel?
        public var arrangement: Arrangement {
            guard panel?.arrangement == .cross, members.count == 4 else { return .list }
            let set = Set(members)
            return set == [.input(.up), .input(.down), .input(.left), .input(.right)] || set == [.input(.a), .input(.b), .input(.x), .input(.y)] ? .cross : .list
        }
    }

    /// The panels: one per group, and one for each control in no group. Members are ordered as the panel's
    /// `order` says, else the D-pad and face buttons clockwise from the top (by where they are), else as listed.
    public var groups: [Group] {
        var out: [Group] = []
        var index: [String: Int] = [:]
        for (t, c) in targets {
            let key = c.group.map { "group:" + $0 } ?? t.name
            if let i = index[key] {
                out[i].members.append(t)
                if out[i].panel == nil { out[i].panel = c.panel }
            } else {
                index[key] = out.count
                out.append(Group(id: key, members: [t], panel: c.panel))
            }
        }
        for i in out.indices where out[i].members.count > 1 {
            if let order = out[i].panel?.order {
                let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
                out[i].members.sort { (rank[$0.name] ?? Int.max) < (rank[$1.name] ?? Int.max) }
            } else {
                // Clockwise from the top, round the group's middle.
                let rects = out[i].members.compactMap { control($0)?.rect }
                let cx = rects.map(\.midX).reduce(0, +) / CGFloat(rects.count), cy = rects.map(\.midY).reduce(0, +) / CGFloat(rects.count)
                let spread = rects.contains { abs($0.midX - cx) > 0.01 } && rects.contains { abs($0.midY - cy) > 0.01 }
                if spread {
                    func angle(_ t: Target) -> Double {
                        guard let r = control(t)?.rect else { return 0 }
                        let a = atan2(Double(r.midX - cx), Double(cy - r.midY))
                        return a < -1e-9 ? a + 2 * .pi : a
                    }
                    out[i].members.sort { angle($0) < angle($1) }
                }
            }
        }
        return out
    }

    // MARK: Which layout a picture uses

    /// The layout the editor draws for a profile: the profile's own choice (`Profile.controllerLayout`), else
    /// the layout chosen for the first connected controller that has one (`assignments`, by "VVVV:PPPP"), else
    /// none (Nokcandu's built-in picture). Layouts that no longer exist are skipped.
    public static func resolve(profileChoice: String?, connected: [String], assignments: [String: String], available: Set<String>) -> String? {
        if profileChoice == PadProfiles.Profile.builtInLayout { return nil }
        if let id = profileChoice, available.contains(id) { return id }
        for c in connected { if let id = assignments[c], available.contains(id) { return id } }
        return nil
    }

    // MARK: A controller's controls, for writing a layout

    /// The controls a controller of this kind has, with the names a layout file uses: what an AI agent (or a
    /// person) matches against the controller's photo. `extras`: buttons this controller has beyond the usual
    /// set (paddles, a touchpad, Share/Capture/Mute).
    public static func controlList(name: String, ids: String?, family: Controllers.Family?, extras: Set<PadProfiles.Input>) -> Data {
        var items: [[String: String]] = []
        func add(_ t: Target, _ title: String, _ kind: String) { items.append(["input": t.name, "name": title, "kind": kind]) }
        let labels = family.flatMap { [.playstation, .nintendo].contains($0) ? $0 : nil }
        for i in [PadProfiles.Input.lt, .rt] { add(.input(i), i.title(labels), "trigger") }
        for i in [PadProfiles.Input.lb, .rb] { add(.input(i), i.title(labels), "bumper") }
        add(.stick(0), "Left stick (and its click)", "stick"); add(.stick(1), "Right stick (and its click)", "stick")
        for i in [PadProfiles.Input.up, .down, .left, .right] { add(.input(i), i.title(labels), "dpad") }
        for i in [PadProfiles.Input.a, .b, .x, .y] { add(.input(i), i.title(labels), "face") }
        for i in [PadProfiles.Input.back, .start, .guide] { add(.input(i), i.title(labels), "center") }
        for i in [PadProfiles.Input.misc, .touchpad, .paddle1, .paddle2, .paddle3, .paddle4] where extras.contains(i) {
            add(.input(i), i.title(labels), i == .misc ? "center" : i == .touchpad ? "touchpad" : "paddle")
        }
        var root: [String: Any] = ["controller": name, "buttonStyle": (family == .playstation ? ButtonStyle.playstation : family == .nintendo ? .nintendo : .xbox).rawValue,
                                   "controls": items, "format": "Nokcandu controller layout, version \(currentVersion): see docs/custom-controller-layouts.md"]
        if let ids { root["controllers"] = [ids] }
        if family == .nintendo { root["note"] = "Nintendo controllers report their buttons by the letter printed on them: a is the right-hand face button, b the bottom one." }
        return (try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data()
    }
}

// MARK: - The library of layouts

/// The layouts imported on this Mac (`~/Library/Application Support/Nokcandu/Layouts`, one `<id>.nokcandu-layout`
/// file each) and which controllers use which (`assignments.json` there, by "VVVV:PPPP"). Profiles keep their own
/// choice in `Profile.controllerLayout`.
public struct ControllerLayoutLibrary: Sendable {
    public let folder: URL
    public init(folder: URL = Self.standardFolder) { self.folder = folder }
    public static var standardFolder: URL { NokPaths.support.appendingPathComponent("Layouts", isDirectory: true) }
    var assignmentsFile: URL { folder.appendingPathComponent("assignments.json") }

    public func url(for id: String) -> URL {
        let safe = id.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" || $0 == "." ? String($0) : "_" }.joined()
        return folder.appendingPathComponent((safe.isEmpty || safe.hasPrefix(".") ? "layout" + safe : safe) + "." + ControllerLayout.fileExtension)
    }

    /// Every readable layout, by name. A file that can't be read is skipped (and listed in `unreadable`).
    public func all() -> [ControllerLayout] { scan().layouts }
    public func unreadable() -> [(file: String, problem: String)] { scan().unreadable }
    public func scan() -> (layouts: [ControllerLayout], unreadable: [(file: String, problem: String)]) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        var read: [(file: URL, layout: ControllerLayout)] = [], bad: [(String, String)] = []
        for f in files where f.pathExtension == ControllerLayout.fileExtension {
            do { read.append((f, try ControllerLayout.parse(Data(contentsOf: f)).layout)) }
            catch { bad.append((f.lastPathComponent, error.localizedDescription)) }
        }
        // Two files with the same id (one copied in by hand under another name): the one `save` writes wins, so
        // a replaced layout never comes back from an older copy.
        var byID: [String: (file: URL, layout: ControllerLayout)] = [:]
        for r in read {
            if let kept = byID[r.layout.id], isCanonical(kept.file, for: r.layout.id) || (!isCanonical(r.file, for: r.layout.id) && kept.file.lastPathComponent < r.file.lastPathComponent) { continue }
            byID[r.layout.id] = r
        }
        let out = byID.values.map(\.layout).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return (out, bad.sorted { $0.0 < $1.0 })
    }
    /// Case-insensitive, like the usual macOS volume: an atomic write keeps the existing file's case.
    private func isCanonical(_ file: URL, for id: String) -> Bool {
        file.lastPathComponent.caseInsensitiveCompare(url(for: id).lastPathComponent) == .orderedSame
    }
    /// The layout files other than `<id>.nokcandu-layout` that carry `id`.
    func otherFiles(with id: String) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter {
            $0.pathExtension == ControllerLayout.fileExtension && !isCanonical($0, for: id)
                && (try? ControllerLayout.parse(Data(contentsOf: $0)).layout.id) == id
        }
    }
    public func layout(_ id: String) -> ControllerLayout? {
        if let d = try? Data(contentsOf: url(for: id)), let l = try? ControllerLayout.parse(d).layout, l.id == id { return l }
        return all().first { $0.id == id }
    }

    public enum Outcome: Sendable, Equatable {
        case added
        /// A layout with the same id was there; it was replaced.
        case replaced(previousName: String)
    }

    /// Saves a checked layout (`ControllerLayout.parse`), replacing one with the same id. Controllers it lists
    /// that have no layout yet get it.
    @discardableResult public func save(_ layout: ControllerLayout) throws -> Outcome {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let previous = self.layout(layout.id)
        try layout.encoded().write(to: url(for: layout.id), options: .atomic)
        // Older copies of the same id under other file names would otherwise linger beside the revised file.
        // Best effort: the revised layout is saved even if an old copy can't be removed (it no longer wins in `scan`).
        for f in otherFiles(with: layout.id) { try? FileManager.default.removeItem(at: f) }
        var a = assignments()
        var changed = false
        for c in layout.controllers ?? [] where a[c] == nil { a[c] = layout.id; changed = true }
        if changed { try saveAssignments(a) }
        return previous.map { .replaced(previousName: $0.name) } ?? .added
    }

    /// Removes a layout and the controllers' choice of it. Profiles that chose it draw the automatic picture
    /// (their choice stays, so importing it again brings it back); no mapping changes.
    public func delete(_ id: String) throws {
        let f = url(for: id)
        if FileManager.default.fileExists(atPath: f.path) { try FileManager.default.removeItem(at: f) }
        for other in otherFiles(with: id) { try FileManager.default.removeItem(at: other) }
        try? FileManager.default.removeItem(at: previousURL(for: id))
        let a = assignments().filter { $0.value != id }
        try saveAssignments(a)
    }

    public func assignments() -> [String: String] {
        guard let d = try? Data(contentsOf: assignmentsFile), let a = try? JSONDecoder().decode([String: String].self, from: d) else { return [:] }
        return a
    }
    public func assign(_ id: String?, to controller: String) throws {
        guard let key = ControllerLayout.normalisedControllerID(controller) else { return }
        var a = assignments()
        a[key] = id
        try saveAssignments(a)
    }
    func saveAssignments(_ a: [String: String]) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try e.encode(a).write(to: assignmentsFile, options: .atomic)
    }

    /// What uses a layout: the controllers chosen for it and the profiles that chose it.
    public func users(of id: String, profiles: [PadProfiles.Profile]) -> (controllers: [String], profiles: [String]) {
        (assignments().filter { $0.value == id }.map(\.key).sorted(), profiles.filter { $0.controllerLayout == id }.map(\.name).sorted())
    }
}

// MARK: - Decoded images

/// Decoded layout images by layout id. An entry is reused only while the layout still has the same image, so a
/// layout replaced under the same id draws its new picture at once (not the old one until Nokcandu restarts).
public struct ControllerLayoutImageCache<Image> {
    private var entries: [String: (source: String, image: Image)] = [:]
    public init() {}
    public var count: Int { entries.count }
    public mutating func image(for layout: ControllerLayout, decode: (Data) -> Image?) -> Image? {
        if let e = entries[layout.id], e.source == layout.image { return e.image }
        entries[layout.id] = nil
        guard let d = layout.imageData, let i = decode(d) else { return nil }
        entries[layout.id] = (layout.image, i)
        return i
    }
    /// Forgets the images of layouts that are gone or whose image changed.
    public mutating func keep(only layouts: [ControllerLayout]) {
        let current = Dictionary(layouts.map { ($0.id, $0.image) }, uniquingKeysWith: { a, _ in a })
        entries = entries.filter { id, e in current[id] == e.source }
    }
}
