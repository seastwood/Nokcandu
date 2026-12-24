import Foundation
import CoreGraphics

/// Corrections to a layout made in the profile editor (Edit Layout): saying which control a region really is
/// (swapping two that were placed the wrong way round), renaming it, changing its outline, moving, resizing,
/// adding and removing regions. Each returns a new layout that `parse` reads back unchanged, so an edited layout
/// is saved, shared and imported like any other file.
extension ControllerLayout {
    /// Every control a layout can place, in the order the editor lists them.
    public static let placeableTargets: [Target] = [.stick(0), .stick(1)]
        + ([.lt, .rt, .lb, .rb, .up, .down, .left, .right, .a, .b, .x, .y, .back, .start, .guide, .misc, .touchpad,
            .paddle1, .paddle2, .paddle3, .paddle4] as [PadProfiles.Input]).map { Target.input($0) }

    /// The controls not on the picture yet.
    public var unplacedTargets: [Target] {
        let placed = Set(targets.map(\.target))
        return Self.placeableTargets.filter { !placed.contains($0) }
    }

    func index(of t: Target) -> Int? { controls.firstIndex { Target(name: $0.input) == t } }

    /// The region placed for `from` is `to`. If `to` is on the picture already, the two swap: each region keeps
    /// its place, outline, name on the picture and panel, and only what it reads changes. Panel orders follow.
    public func reassigning(_ from: Target, to: Target) -> ControllerLayout {
        guard from != to, let a = index(of: from) else { return self }
        var l = self
        let other = index(of: to)
        l.controls[a].input = to.name
        if let b = other { l.controls[b].input = from.name }
        // Panel orders list controls by name: keep each region where it was in its panel.
        for i in l.controls.indices {
            guard let order = l.controls[i].panel?.order else { continue }
            l.controls[i].panel?.order = order.map { $0 == from.name ? to.name : $0 == to.name && other != nil ? from.name : $0 }
        }
        return l
    }

    /// The name shown for a control in place of the button style's (nil or blank: the usual name). Up to 12
    /// characters, as `parse` reads them (kept as typed, so a space can be typed between words).
    public func relabelling(_ t: Target, _ label: String?) -> ControllerLayout {
        guard let i = index(of: t) else { return self }
        var l = self
        let text = label ?? ""
        l.controls[i].label = text.trimmingCharacters(in: .whitespaces).isEmpty ? nil : String(text.prefix(12))
        return l
    }

    /// A control's outline (nil: the usual one for it).
    public func reshaping(_ t: Target, _ shape: Shape?) -> ControllerLayout {
        guard let i = index(of: t) else { return self }
        var l = self
        l.controls[i].shape = shape
        return l
    }

    /// The smallest region, as a fraction of the image (`parse` refuses anything under 0.002).
    public static let smallestRegion = 0.01

    /// A control's box (fractions of the image), kept inside the image and no smaller than `smallestRegion`.
    public func moving(_ t: Target, to rect: CGRect) -> ControllerLayout {
        guard let i = index(of: t), rect.minX.isFinite, rect.minY.isFinite, rect.width.isFinite, rect.height.isFinite else { return self }
        var l = self
        let w = min(max(Double(rect.width), Self.smallestRegion), 1), h = min(max(Double(rect.height), Self.smallestRegion), 1)
        l.controls[i].width = w
        l.controls[i].height = h
        l.controls[i].x = min(max(Double(rect.minX), 0), 1 - w)
        l.controls[i].y = min(max(Double(rect.minY), 0), 1 - h)
        return l
    }

    /// Puts a control that isn't on the picture yet in the middle of it, at a usual size for its kind.
    public func adding(_ t: Target) -> ControllerLayout {
        guard index(of: t) == nil else { return self }
        let size: CGSize = switch t {
        case .stick: CGSize(width: 0.12, height: 0.12 * drawnAspect)
        case .input(.touchpad): CGSize(width: 0.25, height: 0.18)
        case .input(let i) where [.lb, .rb, .lt, .rt].contains(i): CGSize(width: 0.09, height: 0.05)
        default: CGSize(width: 0.06, height: 0.06 * drawnAspect)
        }
        var l = self
        let w = min(Double(size.width), 0.5), h = min(Double(size.height), 0.5)
        l.controls.append(Control(input: t.name, x: 0.5 - w / 2, y: 0.5 - h / 2, width: w, height: h))
        return l
    }

    /// Takes a control off the picture (never the last one: a layout needs at least one). Its group's panel
    /// settings pass to another control of the group.
    public func removing(_ t: Target) -> ControllerLayout {
        guard controls.count > 1, let i = index(of: t) else { return self }
        var l = self
        let gone = l.controls.remove(at: i)
        if let g = gone.group, let panel = gone.panel, !l.controls.contains(where: { $0.group == g && $0.panel != nil }),
           let heir = l.controls.firstIndex(where: { $0.group == g }) {
            l.controls[heir].panel = panel
        }
        for j in l.controls.indices {
            guard let order = l.controls[j].panel?.order else { continue }
            let kept = order.filter { $0 != t.name }
            l.controls[j].panel?.order = kept.isEmpty ? nil : kept
        }
        return l
    }
}

extension ControllerLayout.Target {
    /// The control's name in the editor, with the layout's button names.
    public func title(_ family: Controllers.Family?) -> String {
        switch self {
        case .stick(let s): s == 0 ? "Left stick" : "Right stick"
        case .input(let i): i.title(family)
        }
    }
    /// The control a press on the controller is: a stick's click is its stick. Nil for inputs a layout doesn't place.
    public init?(pressed i: PadProfiles.Input) {
        switch i {
        case .ls: self = .stick(0)
        case .rs: self = .stick(1)
        default:
            guard ControllerLayout.placeable.contains(i) else { return nil }
            self = .input(i)
        }
    }
}

// MARK: - The version before an edit

extension ControllerLayoutLibrary {
    /// Where the version a save replaced is kept (one per layout): `Previous/` beside the layouts, which the
    /// library doesn't read as layouts.
    public var previousFolder: URL { folder.appendingPathComponent("Previous", isDirectory: true) }
    public func previousURL(for id: String) -> URL { previousFolder.appendingPathComponent(url(for: id).lastPathComponent) }

    /// The version kept by the last `save(_:keepingPrevious:)` of this layout, if it can still be read.
    public func previousVersion(_ id: String) -> ControllerLayout? {
        guard let d = try? Data(contentsOf: previousURL(for: id)), let l = try? ControllerLayout.parse(d).layout, l.id == id else { return nil }
        return l
    }

    /// Saves an edited layout, first keeping the file it replaces in `Previous/` (that layout's last kept version
    /// is overwritten). Nothing is kept for a new layout.
    @discardableResult public func save(_ layout: ControllerLayout, keepingPrevious: Bool) throws -> Outcome {
        // The file the layout was read from: `<id>.nokcandu-layout`, else a copy under another name (which `save`
        // then removes, so it has to be kept here).
        if keepingPrevious, let current = (try? Data(contentsOf: url(for: layout.id))) ?? otherFiles(with: layout.id).first.flatMap({ try? Data(contentsOf: $0) }) {
            try FileManager.default.createDirectory(at: previousFolder, withIntermediateDirectories: true)
            try current.write(to: previousURL(for: layout.id), options: .atomic)
        }
        return try save(layout)
    }

    /// Puts the kept version back. The version it replaces is kept in its place, so restoring again undoes it.
    public func restorePrevious(_ id: String) throws {
        guard let previous = previousVersion(id) else { throw ControllerLayout.Problem("There's no earlier version of this layout.") }
        try save(previous, keepingPrevious: true)
    }
}
