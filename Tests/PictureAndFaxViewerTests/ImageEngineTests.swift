import XCTest
import AppKit
import ImageIO
import UniformTypeIdentifiers
@testable import PictureAndFaxViewer

final class ImageEngineTests: XCTestCase {

    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("PAFVTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testFolderScanAndNaturalSort() throws {
        let subA = tempDir.appendingPathComponent("Album10")
        let subB = tempDir.appendingPathComponent("Album2")
        try FileManager.default.createDirectory(at: subA, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: subB, withIntermediateDirectories: true)

        let names = ["img10.png", "img2.png", "img1.jpg", "notes.txt", "scan.tiff"]
        for name in names {
            let fileURL = tempDir.appendingPathComponent(name)
            try Data().write(to: fileURL)
        }

        let target = tempDir.appendingPathComponent("img2.png")
        let result = ImageEngine.scanFolder(for: target)

        XCTAssertEqual(result.subfolders.map { $0.lastPathComponent }, ["Album2", "Album10"])
        XCTAssertEqual(result.files.map { $0.lastPathComponent }, ["img1.jpg", "img2.png", "img10.png", "scan.tiff"])
        XCTAssertEqual(result.selectedIndex, 1)
    }

    func testMultiPageTIFFLoadAndRotate() throws {
        let tiffURL = tempDir.appendingPathComponent("fax.tiff")
        guard let dest = CGImageDestinationCreateWithURL(tiffURL as CFURL, UTType.tiff.identifier as CFString, 2, nil) else {
            XCTFail("Failed to create TIFF destination")
            return
        }

        let page1 = makeSolidCGImage(width: 100, height: 50)
        let page2 = makeSolidCGImage(width: 80, height: 120)
        CGImageDestinationAddImage(dest, page1, nil)
        CGImageDestinationAddImage(dest, page2, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))

        let loadedP1 = try ImageEngine.loadPage(from: tiffURL, pageIndex: 0)
        XCTAssertEqual(loadedP1.metadata.pageCount, 2)
        XCTAssertEqual(loadedP1.metadata.pixelWidth, 100)
        XCTAssertEqual(loadedP1.metadata.pixelHeight, 50)

        let loadedP2 = try ImageEngine.loadPage(from: tiffURL, pageIndex: 1)
        XCTAssertEqual(loadedP2.metadata.pixelWidth, 80)
        XCTAssertEqual(loadedP2.metadata.pixelHeight, 120)

        // Rotate page 0 clockwise (100x50 -> 50x100) while preserving page 1 (80x120)
        try ImageEngine.rotateOnDisk(url: tiffURL, pageIndex: 0, clockwise: true)

        let reloadedP1 = try ImageEngine.loadPage(from: tiffURL, pageIndex: 0)
        XCTAssertEqual(reloadedP1.metadata.pixelWidth, 50)
        XCTAssertEqual(reloadedP1.metadata.pixelHeight, 100)

        let reloadedP2 = try ImageEngine.loadPage(from: tiffURL, pageIndex: 1)
        XCTAssertEqual(reloadedP2.metadata.pixelWidth, 80)
        XCTAssertEqual(reloadedP2.metadata.pixelHeight, 120)
    }

    func testAnnotationPersistenceAndRender() throws {
        let pngURL = tempDir.appendingPathComponent("sample.png")
        let cg = makeSolidCGImage(width: 200, height: 150)
        guard let dest = CGImageDestinationCreateWithURL(pngURL as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            XCTFail("Failed to create PNG destination")
            return
        }
        CGImageDestinationAddImage(dest, cg, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))

        let item = AnnotationItem(
            pageIndex: 0,
            kind: .rectangle,
            points: [NormalizedPoint(x: 0.1, y: 0.1), NormalizedPoint(x: 0.6, y: 0.7)],
            color: .classicRed,
            lineWidth: 4.0
        )
        try ImageEngine.saveAnnotations([item], for: pngURL)

        let loaded = ImageEngine.loadAnnotations(for: pngURL)
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded.first?.kind, .rectangle)

        let loadedImg = try ImageEngine.loadPage(from: pngURL, pageIndex: 0)
        XCTAssertEqual(loadedImg.metadata.compression, "Deflate (Lossless)")
        XCTAssertNotNil(loadedImg.metadata.rawDataFormat)
        let rendered = ImageEngine.renderAnnotatedImage(baseImage: loadedImg.image, annotations: loaded)
        XCTAssertEqual(rendered.size.width, 200)
        XCTAssertEqual(rendered.size.height, 150)

        let thumb = ImageEngine.loadThumbnail(from: pngURL, maxPixelSize: 80)
        XCTAssertNotNil(thumb)
        XCTAssertLessThanOrEqual(max(thumb!.size.width, thumb!.size.height), 80)
    }

    func testLaunchCommandParsingForShimgvwExports() {
        XCTAssertEqual(
            LaunchCommand.parse(["ImageView_FullscreenW", "/tmp/photo.jpg"]),
            .open(URL(fileURLWithPath: "/tmp/photo.jpg"), slideshow: false)
        )
        XCTAssertEqual(
            LaunchCommand.parse(["--slideshow", "/tmp/photo.jpg"]),
            .open(URL(fileURLWithPath: "/tmp/photo.jpg"), slideshow: true)
        )
        XCTAssertEqual(
            LaunchCommand.parse(["ImageView_PrintToW", "/tmp/fax.tiff", "HP LaserJet"]),
            .printTo(URL(fileURLWithPath: "/tmp/fax.tiff"), printerName: "HP LaserJet")
        )
        XCTAssertEqual(
            LaunchCommand.parse(["--print-to", "/tmp/fax.tiff"]),
            .printTo(URL(fileURLWithPath: "/tmp/fax.tiff"), printerName: nil)
        )
    }

    func testGPSExtractionFromEXIF() throws {
        let jpgURL = tempDir.appendingPathComponent("geo.jpg")
        let cg = makeSolidCGImage(width: 120, height: 90)
        guard let dest = CGImageDestinationCreateWithURL(jpgURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            XCTFail("Failed to create JPEG destination")
            return
        }
        let gpsDict: [CFString: Any] = [
            kCGImagePropertyGPSLatitude: 41.0082,
            kCGImagePropertyGPSLatitudeRef: "N",
            kCGImagePropertyGPSLongitude: 28.9784,
            kCGImagePropertyGPSLongitudeRef: "E"
        ]
        let props: [CFString: Any] = [
            kCGImagePropertyGPSDictionary: gpsDict
        ]
        CGImageDestinationAddImage(dest, cg, props as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))

        let loaded = try ImageEngine.loadPage(from: jpgURL, pageIndex: 0)
        XCTAssertNotNil(loaded.metadata.gpsLatitude)
        XCTAssertNotNil(loaded.metadata.gpsLongitude)
        XCTAssertEqual(loaded.metadata.gpsLatitude!, 41.0082, accuracy: 0.001)
        XCTAssertEqual(loaded.metadata.gpsLongitude!, 28.9784, accuracy: 0.001)
    }

    private func makeSolidCGImage(width: Int, height: Int) -> CGImage {
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()!
    }
}
