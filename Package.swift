// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "NextMeeting",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "NextMeeting",
            path: "Sources/NextMeeting"
        )
    ]
)
