// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "PortalCore", products: [.library(name: "PortalCore", targets: ["PortalCore"])], targets: [.target(name: "PortalCore", path: "Core"), .testTarget(name: "PortalCoreTests", dependencies: ["PortalCore"], path: "Tests")])
