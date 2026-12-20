// swift-tools-version: 6.2
// Hemony for Linux: GTK 4 and libadwaita for the windows, GStreamer for the
// sound, and under them the same Swift as the iPhone's app. One codebase
// wherever it is not the screen: HemonyKit
// whole, and `shared` below, the app's own stores (the library, the radio,
// the mixes, the history, the settings, the songs kept on the machine)
// compiled from Hemony/ as they are.
// Only what draws or plays is written twice, each platform's own way
// (SwiftUI and AVFoundation there, GTK and GStreamer in Linux/App).
//
// The iPhone's app is not built from this file: project.yml is (XcodeGen).
//   dev/linux-build.sh   builds it in Docker;  docs/LINUX.md has the rest.
import PackageDescription

/// The files of Hemony/ that Linux compiles too. One that gains an
/// `import SwiftUI` or `UIKit` leaves this list, or loses the import.
let shared = [
    "Hemony/App/Accounts.swift",
    "Hemony/App/AppSettings.swift",
    "Hemony/App/PanelState.swift",
    "Hemony/App/ServerWords.swift",
    "Hemony/App/Stats.swift",
    "Hemony/App/Support.swift",
    "Hemony/Components/AccentTokens.swift",
    "Hemony/Components/ArtMeasures.swift",
    "Hemony/Components/DesktopMeasures.swift",
    "Hemony/Components/RelativeDay.swift",
    "Hemony/Components/Tokens.swift",
    "Hemony/Home/HomeShelves.swift",
    "Hemony/Home/MixStore.swift",
    "Hemony/Library/LibraryIndex.swift",
    "Hemony/Library/LibraryStore.swift",
    "Hemony/Library/ShareAndCover.swift",
    "Hemony/Library/ShareLinks.swift",
    "Hemony/Library/TrackPicks.swift",
    "Hemony/Library/YourYearLoader.swift",
    "Hemony/NowPlaying/LyricsFinder.swift",
    "Hemony/NowPlaying/TurntableMeasures.swift",
    "Hemony/NowPlaying/UpNextList.swift",
    "Hemony/Offline/OfflineDisk.swift",
    "Hemony/Offline/OfflineStore.swift",
    "Hemony/Offline/OfflineText.swift",
    "Hemony/Player/HandoffStore.swift",
    "Hemony/Player/HistoryStore.swift",
    "Hemony/Player/NotCountedStore.swift",
    "Hemony/Player/PlayOn.swift",
    "Hemony/Player/PlayQueue.swift",
    "Hemony/Player/RemoteControl.swift",
    "Hemony/Player/UPnPPlay.swift",
    "Hemony/Radio/RadioController.swift",
]

let package = Package(
    name: "Hemony",
    dependencies: [.package(path: "HemonyKit")],
    targets: [
        .systemLibrary(name: "CAdw", path: "Linux/CAdw", pkgConfig: "libadwaita-1",
                       providers: [.apt(["libadwaita-1-dev"])]),
        .systemLibrary(name: "CGst", path: "Linux/CGst", pkgConfig: "gstreamer-1.0",
                       providers: [.apt(["libgstreamer1.0-dev"])]),
        .systemLibrary(name: "CSecret", path: "Linux/CSecret", pkgConfig: "libsecret-1",
                       providers: [.apt(["libsecret-1-dev"])]),
        .systemLibrary(name: "CSoup", path: "Linux/CSoup", pkgConfig: "libsoup-3.0",
                       providers: [.apt(["libsoup-3.0-dev"])]),
        .target(name: "CGlue", dependencies: ["CAdw", "CGst", "CSecret", "CSoup"], path: "Linux/CGlue"),
        .executableTarget(
            name: "Hemony",
            dependencies: ["HemonyKit", "CAdw", "CGst", "CGlue"],
            path: ".",
            sources: shared + ["Linux/App"],
            // As project.yml has it for the iPhone, so the shared files mean
            // the same on both: Swift 5 mode, the main actor by default.
            swiftSettings: [
                .swiftLanguageMode(.v5),
                .defaultIsolation(MainActor.self),
                .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
                .enableUpcomingFeature("InferIsolatedConformances"),
                .enableUpcomingFeature("InferSendableFromCaptures"),
                .enableUpcomingFeature("DisableOutwardActorInference"),
                .enableUpcomingFeature("GlobalActorIsolatedTypesUsability"),
            ]
        ),
    ]
)
