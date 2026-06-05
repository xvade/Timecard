// swift-tools-version: 5.9
import PackageDescription

// TimecardKit holds all of the app's data model and business logic, kept
// separate from the SwiftUI layer so it can be unit-tested on its own (and
// reused by future targets such as a widget or watch app).
//
// macOS is listed as a supported platform purely so `swift test` can run the
// logic on the host machine without an iOS simulator. The app itself targets
// iOS 17.
let package = Package(
    name: "TimecardKit",
    platforms: [
        .iOS(.v17),
        .macOS(.v13),
    ],
    products: [
        .library(name: "TimecardKit", targets: ["TimecardKit"]),
    ],
    targets: [
        .target(name: "TimecardKit"),
        .testTarget(
            name: "TimecardKitTests",
            dependencies: ["TimecardKit"]
        ),
    ]
)
