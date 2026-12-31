// swift-tools-version:5.9
import PackageDescription

let shared: Target.Dependency = .product(name: "NokcanduCore", package: "NokcanduShared")
// Where the shared library is found: the app's Contents/Frameworks, for the app and for the addon. The addon is
// installed in Application Support (docs/plugin-architecture.md, phase 1c), so it finds the library through the app
// that loads it (@executable_path is the app's executable in a loaded bundle), not relative to itself. During
// development everything sits in one build folder, which the default @loader_path covers.
let appRPath: LinkerSetting = .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])
let addonRPath: LinkerSetting = appRPath

let package = Package(
    name: "Nokcandu",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Nokcandu", targets: ["Nokcandu"]),
        .executable(name: "nokcandu-settings", targets: ["NokcanduSettings"]),
        // Streams, loaded only when it's installed and on: build-app.sh wraps this library as Streams.nokaddon in
        // the separate download Nokcandu-Streams-<version>.zip. See docs/plugin-architecture.md.
        .library(name: "NokcanduStreams", type: .dynamic, targets: ["NokcanduStreams"]),
    ],
    // NokcanduPadEngine, NokcanduCore and NokcanduAddonKit: one shared dynamic library (see its Package.swift).
    dependencies: [.package(path: "Packages/NokcanduShared")],
    targets: [
        // Streams: Mbed TLS 3.6.2 (Apache-2.0), Opus 1.5.2 (BSD-3-Clause) and VoidLink's Moonlight core (GPL-3.0).
        .target(name: "NokcanduMbedTLS", path: "Sources/NokcanduMbedTLS", exclude: ["LICENSE"],
                cSettings: [.headerSearchPath("library"), .unsafeFlags(["-w"])]),
        .target(name: "NokcanduOpus", path: "Sources/NokcanduOpus", exclude: ["COPYING", "AUTHORS"],
                cSettings: [.headerSearchPath("celt"), .headerSearchPath("silk"), .headerSearchPath("silk/float"),
                            .headerSearchPath("src"), .headerSearchPath("include"),
                            .define("OPUS_BUILD"), .define("USE_ALLOCA"), .define("HAVE_LRINT"), .define("HAVE_LRINTF"),
                            .define("ENABLE_HARDENING"), .unsafeFlags(["-w"])]),
        .target(name: "NokcanduStreamCore", dependencies: ["NokcanduMbedTLS", "NokcanduOpus"], path: "Sources/NokcanduStreamCore",
                exclude: ["moonlight/LICENSE.txt", "moonlight/README.md", "moonlight/enet/LICENSE", "moonlight/nanors"],
                cSettings: [.headerSearchPath("moonlight/src"), .headerSearchPath("moonlight/enet/include"),
                            .headerSearchPath("moonlight/nanors"), .headerSearchPath("moonlight/nanors/deps/obl"),
                            .headerSearchPath("moonlight/nanors/deps"), .headerSearchPath("../NokcanduMbedTLS/include"),
                            .define("USE_MBEDTLS"), .define("HAS_SOCKLEN_T"), .define("NDEBUG"),
                            .unsafeFlags(["-w"])],
                linkerSettings: [.linkedFramework("VideoToolbox"), .linkedFramework("CoreMedia"),
                                 .linkedFramework("AudioToolbox")]),
        // PlayStation Remote Play: chiaki-ng's library (AGPL-3.0 with an OpenSSL exception), nanopb, Jerasure and
        // GF-Complete, with Nokcandu's Mbed TLS and Opus; home network only (chiaki-ng's PSN code isn't built). See
        // Sources/NokcanduRemotePlay/NOKCANDU-CHANGES.md.
        .target(name: "NokcanduRemotePlay", dependencies: ["NokcanduMbedTLS", "NokcanduOpus"],
                path: "Sources/NokcanduRemotePlay",
                exclude: ["NOKCANDU-CHANGES.md", "licenses", "chiaki/proto/takion.proto"],
                cSettings: [.headerSearchPath("chiaki/include"), .headerSearchPath("chiaki/src"), .headerSearchPath("chiaki/proto"),
                            .headerSearchPath("nanopb"), .headerSearchPath("jerasure/include"), .headerSearchPath("gf-complete/include"),
                            .headerSearchPath("nk"), .headerSearchPath("../NokcanduMbedTLS/include"),
                            .define("PB_C99_STATIC_ASSERT"), .define("CHIAKI_LIB_ENABLE_MBEDTLS"), .unsafeFlags(["-w"])],
                linkerSettings: [.linkedFramework("CoreServices")]),
        .target(name: "NokcanduStreams", dependencies: [shared, "NokcanduStreamCore", "NokcanduRemotePlay"],
                path: "Sources/NokcanduStreams", linkerSettings: [addonRPath]),
        .executableTarget(name: "Nokcandu", dependencies: [shared], path: "Sources/Nokcandu", linkerSettings: [appRPath]),
        // Self-contained (see NokcanduCoreStatic): the updater copies it out of the app and runs it from there.
        .executableTarget(name: "NokcanduSettings", dependencies: [.product(name: "NokcanduCoreStatic", package: "NokcanduShared")],
                          path: "Sources/NokcanduSettings"),
        .testTarget(name: "NokcanduCoreTests", dependencies: [shared, "NokcanduStreams", "NokcanduStreamCore", "NokcanduRemotePlay"], path: "Tests/NokcanduCoreTests"),
    ]
)
