import AppKit
import SwiftUI
import NokcanduCore

/// `Nokcandu --ui-check <report file>`: lays out the main window at its smallest size in every sidebar tab, with
/// worst-case content (many games with very long names, warnings showing, a game selected), and checks that
/// nothing needs more room than the window has. A view that does pushes the whole window's layout past its edges:
/// the sidebar tabs, search field and footer end up off screen (a long login-item warning did this once).
///
/// It runs with an inert model: no services start, no library is read, no setting is saved, and controllers
/// aren't touched, so it can run while Nokcandu itself is open. build-app.sh --test runs it before installing.
enum UICheck {
    static var reportPath: String? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--ui-check") else { return nil }
        return i + 1 < args.count ? args[i + 1] : "/dev/stdout"
    }

    /// The window's smallest size (LibraryView's minimum frame in NokcanduApp).
    static let minimum = CGSize(width: 860, height: 680)

    struct Scenario {
        var name: String
        var tab: AppModel.SidebarTab
        var conflicts: Bool
        var selectGame: Bool
        var size: CGSize
    }

    static var scenarios: [Scenario] {
        var out: [Scenario] = []
        for size in [minimum, CGSize(width: 1400, height: 900)] {
            for tab in AppModel.SidebarTab.allCases {
                for conflicts in [false, true] {
                    for select in tab == .games ? [false, true] : [false] {
                        out.append(Scenario(name: "\(tab.rawValue) \(Int(size.width))x\(Int(size.height))" + (conflicts ? " +warning" : "") + (select ? " +game" : ""),
                                            tab: tab, conflicts: conflicts, selectGame: select, size: size))
                    }
                }
            }
        }
        return out
    }

    @MainActor static func runAndExit(_ report: String) -> Never {
        AppModel.inert = true
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let long = "An Extremely Long Game Name That Keeps Going Far Past The Edge Of The Sidebar (Community Edition)"
        let games = (0..<60).map { i in
            InstalledGame.layoutSample(name: i % 3 == 0 ? "\(long) \(i)" : "Game \(i)",
                                       at: URL(fileURLWithPath: "/nonexistent/nokcandu-ui-check/Game \(i).app"))
        }
        let warning = GamesVolumeConflict(label: "com.example.a-very-long-login-item-label-that-keeps-going.mount",
                                          file: URL(fileURLWithPath: "/nonexistent/nokcandu-ui-check/item.plist"),
                                          images: ["/Volumes/Drive/A Very Long Games Volume Name Used To Check Layout.sparsebundle"],
                                          canTurnOff: true)
        var lines: [String] = []
        var failures = 0
        for s in scenarios {
            let model = AppModel()
            model.fillForLayoutCheck(games: games, conflicts: s.conflicts ? [warning, warning] : [])
            model.sidebarTab = s.tab
            if s.selectGame { model.selection = games.first?.id }
            let problems = check(model: model, size: s.size)
            lines.append((problems.isEmpty ? "ok    " : "FAIL  ") + s.name + (problems.isEmpty ? "" : ": " + problems.joined(separator: "; ")))
            failures += problems.isEmpty ? 0 : 1
        }
        // The detail pages with the most settings, at the detail pane's narrowest (the window's smallest size less
        // the sidebar) and a roomy width: nothing may be wider than the page (cut off at the right).
        var pages = 0
        for (name, view) in detailPages(games: games) {
            for width in [600.0, 1100.0] {
                let problems = checkPage(view, width: width)
                pages += 1
                lines.append((problems.isEmpty ? "ok    " : "FAIL  ") + "\(name) \(Int(width)) wide" + (problems.isEmpty ? "" : ": " + problems.joined(separator: "; ")))
                failures += problems.isEmpty ? 0 : 1
            }
        }
        // The sidebar tabs: names while they fit, icons only in a narrower sidebar, and never narrower than the icons.
        let tabProblems = checkTabs()
        lines.append((tabProblems.isEmpty ? "ok    " : "FAIL  ") + "sidebar tabs, wide and narrow" + (tabProblems.isEmpty ? "" : ": " + tabProblems.joined(separator: "; ")))
        failures += tabProblems.isEmpty ? 0 : 1
        let total = scenarios.count + pages + 1
        lines.append(failures == 0 ? "UI check passed (\(total) layouts)." : "UI check FAILED: \(failures) of \(total) layouts.")
        let text = lines.joined(separator: "\n") + "\n"
        if report == "/dev/stdout" { print(text, terminator: "") } else { try? text.write(toFile: report, atomically: true, encoding: .utf8) }
        exit(failures == 0 ? 0 : 1)
    }

    @MainActor static func check(model: AppModel, size: CGSize) -> [String] {
        var problems: [String] = []
        let root = LibraryView().environmentObject(model).frame(minWidth: minimum.width, minHeight: minimum.height)
        // The smallest size the content can be laid out in, at the window's width.
        let needed = NSHostingController(rootView: root).sizeThatFits(in: CGSize(width: size.width, height: 1))
        if needed.height > size.height + 1 { problems.append("needs \(Int(needed.height)) pt of height, the window has \(Int(size.height))") }
        let neededWidth = NSHostingController(rootView: root).sizeThatFits(in: CGSize(width: 1, height: size.height))
        if neededWidth.width > size.width + 1 { problems.append("needs \(Int(neededWidth.width)) pt of width, the window has \(Int(size.width))") }

        // Laid out in a real (never shown) window: the sidebar tabs must sit inside the window, below its title bar.
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let hosting = NSHostingView(rootView: root)
        window.contentView = hosting
        window.setContentSize(size)
        for _ in 0..<5 {
            hosting.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        if let tabs = find(NSSegmentedControl.self, in: hosting) {
            let r = tabs.convert(tabs.bounds, to: nil)
            let visible = window.contentLayoutRect
            if r.minY < visible.minY - 1 || r.maxY > visible.maxY + 1 {
                problems.append("sidebar tabs are outside the window (at y \(Int(r.minY))–\(Int(r.maxY)), visible \(Int(visible.minY))–\(Int(visible.maxY)))"
                                + "; scroll views: " + all(NSScrollView.self, in: hosting).map { v in let f = v.convert(v.bounds, to: nil); return "\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))×\(Int(f.height)) doc \(Int(v.documentView?.frame.height ?? -1))" }.joined(separator: " | ")
                                + "; split views: " + all(NSSplitView.self, in: hosting).map { v in let f = v.convert(v.bounds, to: nil); return "\(Int(f.minY))–\(Int(f.maxY)) [" + v.arrangedSubviews.map { "\(Int($0.frame.height))" }.joined(separator: ",") + "]" }.joined(separator: " | "))
            }
        } else if model.features.visible.count > 1 {
            problems.append("sidebar tabs weren't laid out")
        }
        window.close()
        return problems
    }

    /// The sidebar's narrowest width (navigationSplitViewColumnWidth's minimum in LibraryView), less its padding.
    static let narrowestTabs: CGFloat = 170 - 20

    @MainActor static func checkTabs() -> [String] {
        var problems: [String] = []
        let c = SidebarTabControl()
        c.segmentDistribution = .fillEqually
        c.tabs = AppFeature.allCases.map { .init(title: SidebarTabs.title($0), symbol: $0.symbol, tooltip: $0.detail) }
        if c.iconWidth > narrowestTabs { problems.append("icons alone need \(Int(c.iconWidth)) pt, the narrowest sidebar has \(Int(narrowestTabs))") }
        if c.fullWidth <= c.iconWidth { problems.append("names add no width (\(Int(c.fullWidth)) pt)") }
        // The sidebar's usual width (ideal 260, less padding) shows the names.
        if c.fullWidth > 240 { problems.append("names need \(Int(c.fullWidth)) pt, more than the usual sidebar's 240") }
        c.setFrameSize(NSSize(width: c.fullWidth + 20, height: 24))
        if !c.showsTitles || (c.label(forSegment: 0) ?? "").isEmpty { problems.append("names hidden at \(Int(c.fullWidth + 20)) pt") }
        c.setFrameSize(NSSize(width: c.fullWidth - 10, height: 24))
        if c.showsTitles || !(c.label(forSegment: 0) ?? "").isEmpty { problems.append("names still shown at \(Int(c.fullWidth - 10)) pt, they need \(Int(c.fullWidth))") }
        if c.image(forSegment: 0) == nil { problems.append("no icon in icons-only mode") }
        c.setFrameSize(NSSize(width: c.fullWidth, height: 24))
        if !c.showsTitles { problems.append("names not restored at \(Int(c.fullWidth)) pt") }
        return problems
    }

    /// The stream profile page (every setting, VRR included) and the controller profile editor (with a gyro, so its
    /// response graph shows), built from samples: nothing is read from or saved to the user's own.
    @MainActor static func detailPages(games: [InstalledGame]) -> [(String, AnyView)] {
        var host = StreamHost(id: "nokcandu-ui-check", name: "A Host With A Rather Long Name For Checking Layout")
        host.apps = [StreamApp(id: 1, name: "Desktop")]
        var stream = StreamProfile(id: "nokcandu-ui-check", hostID: host.id, name: "A Stream Profile With A Long Name")
        stream.video.renderer = .metal; stream.video.vrr = true
        var pad = PadProfiles.Profile(id: "nokcandu-ui-check", name: "A Controller Profile With A Very Long Name Indeed")
        var g = PadProfiles.Gyro(output: .mouse)
        g.curve = [.init(speed: 0, sensitivity: 6), .init(speed: 5, sensitivity: 6), .init(speed: 75, sensitivity: 12), .init(speed: 400, sensitivity: 12)]
        g.tightening = 1.5; g.smoothing = 3; g.filter = true
        pad.gyro = g
        return [
            ("stream profile page", AnyView(StreamProfileEditor(profile: stream, host: host))),
            ("controller profile editor", AnyView(ControllerProfileEditor(profile: pad, own: false, gameName: "", all: [pad], embedded: true) { _ in })),
            ("PlayStation risk notice", AnyView(PlayStationRiskNotice(onCancel: {}))),
            ("PlayStation risk notice, read again", AnyView(PlayStationRiskNotice(onDone: {}).frame(width: 440))),
        ]
    }

    /// Lays a page out in a real (never shown) window and reports anything wider than the window: a scroll view's
    /// content, or the page as a whole.
    @MainActor static func checkPage(_ view: AnyView, width: Double) -> [String] {
        var problems: [String] = []
        let size = CGSize(width: width, height: 800)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let hosting = NSHostingView(rootView: view.frame(width: width, height: size.height))
        window.contentView = hosting
        window.setContentSize(size)
        for _ in 0..<5 { hosting.layoutSubtreeIfNeeded(); RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        for scroll in all(NSScrollView.self, in: hosting) {
            guard let doc = scroll.documentView else { continue }
            let over = doc.frame.width - scroll.contentView.bounds.width
            if over > 2 { problems.append("content \(Int(over)) pt wider than its scroll area") }
        }
        let needed = NSHostingController(rootView: view).sizeThatFits(in: CGSize(width: 1, height: size.height))
        if needed.width > width + 1 { problems.append("needs \(Int(needed.width)) pt of width") }
        window.close()
        return problems
    }

    static func all<T: NSView>(_ type: T.Type, in view: NSView) -> [T] {
        ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap { all(type, in: $0) }
    }

    static func find<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
        if let v = view as? T { return v }
        for sub in view.subviews { if let v = find(type, in: sub) { return v } }
        return nil
    }
}
