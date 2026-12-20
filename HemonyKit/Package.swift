// swift-tools-version: 6.0
// HemonyKit: everything Hemony does that is not drawing or playing sound —
// talking to Jellyfin and ListenBrainz, the library's index, the radio, the
// mixes on Home. Foundation only, so it builds and is tested on Linux
// (dev/kit-test.sh, against a real Jellyfin in Docker) as well as in the app.
import PackageDescription

let package = Package(
    name: "HemonyKit",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "HemonyKit", targets: ["HemonyKit"]),
    ],
    targets: [
        .target(name: "HemonyKit"),
        .testTarget(name: "HemonyKitTests", dependencies: ["HemonyKit"]),
    ]
)
