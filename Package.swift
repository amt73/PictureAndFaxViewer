// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "PictureAndFaxViewer",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(
            name: "PictureAndFaxViewer",
            targets: ["PictureAndFaxViewer"]
        )
    ],
    targets: [
        .executableTarget(
            name: "PictureAndFaxViewer",
            path: "Sources/PictureAndFaxViewer"
        ),
        .testTarget(
            name: "PictureAndFaxViewerTests",
            dependencies: ["PictureAndFaxViewer"],
            path: "Tests/PictureAndFaxViewerTests"
        )
    ]
)
