import AppKit
import SwiftUI
import NokcanduCore

/// `Nokcandu --mapping-check <folder>`: draws the profile editor's controller picture, compact and schematic, for
/// every controller family at the widths the editor uses, with long sample mappings on every control, and saves
/// each as a PNG in the folder for review. The schematic's rules (`MappingSchematic.problems`: nothing overlaps,
/// no line crosses another or runs over a control, lines turn only at 45° or 90°) are checked on every one; the
/// report lists any that break. Nothing is read from or saved to the user's profiles, and no controller is used.
enum MappingCheck {
    static var folder: String? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--mapping-check") else { return nil }
        return i + 1 < args.count ? args[i + 1] : nil
    }

    /// Xbox (nil), Nintendo, PlayStation, Steam Controller (2015) and (2026).
    static let families: [Controllers.Family?] = [nil, .nintendo, .playstation, .valve, .steam2026]
    /// The editor's picture: compact at most 524 wide (its pane's 560 less insets), the schematic from the
    /// stacked editor at the window's narrowest (564) to its widest pane (824).
    static let compactWidths: [CGFloat] = [420, 470, 524]
    static let schematicWidths: [CGFloat] = [564, 640, 740, 824]

    /// Long and short mappings mixed, modifier combinations among them, so the labels are tested at their widest.
    static let samples = ["L⌘+L⌥+E", "Space", "L⌃+L⇧+Esc", "LMB", "Gyro + LT", "R⌘+Tab", "Layer 2", "↑", "Reload", "—",
                          "L⇧", "Jump", "Num 5", "Scroll up", "F12", "RMB", "Esc", "⌫", "Crouch", "Map"]

    @MainActor static func picture(_ family: Controllers.Family?, selection: Binding<ControllerProfileEditor.Part>, captions: Bool) -> ControllerPicture {
        let inputs = PadProfiles.Input.allCases
        let label: (PadProfiles.Input) -> String? = { i in
            guard let n = inputs.firstIndex(of: i) else { return nil }
            // Touch zones: only some set, as a profile would.
            if [.tz2, .tc2, .tz3, .tc3].contains(i) { return nil }
            return samples[n % samples.count]
        }
        return ControllerPicture(family: family, selection: selection, tester: PadTester(),
                                 mapped: { label($0) != nil && label($0) != "—" }, label: label,
                                 stickLabel: { $0 == 0 ? "WASD" : "Mouse" }, stickDeadzone: { _ in 0.1 },
                                 tint: .accentColor, targetTint: { $0 == .lb ? .orange : nil },
                                 changed: { [.a, .rb].contains($0) }, stickChanged: { $0 == 1 }, captions: captions)
    }

    @MainActor static func runAndExit(_ folder: String) -> Never {
        AppModel.inert = true
        NSApplication.shared.setActivationPolicy(.prohibited)
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        var lines: [String] = [], failures = 0
        for family in families {
            let name = family.map(\.rawValue) ?? "xbox"
            var selection = ControllerProfileEditor.Part.input(.a)
            let binding = Binding(get: { selection }, set: { selection = $0 })
            for width in schematicWidths {
                let schematic = MappingSchematicView(picture: picture(family, selection: binding, captions: false), selection: binding, width: width)
                let problems = schematic.plan.problems
                failures += problems.isEmpty ? 0 : 1
                lines.append((problems.isEmpty ? "ok    " : "FAIL  ") + "\(name) schematic \(Int(width))" + (problems.isEmpty ? "" : ": " + problems.joined(separator: "; ")))
                save(AnyView(schematic), to: "\(folder)/\(name)-schematic-\(Int(width)).png")
            }
            for width in compactWidths {
                let compact = picture(family, selection: binding, captions: true)
                let h = family == .steam2026 ? Steam2026PictureGeometry.height(for: width) : width * 400 / 560
                // The 2026 diagram places its own captions (Steam2026PictureGeometry).
                if family != .steam2026 {
                    let size = CGSize(width: width, height: h)
                    let crowded = compact.compactCaptionPlaces(compact.geometry(size), size: size).filter(\.value.crowded).map(\.key).sorted()
                    // A caption with no free place is left out (never drawn over anything; its mapping stays in
                    // the tooltip). Allowed only below the editor's usual width, where the picture is smallest.
                    let fails = !crowded.isEmpty && width >= compactWidths.last!
                    failures += fails ? 1 : 0
                    lines.append((crowded.isEmpty ? "ok    " : fails ? "FAIL  " : "note  ") + "\(name) compact \(Int(width))"
                                 + (crowded.isEmpty ? "" : ": no free place for " + crowded.joined(separator: ", ") + " (tooltip only)"))
                }
                save(AnyView(compact.frame(width: width, height: h)), to: "\(folder)/\(name)-compact-\(Int(width)).png")
            }
        }
        // The whole editor, as it opens in a window: the picture (in the view chosen with
        // `-controllerPictureStyle schematic|compact`, a launch argument that saves nothing) beside its settings.
        let pad = PadProfiles.Profile(id: "nokcandu-mapping-check", name: "Mapping check")
        for (w, h) in [(1280.0, 820.0), (860.0, 900.0)] {
            save(AnyView(ControllerProfileEditor(profile: pad, own: false, gameName: "", all: [pad], embedded: true) { _ in }.frame(width: w, height: h)),
                 to: "\(folder)/editor-\(Int(w)).png")
        }
        lines.append(failures == 0 ? "Mapping check passed." : "Mapping check FAILED: \(failures) pictures break the rules.")
        print(lines.joined(separator: "\n"))
        exit(failures == 0 ? 0 : 1)
    }

    /// Draws a view in a (never shown) window, at 2× in the light appearance, and writes it as a PNG.
    @MainActor static func save(_ view: AnyView, to path: String) {
        let hosting = NSHostingView(rootView: view.padding(12).background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, .light))
        let size = hosting.fittingSize
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = hosting
        hosting.frame = CGRect(origin: .zero, size: size)
        for _ in 0..<4 { hosting.layoutSubtreeIfNeeded(); RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        window.close()
    }
}
