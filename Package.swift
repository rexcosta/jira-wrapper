// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "jira-wrapper",
    platforms: [.macOS(.v14)],
    products: [.library(name: "JiraWrapper", targets: ["JiraWrapper"])],
    dependencies: [.package(url: "https://github.com/swiftlang/swift-subprocess.git", from: "1.0.3")],
    targets: [
        .target(name: "JiraWrapper", dependencies: [.product(name: "Subprocess", package: "swift-subprocess")]),
        .testTarget(name: "JiraWrapperTests", dependencies: ["JiraWrapper"], resources: [.copy("Fixtures")]),
    ]
)
