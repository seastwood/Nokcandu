// swift-tools-version:5.9
import PackageDescription

// The code the app and its addons share, built as one dynamic library (libNokcanduCore.dylib, in
// Contents/Frameworks). It lives in its own package because SwiftPM links a target statically into every product
// of the same package that uses it: the app and the Streams addon would then each carry a private copy of every
// singleton. A product of another package with `type: .dynamic` is linked dynamically. The sources stay under the
// repository's Sources folder (these are symbolic links). See docs/plugin-architecture.md.
let package = Package(
    name: "NokcanduShared",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "NokcanduCore", type: .dynamic, targets: ["NokcanduPadEngine", "NokcanduLink", "NokcanduCore", "NokcanduAddonKit"]),
        // For nokcandu-settings only: the updater and the recovery copies run it from outside the app (copied as
        // replace-helper and restore-helper), where Contents/Frameworks isn't next to it, so it links its own copy.
        .library(name: "NokcanduCoreStatic", type: .static, targets: ["NokcanduPadEngine", "NokcanduLink", "NokcanduCore"]),
    ],
    targets: [
        .target(name: "NokcanduPadEngine", path: "Sources/NokcanduPadEngine"),
        // The link protocol for connectors (nokcandu_link.h) and its small C client; see docs/link-protocol.md.
        .target(name: "NokcanduLink", path: "Sources/NokcanduLink"),
        .target(name: "NokcanduCore", dependencies: ["NokcanduPadEngine", "NokcanduLink"], path: "Sources/NokcanduCore"),
        .target(name: "NokcanduAddonKit", dependencies: ["NokcanduCore"], path: "Sources/NokcanduAddonKit"),
    ]
)
