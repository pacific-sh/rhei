// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Rhei",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .executable(name: "Rhei", targets: ["Rhei"]),
        // What the iOS app will reuse.
        .library(name: "RheiCore", targets: ["RheiNote", "RheiSync", "RheiGitHub"]),
    ],
    targets: [
        // Each module owns one thing and imports only the modules above it.

        // The note on a device: its text, every saved version, search over
        // them, and the folder they live in.
        .target(name: "RheiNote"),
        // Keeping the note the same on every device: the merge, the
        // checkpoint, the engine, and the contract a remote fulfils.
        .target(name: "RheiSync", dependencies: ["RheiNote"]),
        // GitHub as that remote: the REST client, the note in a repository,
        // signing in, and the token.
        .target(name: "RheiGitHub", dependencies: ["RheiSync"]),
        // The macOS app.
        .executableTarget(name: "Rhei", dependencies: ["RheiNote", "RheiSync", "RheiGitHub"]),

        .testTarget(name: "RheiNoteTests", dependencies: ["RheiNote"]),
        .testTarget(name: "RheiSyncTests", dependencies: ["RheiNote", "RheiSync"]),
        .testTarget(name: "RheiGitHubTests", dependencies: ["RheiSync", "RheiGitHub"]),
        .testTarget(name: "RheiTests", dependencies: ["Rhei", "RheiNote", "RheiSync", "RheiGitHub"]),
    ]
)
