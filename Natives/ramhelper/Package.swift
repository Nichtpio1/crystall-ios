// swift-tools-version: 6.0
//
// CrystallAccount.framework: signs in to the user's Apple developer account (with SideStore's
// SideSign, https://github.com/SideStore/SideSign, AGPL-3.0) and turns on Apple's
// "Increased Memory Limit" capability for Crystall's App ID. Built by scripts/ram_helper.sh.
//
// SideSign and AnisetteKit are pinned to fixed commits in Package.resolved.

import PackageDescription

let package = Package(
    name: "CrystallAccount",
    platforms: [.iOS(.v15)],
    products: [
        .library(name: "CrystallAccount", type: .dynamic, targets: ["CrystallAccount"])
    ],
    dependencies: [
        .package(url: "https://github.com/SideStore/SideSign.git", revision: "752d1ef602aa792a432ffa1e71646dc1ecf7363c"),
        .package(url: "https://github.com/mahee96/AnisetteKit.git", branch: "main")
    ],
    targets: [
        .target(
            name: "CrystallAccount",
            dependencies: [
                .product(name: "SideSign", package: "SideSign"),
                .product(name: "AnisetteKit", package: "AnisetteKit")
            ],
            path: "Sources/CrystallAccount",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
