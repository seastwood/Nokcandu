// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Nokcandu",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Nokcandu", targets: ["Nokcandu"]),
        .executable(name: "nokcandu-settings", targets: ["NokcanduSettings"]),
        .executable(name: "nokcandu-screen-size", targets: ["NokcanduScreenSize"]),
        .library(name: "NokcanduCore", targets: ["NokcanduCore"]),
    ],
    targets: [
        .target(name: "NokcanduPadEngine", path: "Sources/NokcanduPadEngine"),
        .target(name: "NokcanduCore", dependencies: ["NokcanduPadEngine", "NokcanduStreamCore"], path: "Sources/NokcanduCore"),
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
        // Remote Play over the internet (PSN): curl 8.11.1-DEV (curl licence) with WebSockets and Nokcandu's Mbed TLS,
        // json-c 0.17 (MIT) and miniupnpc 2.2.8 (BSD-3-Clause), as chiaki-ng's PSN code uses them. See each folder's NOKCANDU-CHANGES.md.
        .target(name: "NokcanduCurl", dependencies: ["NokcanduMbedTLS"], path: "Sources/NokcanduCurl", exclude: ["COPYING", "NOKCANDU-CHANGES.md"],
                cSettings: [.headerSearchPath("lib"), .headerSearchPath("../NokcanduMbedTLS/include"),
                            .define("HAVE_CONFIG_H"), .define("BUILDING_LIBCURL"), .define("CURL_STATICLIB"), .unsafeFlags(["-w"])],
                linkerSettings: [.linkedFramework("Security"), .linkedFramework("SystemConfiguration"), .linkedFramework("CoreFoundation")]),
        .target(name: "NokcanduJSONC", path: "Sources/NokcanduJSONC", exclude: ["COPYING", "NOKCANDU-CHANGES.md"],
                cSettings: [.headerSearchPath("include/json-c"), .unsafeFlags(["-w"])]),
        .target(name: "NokcanduMiniUPnPc", path: "Sources/NokcanduMiniUPnPc", exclude: ["LICENSE", "NOKCANDU-CHANGES.md"],
                cSettings: [.headerSearchPath("include/miniupnpc"), .define("MINIUPNP_STATICLIB"), .define("_DARWIN_C_SOURCE"),
                            .unsafeFlags(["-w", "-UDEBUG"])]),     // SwiftPM's debug builds define DEBUG, which makes miniupnpc print its traffic
        // PlayStation Remote Play: chiaki-ng's library (AGPL-3.0 with an OpenSSL exception), nanopb, Jerasure and
        // GF-Complete, with Nokcandu's Mbed TLS and Opus. See Sources/NokcanduRemotePlay/NOKCANDU-CHANGES.md.
        .target(name: "NokcanduRemotePlay", dependencies: ["NokcanduMbedTLS", "NokcanduOpus", "NokcanduCurl", "NokcanduJSONC", "NokcanduMiniUPnPc"],
                path: "Sources/NokcanduRemotePlay",
                exclude: ["NOKCANDU-CHANGES.md", "licenses", "chiaki/proto/takion.proto"],
                cSettings: [.headerSearchPath("chiaki/include"), .headerSearchPath("chiaki/src"), .headerSearchPath("chiaki/proto"),
                            .headerSearchPath("nanopb"), .headerSearchPath("jerasure/include"), .headerSearchPath("gf-complete/include"),
                            .headerSearchPath("nk"), .headerSearchPath("../NokcanduMbedTLS/include"),
                            .headerSearchPath("../NokcanduCurl/include"), .headerSearchPath("../NokcanduJSONC/include"),
                            .headerSearchPath("../NokcanduMiniUPnPc/include"),
                            .define("PB_C99_STATIC_ASSERT"), .define("CHIAKI_LIB_ENABLE_MBEDTLS"), .define("CURL_STATICLIB"), .unsafeFlags(["-w"])],
                linkerSettings: [.linkedFramework("CoreServices")]),
        .executableTarget(name: "Nokcandu", dependencies: ["NokcanduCore", "NokcanduPadEngine", "NokcanduStreamCore", "NokcanduRemotePlay"], path: "Sources/Nokcandu"),
        .executableTarget(name: "NokcanduSettings", dependencies: ["NokcanduCore"], path: "Sources/NokcanduSettings"),
        .executableTarget(name: "NokcanduScreenSize", path: "Sources/NokcanduScreenSize"),
        .testTarget(name: "NokcanduCoreTests", dependencies: ["NokcanduCore", "NokcanduPadEngine", "NokcanduStreamCore", "NokcanduRemotePlay"], path: "Tests/NokcanduCoreTests"),
    ]
)
