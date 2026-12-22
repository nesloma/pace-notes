// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PaceNotesCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "PaceNotesCore", targets: ["PaceNotesCore"])],
    targets: [
        .target(name: "PaceNotesCore"),
        .testTarget(name: "PaceNotesCoreTests", dependencies: ["PaceNotesCore"]),
    ]
)
