import Foundation

extension ControllerLayout {
    /// The example layout shipped with Nokcandu (Settings › Controllers › Layouts › Add Example, and
    /// `docs/examples/example-controller.nokcandu-layout`): an original drawing of a generic controller with
    /// every usual control, panel offsets, a D-pad listed clockwise as a cross group and a per-control label.
    public static let example: ControllerLayout = {
        // The drawing's units: 800 × 520. Controls are given in those units here and stored as fractions.
        func c(_ input: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double, shape: Shape? = nil, group: String? = nil,
               panel: Panel? = nil, label: String? = nil) -> Control {
            func r(_ v: Double) -> Double { (v * 10000).rounded() / 10000 }
            return Control(input: input, x: r(x / 800), y: r(y / 520), width: r(w / 800), height: r(h / 520), shape: shape, group: group, panel: panel, label: label)
        }
        let controls = [
            c("lt", 150, 18, 110, 42, group: "leftShoulder", panel: Panel(dx: -0.3, dy: -0.04), label: "L2"),
            c("lb", 130, 68, 150, 32, group: "leftShoulder"),
            c("rt", 540, 18, 110, 42, group: "rightShoulder", panel: Panel(dx: 0.3, dy: -0.04), label: "R2"),
            c("rb", 520, 68, 150, 32, group: "rightShoulder"),
            c("lstick", 182, 152, 96, 96),
            c("rstick", 442, 282, 96, 96),
            c("up", 293, 276, 34, 40, group: "dpad", panel: Panel(dx: -0.3, dy: 0.1, arrangement: .cross)),
            c("left", 256, 313, 40, 34, group: "dpad"),
            c("right", 324, 313, 40, 34, group: "dpad"),
            c("down", 293, 344, 34, 40, group: "dpad"),
            c("y", 548, 130, 44, 44, group: "face", panel: Panel(dx: 0.3, dy: -0.02)),
            c("x", 500, 178, 44, 44, group: "face"),
            c("b", 596, 178, 44, 44, group: "face"),
            c("a", 548, 226, 44, 44, group: "face"),
            c("back", 318, 179, 44, 22),
            c("start", 438, 179, 44, 22),
            c("guide", 378, 228, 44, 44),
        ]
        return ControllerLayout(id: "nokcandu-example-controller", name: "Example controller", buttonStyle: .xbox,
                                controls: controls, image: Data(exampleSVG.utf8).base64EncodedString(), aspect: 800.0 / 520.0)
    }()

    /// An original line drawing of a generic two-stick controller (no maker's design or logo).
    static let exampleSVG = """
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 800 520" width="800" height="520">
      <defs>
        <linearGradient id="body" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stop-color="#8a8f98"/><stop offset="1" stop-color="#5d626b"/>
        </linearGradient>
      </defs>
      <rect x="150" y="18" width="110" height="42" rx="16" fill="#4a4e55"/>
      <rect x="540" y="18" width="110" height="42" rx="16" fill="#4a4e55"/>
      <rect x="130" y="68" width="150" height="32" rx="16" fill="#555a62"/>
      <rect x="520" y="68" width="150" height="32" rx="16" fill="#555a62"/>
      <path d="M160 100 H640 C720 100 770 160 780 260 C792 380 770 490 700 500 C650 506 620 470 590 420 H210 C180 470 150 506 100 500 C30 490 8 380 20 260 C30 160 80 100 160 100 Z" fill="url(#body)" stroke="#3b3f45" stroke-width="3"/>
      <circle cx="230" cy="200" r="56" fill="#43474e"/><circle cx="230" cy="200" r="40" fill="#2f3237"/>
      <circle cx="490" cy="330" r="56" fill="#43474e"/><circle cx="490" cy="330" r="40" fill="#2f3237"/>
      <path d="M293 276 h34 v37 h37 v34 h-37 v37 h-34 v-37 h-37 v-34 h37 Z" fill="#2f3237"/>
      <circle cx="570" cy="152" r="22" fill="#2f3237"/><circle cx="522" cy="200" r="22" fill="#2f3237"/>
      <circle cx="618" cy="200" r="22" fill="#2f3237"/><circle cx="570" cy="248" r="22" fill="#2f3237"/>
      <rect x="318" y="179" width="44" height="22" rx="11" fill="#2f3237"/>
      <rect x="438" y="179" width="44" height="22" rx="11" fill="#2f3237"/>
      <circle cx="400" cy="250" r="22" fill="#2f3237" stroke="#9aa0a8" stroke-width="2"/>
    </svg>
    """
}
