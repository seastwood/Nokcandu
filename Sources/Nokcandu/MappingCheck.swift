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
    /// The editor's picture: compact from 420 to its widest (ControllerProfileEditor.widestCompact), the schematic
    /// from its narrowest (narrowestSchematic; narrower, the editor shows the compact picture) through its width
    /// under floating settings (schematicPictureMinimum less the scroll bar's room) to its widest (widestSchematic).
    static let compactWidths: [CGFloat] = [420, 470, 524, 560, ControllerProfileEditor.widestCompact]
    static let schematicWidths: [CGFloat] = [ControllerProfileEditor.narrowestSchematic, 640,
                                             ControllerProfileEditor.schematicPictureMinimum - ControllerProfileEditor.scrollInset,
                                             740, 824, 960, ControllerProfileEditor.widestSchematic]

    /// Long and short mappings mixed, modifier combinations among them, so the labels are tested at their widest.
    static let samples = ["L⌘+L⌥+E", "Space", "L⌃+L⇧+Esc", "LMB", "Gyro + LT", "R⌘+Tab", "Layer 2", "↑", "Reload", "—",
                          "L⇧", "Jump", "Num 5", "Scroll up", "F12", "RMB", "Esc", "⌫", "Crouch", "Map"]

    /// Other layers of the same profile: only short mappings, nothing mapped, or long mappings with every
    /// touch zone set too.
    enum Layer: CaseIterable { case long, short, empty, everyZone }

    @MainActor static func picture(_ family: Controllers.Family?, selection: Binding<ControllerProfileEditor.Part>, captions: Bool, tint: Color = .accentColor, short: Bool = false, layer: Layer? = nil,
                                   custom: LoadedControllerLayout? = nil) -> ControllerPicture {
        let inputs = PadProfiles.Input.allCases
        let layer = layer ?? (short ? .short : .long)
        let label: (PadProfiles.Input) -> String? = { i in
            guard let n = inputs.firstIndex(of: i) else { return nil }
            // Touch zones: only some set, as a profile would.
            if layer != .everyZone, [.tz2, .tc2, .tz3, .tc3].contains(i) { return nil }
            switch layer {
            case .short: return n % 3 == 0 ? "A" : "—"
            case .empty: return nil
            case .long, .everyZone: return samples[n % samples.count]
            }
        }
        return ControllerPicture(family: custom.map { $0.layout.buttonStyle?.family } ?? family, selection: selection, tester: PadTester(),
                                 mapped: { label($0) != nil && label($0) != "—" }, label: label,
                                 stickLabel: { $0 == 0 ? "WASD" : "Mouse" }, stickDeadzone: { _ in 0.1 },
                                 tint: tint, targetTint: { $0 == .lb ? .orange : nil },
                                 // Inherited from Base (blue): everything this "layer" doesn't change, and the left stick.
                                 inheritedTint: { [.a, .rb, .lb].contains($0) ? nil : Color(.sRGB, red: 0.2, green: 0.47, blue: 0.96) },
                                 stickInheritedTint: { $0 == 0 ? Color(.sRGB, red: 0.2, green: 0.47, blue: 0.96) : nil },
                                 changed: { [.a, .rb].contains($0) }, stickChanged: { $0 == 1 }, captions: captions, custom: custom)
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
                // Switching layers (other mappings, same controls) must not move or resize the controller, nor
                // change the canvas's size (which would move what's below it).
                let first = schematic.plan
                for layer in Layer.allCases.dropFirst() {
                    let other = MappingSchematicView(picture: picture(family, selection: binding, captions: false, layer: layer), selection: binding, width: width).plan
                    if other.picture != first.picture || other.canvas != first.canvas {
                        failures += 1
                        lines.append("FAIL  \(name) schematic \(Int(width)) \(layer): the controller moves between layers (\(first.picture), canvas \(first.canvas) vs \(other.picture), canvas \(other.canvas))")
                    }
                }
            }
            for width in compactWidths {
                let compact = picture(family, selection: binding, captions: true)
                let h = family == .steam2026 ? Steam2026PictureGeometry.height(for: width) : width * 400 / 560
                // The 2026 diagram places its own captions (Steam2026PictureGeometry).
                if family != .steam2026 {
                    let size = CGSize(width: width, height: h)
                    let crowded = compact.compactCaptionPlaces(compact.geometry(size), size: size).filter(\.value.crowded).map(\.key).sorted()
                    // A caption with no free place is left out (never drawn over anything; its mapping stays in
                    // the tooltip). Allowed only below 524, where the picture is smallest.
                    let fails = !crowded.isEmpty && width >= 524
                    failures += fails ? 1 : 0
                    lines.append((crowded.isEmpty ? "ok    " : fails ? "FAIL  " : "note  ") + "\(name) compact \(Int(width))"
                                 + (crowded.isEmpty ? "" : ": no free place for " + crowded.joined(separator: ", ") + " (tooltip only)"))
                }
                save(AnyView(compact.frame(width: width, height: h)), to: "\(folder)/\(name)-compact-\(Int(width)).png")
            }
        }
        // Custom layouts (GitHub issue 23): the shipped example, and the example with a touchpad, Share and back
        // paddles added in PlayStation style. The same rules hold, whatever the layout's panel offsets.
        for (name, custom) in customLayouts {
            var selection = ControllerProfileEditor.Part.input(.a)
            let binding = Binding(get: { selection }, set: { selection = $0 })
            for width in schematicWidths {
                let schematic = MappingSchematicView(picture: picture(nil, selection: binding, captions: false, custom: custom), selection: binding, width: width)
                let problems = schematic.plan.problems
                failures += problems.isEmpty ? 0 : 1
                lines.append((problems.isEmpty ? "ok    " : "FAIL  ") + "\(name) schematic \(Int(width))" + (problems.isEmpty ? "" : ": " + problems.joined(separator: "; ")))
                save(AnyView(schematic), to: "\(folder)/\(name)-schematic-\(Int(width)).png")
                let first = schematic.plan
                for layer in Layer.allCases.dropFirst() {
                    let other = MappingSchematicView(picture: picture(nil, selection: binding, captions: false, layer: layer, custom: custom), selection: binding, width: width).plan
                    if other.picture != first.picture || other.canvas != first.canvas {
                        failures += 1
                        lines.append("FAIL  \(name) schematic \(Int(width)) \(layer): the controller moves between layers")
                    }
                }
            }
            for width in compactWidths {
                let compact = picture(nil, selection: binding, captions: true, custom: custom)
                let size = CGSize(width: width, height: custom.height(for: width))
                let crowded = compact.compactCaptionPlaces(compact.geometry(size), size: size).filter(\.value.crowded).map(\.key).sorted()
                lines.append((crowded.isEmpty ? "ok    " : "note  ") + "\(name) compact \(Int(width))" + (crowded.isEmpty ? "" : ": no free place for " + crowded.joined(separator: ", ") + " (tooltip only)"))
                save(AnyView(compact.frame(width: width, height: size.height)), to: "\(folder)/\(name)-compact-\(Int(width)).png")
            }
        }
        // Edit Layout on the example layout, with Home and Capture swapped and the right stick selected.
        if let example = customLayouts.first?.1.layout {
            save(AnyView(ControllerProfileEditor(profile: PadProfiles.Profile(id: "nokcandu-mapping-check", name: "Mapping check"), all: [], embedded: true,
                                                 settingsPanelOpen: true, editingLayout: example.reassigning(.input(.guide), to: .input(.start))) { _ in }
                .frame(width: 1280, height: 820)), to: "\(folder)/editor-edit-layout-1280.png")
        }
        // The whole editor, as it opens in a window: the picture (in the view chosen with
        // `-controllerPictureStyle schematic|compact`, a launch argument that saves nothing) beside its settings.
        let pad = PadProfiles.Profile(id: "nokcandu-mapping-check", name: "Mapping check")
        for (w, h) in [(1280.0, 820.0), (860.0, 900.0), (1600.0, 960.0)] {
            save(AnyView(ControllerProfileEditor(profile: pad, all: [pad], embedded: true) { _ in }.frame(width: w, height: h)),
                 to: "\(folder)/editor-\(Int(w)).png")
        }
        // Short, so the picture pane scrolls: its scroll bar (run with `-AppleShowScrollBars Always` to see the
        // always-shown kind) must show whole, between the header's edge and the test strip, clear of the settings.
        save(AnyView(ControllerProfileEditor(profile: pad, all: [pad], embedded: true, settingsPanelOpen: true) { _ in }.frame(width: 1280, height: 560)),
             to: "\(folder)/editor-1280-scrolling.png")
        // Narrow, with the settings panel slid out over the picture, as after clicking a control.
        save(AnyView(ControllerProfileEditor(profile: pad, all: [pad], embedded: true, settingsPanelOpen: true) { _ in }.frame(width: 760, height: 820)),
             to: "\(folder)/editor-760-settings-panel.png")
        // As narrow as the sidebar leaves it: the header controls wrap instead of pushing the editor out of both sides.
        save(AnyView(ControllerProfileEditor(profile: pad, all: [pad], embedded: true, settingsPanelOpen: true) { _ in }.frame(width: 520, height: 820)),
             to: "\(folder)/editor-520-settings-panel.png")
        // Layer colours that would vanish against the background if drawn as set: black in Dark Mode, white in
        // Light Mode. Shapes stay in the chosen colour with a readable edge, text is drawn readable (LayerInk).
        // Look at these to judge contrast.
        for (hex, dark) in [("#000000", true), ("#FFFFFF", false)] {
            var p = pad
            p.layers[0].color = hex
            let c = ControllerOverlaySettings.rgb(hex)!
            var selection = ControllerProfileEditor.Part.input(.a)
            let binding = Binding(get: { selection }, set: { selection = $0 })
            let compact = picture(nil, selection: binding, captions: true, tint: Color(.sRGB, red: c.r, green: c.g, blue: c.b))
            save(AnyView(compact.frame(width: 560, height: 400)), to: "\(folder)/layer-\(hex.dropFirst())-\(dark ? "dark" : "light")-compact.png", dark: dark)
            save(AnyView(MappingSchematicView(picture: picture(nil, selection: binding, captions: false, tint: Color(.sRGB, red: c.r, green: c.g, blue: c.b)), selection: binding, width: 760)),
                 to: "\(folder)/layer-\(hex.dropFirst())-\(dark ? "dark" : "light")-schematic.png", dark: dark)
            save(AnyView(ControllerProfileEditor(profile: p, all: [p], embedded: true) { _ in }.frame(width: 1280, height: 820)),
                 to: "\(folder)/editor-layer-\(hex.dropFirst())-\(dark ? "dark" : "light").png", dark: dark)
        }
        // The test's timeline (GitHub issue 24): presses and what the game got over the last seconds, with two
        // presses at the same moment, a held movement and long names, in both appearances.
        let timeline = PadTestTimelineModel()
        // Recorded afresh for each picture: the timeline ages on the live clock while the pictures are saved.
        func sample() -> PadTestTimeline {
            var sample = PadTestTimeline()
            let now = PadTester.now()
            for (label, lane, ago, combining) in [("A", PadTestTimeline.Lane.input, 3.6, false), ("Space", .output, 3.58, false),
                                                  ("Right stick", .input, 2.2, true), ("Mouse movement", .output, 2.2, true),
                                                  ("LB", .input, 1.2, false), ("RB", .input, 1.2, false), ("L⌘+L⌥+E", .output, 1.19, false),
                                                  ("Left click", .output, 1.18, false), ("X", .input, 0.1, false), ("Reload", .output, 0.08, false)] {
                sample.record(label, lane: lane, at: now - ago, combining: combining)
            }
            return sample
        }
        for (width, dark) in [(420.0, false), (640.0, false), (640.0, true)] {
            timeline.show(sample())
            save(AnyView(PadTestTimelineView(model: timeline).frame(width: width)), to: "\(folder)/test-timeline-\(Int(width))-\(dark ? "dark" : "light").png", dark: dark)
        }
        failures += unreadableCheckLayouts
        lines.append(failures == 0 ? "Mapping check passed." : "Mapping check FAILED: \(failures) pictures break the rules.")
        print(lines.joined(separator: "\n"))
        exit(failures == 0 ? 0 : 1)
    }

    @MainActor static var unreadableCheckLayouts = 0

    /// The custom layouts the check draws.
    @MainActor static var customLayouts: [(String, LoadedControllerLayout)] {
        let base = ControllerLayout.example
        var extra = base
        extra.id = "mapping-check-extra"; extra.buttonStyle = .playstation
        func at(_ input: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double, panel: ControllerLayout.Panel? = nil) -> ControllerLayout.Control {
            .init(input: input, x: x / 800, y: y / 520, width: w / 800, height: h / 520, panel: panel)
        }
        extra.controls += [at("touchpad", 330, 108, 140, 58, panel: .init(dy: -0.2)), at("misc", 388, 186, 24, 14),
                           at("paddle2", 104, 428, 40, 40, panel: .init(dx: -0.2)), at("paddle1", 656, 428, 40, 40, panel: .init(dx: 0.2))]
        func loaded(_ l: ControllerLayout) -> LoadedControllerLayout { .init(layout: l, image: l.imageData.flatMap(NSImage.init(data:))) }
        var all = [("custom-example", loaded(base)), ("custom-extra", loaded(extra))]
        // Layout files to check as well (`NOKCANDU_CHECK_LAYOUTS`, paths separated by ":"), such as a new layout
        // made from a photo. A file that can't be read is reported and fails the check.
        for path in (ProcessInfo.processInfo.environment["NOKCANDU_CHECK_LAYOUTS"] ?? "").split(separator: ":").map(String.init) {
            let name = "file-" + URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
            do {
                let parsed = try ControllerLayout.parse(try Data(contentsOf: URL(fileURLWithPath: path)))
                parsed.warnings.forEach { print("note  \(name): \($0)") }
                all.append((name, loaded(parsed.layout)))
            } catch {
                print("FAIL  \(name): \(error.localizedDescription)")
                unreadableCheckLayouts += 1
            }
        }
        return all
    }

    /// Draws a view in a (never shown) window, at 2× in the light (or dark) appearance, and writes it as a PNG.
    @MainActor static func save(_ view: AnyView, to path: String, dark: Bool = false) {
        let hosting = NSHostingView(rootView: view.padding(12).background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, dark ? .dark : .light))
        let size = hosting.fittingSize
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = hosting
        hosting.frame = CGRect(origin: .zero, size: size)
        for _ in 0..<4 { hosting.layoutSubtreeIfNeeded(); RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        window.close()
    }
}
