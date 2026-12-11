// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LookCraftLinux",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "lookcraft", targets: ["LookCraftLinux"])
    ],
    targets: [
        .systemLibrary(
            name: "CGTK4",
            path: "Sources/CGTK4",
            pkgConfig: "gtk4",
            providers: [.apt(["libgtk-4-dev"])]
        ),
        .systemLibrary(
            name: "CGtkLayerShell",
            path: "Sources/CGtkLayerShell",
            pkgConfig: "gtk4-layer-shell-0",
            providers: [.apt(["libgtk4-layer-shell-dev"])]
        ),
        .systemLibrary(
            name: "CX11",
            path: "Sources/CX11",
            pkgConfig: "x11 xscrnsaver",
            providers: [.apt(["libx11-dev", "libxss-dev"])]
        ),
        .target(
            name: "CLookCraftCore",
            path: "Sources/CLookCraftCore",
            publicHeadersPath: "include"
        ),
        .executableTarget(
            name: "LookCraftLinux",
            dependencies: [
                "CGTK4",
                "CGtkLayerShell",
                "CX11",
                "CLookCraftCore",
            ],
            path: "Sources/LookCraftLinux",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .unsafeFlags([
                    "-L../core/target/release",
                    "-llookcraft_core",
                    "-lm",
                    "-ldl",
                    "-lpthread",
                ])
            ]
        ),
    ]
)
