import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// Core image, multi-page TIFF/Fax, rotation, printing, and file-management engine.
public enum ImageEngine {

    /// Scans the parent folder of `url` (or `url` itself if it's a directory) and returns
    /// the folder URL, naturally sorted subfolders, naturally sorted supported image URLs, and selected index.
    public static func scanFolder(for url: URL) -> (folder: URL, subfolders: [URL], files: [URL], selectedIndex: Int) {
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
        guard exists else { return (url.deletingLastPathComponent(), [], [], 0) }

        let folderURL = isDir.boolValue ? url : url.deletingLastPathComponent()
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: folderURL,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .isPackageKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        var subfolders: [URL] = []
        var images: [URL] = []
        for item in contents {
            let values = try? item.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            if values?.isDirectory == true && values?.isPackage != true {
                subfolders.append(item)
            } else if SupportedImageFormat.isSupported(url: item) {
                images.append(item)
            }
        }

        subfolders.sort { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        images.sort { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }

        if isDir.boolValue {
            return (folderURL, subfolders, images, 0)
        }

        let targetPath = url.standardizedFileURL.path
        let idx = images.firstIndex { $0.standardizedFileURL.path == targetPath } ?? 0
        return (folderURL, subfolders, images, idx)
    }

    /// Loads a specific page from an image or multi-page TIFF/Fax file, applying EXIF orientation.
    public static func loadPage(
        from url: URL,
        pageIndex: Int = 0
    ) throws -> (image: NSImage, metadata: ImageMetadata, gifFrames: [(image: NSImage, delay: TimeInterval)]?) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            throw ViewerError.cannotReadImage(url)
        }

        let pageCount = max(1, CGImageSourceGetCount(source))
        let clampedPage = min(max(0, pageIndex), pageCount - 1)

        let sourceType = CGImageSourceGetType(source) as String?
        let isGIF = (sourceType == UTType.gif.identifier) && pageCount > 1

        let options: [CFString: Any] = [
            kCGImageSourceShouldCache: true,
            kCGImageSourceShouldAllowFloat: true
        ]

        guard let cgImage = CGImageSourceCreateImageAtIndex(source, clampedPage, options as CFDictionary) else {
            throw ViewerError.cannotReadImage(url)
        }

        let props = (CGImageSourceCopyPropertiesAtIndex(source, clampedPage, nil) as? [CFString: Any]) ?? [:]
        let orientationRaw = (props[kCGImagePropertyOrientation] as? UInt32) ?? 1
        let orientedCG = applyEXIFOrientation(cgImage, orientation: orientationRaw)

        let pixelW = orientedCG.width
        let pixelH = orientedCG.height
        let nsImage = NSImage(cgImage: orientedCG, size: NSSize(width: pixelW, height: pixelH))

        // Animated GIF frames
        var gifFrames: [(image: NSImage, delay: TimeInterval)]? = nil
        if isGIF {
            var frames: [(NSImage, TimeInterval)] = []
            for i in 0..<pageCount {
                if let frameCG = CGImageSourceCreateImageAtIndex(source, i, options as CFDictionary) {
                    let frameProps = (CGImageSourceCopyPropertiesAtIndex(source, i, nil) as? [CFString: Any]) ?? [:]
                    let gifDict = frameProps[kCGImagePropertyGIFDictionary] as? [CFString: Any]
                    let unclamped = gifDict?[kCGImagePropertyGIFUnclampedDelayTime] as? Double
                    let clamped = gifDict?[kCGImagePropertyGIFDelayTime] as? Double
                    let delay = max(0.02, unclamped ?? clamped ?? 0.1)
                    let frameImg = NSImage(cgImage: frameCG, size: NSSize(width: frameCG.width, height: frameCG.height))
                    frames.append((frameImg, delay))
                }
            }
            if !frames.isEmpty {
                gifFrames = frames
            }
        }

        let metadata = extractMetadata(url: url, source: source, props: props, pixelWidth: pixelW, pixelHeight: pixelH, pageCount: pageCount, isAnimatedGIF: isGIF)
        return (nsImage, metadata, gifFrames)
    }

    /// Loads a fast, EXIF-oriented thumbnail using embedded thumbnails when available
    /// (matching PhotoViewer.dll's `UseEmbeddedThumbnails` behavior).
    public static func loadThumbnail(from url: URL, maxPixelSize: Int = 160) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageIfAbsent: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let cgThumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return NSImage(cgImage: cgThumb, size: NSSize(width: cgThumb.width, height: cgThumb.height))
    }

    private static func extractMetadata(
        url: URL,
        source: CGImageSource,
        props: [CFString: Any],
        pixelWidth: Int,
        pixelHeight: Int,
        pageCount: Int,
        isAnimatedGIF: Bool
    ) -> ImageMetadata {
        let attrs = (try? FileManager.default.attributesOfItem(atPath: url.path)) ?? [:]
        let fileSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        let isWritable = FileManager.default.isWritableFile(atPath: url.path)

        let dpiW = props[kCGImagePropertyDPIWidth] as? Double
        let dpiH = props[kCGImagePropertyDPIHeight] as? Double
        let colorModel = (props[kCGImagePropertyColorModel] as? String) ?? "RGB"
        let bitDepth = props[kCGImagePropertyDepth] as? Int

        let uti = CGImageSourceGetType(source) as String?
        let formatName: String
        if let uti, let utType = UTType(uti), let desc = utType.localizedDescription {
            formatName = desc
        } else {
            formatName = url.pathExtension.uppercased()
        }

        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        let gps = props[kCGImagePropertyGPSDictionary] as? [CFString: Any]
        let colorProfileName = props[kCGImagePropertyProfileName] as? String

        var gpsLat: Double? = nil
        var gpsLon: Double? = nil
        if let rawLat = gps?[kCGImagePropertyGPSLatitude] as? Double,
           let rawLon = gps?[kCGImagePropertyGPSLongitude] as? Double {
            let latRef = (gps?[kCGImagePropertyGPSLatitudeRef] as? String)?.uppercased() ?? "N"
            let lonRef = (gps?[kCGImagePropertyGPSLongitudeRef] as? String)?.uppercased() ?? "E"
            gpsLat = (latRef == "S") ? -abs(rawLat) : abs(rawLat)
            gpsLon = (lonRef == "W") ? -abs(rawLon) : abs(rawLon)
        }

        let compression = describeCompression(uti: uti, tiff: tiff)
        let rawDataFormat = "\(colorModel)\(bitDepth.map { " \($0)-bit" } ?? "")"

        let make = tiff?[kCGImagePropertyTIFFMake] as? String
        let model = tiff?[kCGImagePropertyTIFFModel] as? String
        let camera = [make, model].compactMap { $0?.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")

        let dateTaken = (exif?[kCGImagePropertyExifDateTimeOriginal] as? String)
            ?? (tiff?[kCGImagePropertyTIFFDateTime] as? String)

        var exposureParts: [String] = []
        if let fNumber = exif?[kCGImagePropertyExifFNumber] as? Double {
            exposureParts.append(String(format: "f/%.1f", fNumber))
        }
        if let expTime = exif?[kCGImagePropertyExifExposureTime] as? Double, expTime > 0 {
            if expTime < 1.0 {
                exposureParts.append("1/\(Int((1.0 / expTime).rounded()))s")
            } else {
                exposureParts.append(String(format: "%.1fs", expTime))
            }
        }
        if let isoArray = exif?[kCGImagePropertyExifISOSpeedRatings] as? [Int], let iso = isoArray.first {
            exposureParts.append("ISO \(iso)")
        }

        return ImageMetadata(
            fileName: url.lastPathComponent,
            fileURL: url,
            fileSizeBytes: fileSize,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            dpiWidth: dpiW,
            dpiHeight: dpiH,
            colorModel: colorModel,
            bitDepth: bitDepth,
            pageCount: pageCount,
            isAnimatedGIF: isAnimatedGIF,
            formatName: formatName,
            compression: compression,
            rawDataFormat: rawDataFormat,
            colorProfileName: colorProfileName,
            exifCamera: camera.isEmpty ? nil : camera,
            exifDateTaken: dateTaken,
            exifExposure: exposureParts.isEmpty ? nil : exposureParts.joined(separator: " • "),
            gpsLatitude: gpsLat,
            gpsLongitude: gpsLon,
            isReadOnly: !isWritable
        )
    }

    /// Rotates the image on disk by 90° clockwise or counterclockwise.
    /// Uses lossless EXIF orientation update for JPEG, and pixel rotation for other formats
    /// (preserving all pages in multi-page TIFFs).
    public static func rotateOnDisk(url: URL, pageIndex: Int, clockwise: Bool) throws {
        guard FileManager.default.isWritableFile(atPath: url.path) else {
            throw ViewerError.readOnlyFile(url)
        }

        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let uti = CGImageSourceGetType(source) else {
            throw ViewerError.cannotReadImage(url)
        }

        let count = max(1, CGImageSourceGetCount(source))
        let targetPage = min(max(0, pageIndex), count - 1)

        // Lossless EXIF orientation rotation for single-page JPEG
        if uti == UTType.jpeg.identifier as CFString, count == 1 {
            let props = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
            let currentOrientation = (props[kCGImagePropertyOrientation] as? UInt32) ?? 1
            let nextOrientation = rotatedEXIFOrientation(currentOrientation, clockwise: clockwise)

            let tempURL = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).tmp.jpg")
            guard let dest = CGImageDestinationCreateWithURL(tempURL as CFURL, uti, 1, nil) else {
                throw ViewerError.rotationFailed("Could not create destination.")
            }

            let metaOptions: [CFString: Any] = [
                kCGImageDestinationOrientation: nextOrientation
            ]

            var copyError: Unmanaged<CFError>?
            let ok = CGImageDestinationCopyImageSource(dest, source, metaOptions as CFDictionary, &copyError)
            if ok {
                _ = try FileManager.default.replaceItemAt(url, withItemAt: tempURL)
                return
            } else {
                try? FileManager.default.removeItem(at: tempURL)
                // Fall through to pixel rotation if lossless copy fails
            }
        }

        // Pixel rotation (works for PNG, BMP, TIFF, multi-page TIFF, HEIC, etc.)
        let destType: CFString = (uti == (UTType.gif.identifier as CFString) || url.pathExtension.lowercased() == "fax")
            ? (UTType.tiff.identifier as CFString)
            : uti

        let tempURL = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).tmp")
        guard let dest = CGImageDestinationCreateWithURL(tempURL as CFURL, destType, count, nil) else {
            throw ViewerError.rotationFailed("Unsupported output format.")
        }

        for i in 0..<count {
            let pageProps = (CGImageSourceCopyPropertiesAtIndex(source, i, nil) as? [CFString: Any]) ?? [:]
            guard let cgImg = CGImageSourceCreateImageAtIndex(source, i, nil) else {
                try? FileManager.default.removeItem(at: tempURL)
                throw ViewerError.rotationFailed("Could not decode page \(i + 1).")
            }

            if i == targetPage {
                let orientationRaw = (pageProps[kCGImagePropertyOrientation] as? UInt32) ?? 1
                let normalized = applyEXIFOrientation(cgImg, orientation: orientationRaw)
                guard let rotated = rotateCGImage90(normalized, clockwise: clockwise) else {
                    try? FileManager.default.removeItem(at: tempURL)
                    throw ViewerError.rotationFailed("CoreGraphics rotation failed.")
                }
                var updatedProps = pageProps
                updatedProps[kCGImagePropertyOrientation] = 1
                CGImageDestinationAddImage(dest, rotated, updatedProps as CFDictionary)
            } else {
                CGImageDestinationAddImage(dest, cgImg, pageProps as CFDictionary)
            }
        }

        guard CGImageDestinationFinalize(dest) else {
            try? FileManager.default.removeItem(at: tempURL)
            throw ViewerError.rotationFailed("Failed to write rotated file.")
        }

        _ = try FileManager.default.replaceItemAt(url, withItemAt: tempURL)
    }

    private static func rotatedEXIFOrientation(_ current: UInt32, clockwise: Bool) -> UInt32 {
        // Standard 1, 6 (90 CW), 3 (180), 8 (270 CW) cycle
        let cwCycle: [UInt32] = [1, 6, 3, 8]
        if let idx = cwCycle.firstIndex(of: current) {
            let nextIdx = clockwise ? (idx + 1) % 4 : (idx + 3) % 4
            return cwCycle[nextIdx]
        }
        return clockwise ? 6 : 8
    }

    /// Applies EXIF orientation (1..8) to a CGImage so pixel data is upright.
    public static func applyEXIFOrientation(_ image: CGImage, orientation: UInt32) -> CGImage {
        if orientation <= 1 { return image }

        let w = image.width
        let h = image.height
        var transform = CGAffineTransform.identity
        var targetW = w
        var targetH = h

        switch orientation {
        case 2: // Flip horizontal
            transform = CGAffineTransform(translationX: CGFloat(w), y: 0).scaledBy(x: -1, y: 1)
        case 3: // Rotate 180
            transform = CGAffineTransform(translationX: CGFloat(w), y: CGFloat(h)).rotated(by: .pi)
        case 4: // Flip vertical
            transform = CGAffineTransform(translationX: 0, y: CGFloat(h)).scaledBy(x: 1, y: -1)
        case 5: // Transpose
            targetW = h; targetH = w
            transform = CGAffineTransform(translationX: CGFloat(h), y: 0).rotated(by: .pi / 2).scaledBy(x: 1, y: -1)
        case 6: // Rotate 90 CW (in CG bottom-left coords this is -pi/2)
            targetW = h; targetH = w
            transform = CGAffineTransform(translationX: 0, y: CGFloat(w)).rotated(by: -.pi / 2)
        case 7: // Transverse
            targetW = h; targetH = w
            transform = CGAffineTransform(translationX: 0, y: CGFloat(w)).rotated(by: -.pi / 2).scaledBy(x: 1, y: -1)
        case 8: // Rotate 270 CW (90 CCW)
            targetW = h; targetH = w
            transform = CGAffineTransform(translationX: CGFloat(h), y: 0).rotated(by: .pi / 2)
        default:
            return image
        }

        let colorSpace = image.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: targetW,
            height: targetH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return image
        }

        ctx.concatenate(transform)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage() ?? image
    }

    /// Rotates a CGImage by 90 degrees clockwise or counterclockwise.
    public static func rotateCGImage90(_ image: CGImage, clockwise: Bool) -> CGImage? {
        let w = image.width
        let h = image.height
        let newW = h
        let newH = w

        let colorSpace = image.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: newW,
            height: newH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        if clockwise {
            ctx.translateBy(x: 0, y: CGFloat(newH))
            ctx.rotate(by: -.pi / 2)
        } else {
            ctx.translateBy(x: CGFloat(newW), y: 0)
            ctx.rotate(by: .pi / 2)
        }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    // MARK: - Annotation Sidecar & Burning

    public static func annotationSidecarURL(for imageURL: URL) -> URL {
        imageURL.appendingPathExtension("annotations.json")
    }

    public static func loadAnnotations(for imageURL: URL) -> [AnnotationItem] {
        let sidecar = annotationSidecarURL(for: imageURL)
        guard let data = try? Data(contentsOf: sidecar),
              let items = try? JSONDecoder().decode([AnnotationItem].self, from: data) else {
            return []
        }
        return items
    }

    public static func saveAnnotations(_ items: [AnnotationItem], for imageURL: URL) throws {
        let sidecar = annotationSidecarURL(for: imageURL)
        if items.isEmpty {
            if FileManager.default.fileExists(atPath: sidecar.path) {
                try FileManager.default.removeItem(at: sidecar)
            }
            return
        }
        let data = try JSONEncoder().encode(items)
        try data.write(to: sidecar, options: .atomic)
    }

    /// Renders an NSImage with its page annotations burned in, for export or printing.
    public static func renderAnnotatedImage(baseImage: NSImage, annotations: [AnnotationItem]) -> NSImage {
        let size = baseImage.size
        guard size.width > 0, size.height > 0 else { return baseImage }

        let result = NSImage(size: size)
        result.lockFocus()
        baseImage.draw(in: NSRect(origin: .zero, size: size))

        if let ctx = NSGraphicsContext.current?.cgContext {
            // Flip to top-left origin to match normalized annotation coordinates
            ctx.saveGState()
            ctx.translateBy(x: 0, y: size.height)
            ctx.scaleBy(x: 1, y: -1)

            for item in annotations {
                drawAnnotation(item, in: ctx, size: size)
            }
            ctx.restoreGState()
        }

        result.unlockFocus()
        return result
    }

    private static func drawAnnotation(_ item: AnnotationItem, in ctx: CGContext, size: CGSize) {
        let scaleFactor = max(1.0, min(size.width, size.height) / 800.0)
        let strokeW = item.lineWidth * scaleFactor

        ctx.saveGState()
        switch item.kind {
        case .freehand, .highlighter:
            guard item.points.count >= 2 else { break }
            ctx.setStrokeColor(item.color.nsColor.cgColor)
            ctx.setLineWidth(item.kind == .highlighter ? strokeW * 4.0 : strokeW)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.beginPath()
            let first = item.points[0].toCGPoint(in: size)
            ctx.move(to: first)
            for p in item.points.dropFirst() {
                ctx.addLine(to: p.toCGPoint(in: size))
            }
            ctx.strokePath()

        case .line:
            guard item.points.count >= 2 else { break }
            ctx.setStrokeColor(item.color.nsColor.cgColor)
            ctx.setLineWidth(strokeW)
            ctx.setLineCap(.round)
            ctx.beginPath()
            ctx.move(to: item.points[0].toCGPoint(in: size))
            ctx.addLine(to: item.points[1].toCGPoint(in: size))
            ctx.strokePath()

        case .rectangle:
            let norm = item.normalizedBounds
            let rect = CGRect(
                x: norm.origin.x * size.width,
                y: norm.origin.y * size.height,
                width: norm.width * size.width,
                height: norm.height * size.height
            )
            ctx.setStrokeColor(item.color.nsColor.cgColor)
            ctx.setLineWidth(strokeW)
            ctx.stroke(rect)

        case .redaction:
            let norm = item.normalizedBounds
            let rect = CGRect(
                x: norm.origin.x * size.width,
                y: norm.origin.y * size.height,
                width: norm.width * size.width,
                height: norm.height * size.height
            )
            ctx.setFillColor(item.color.nsColor.cgColor)
            ctx.fill(rect)

        case .text, .stickyNote:
            guard let pt = item.points.first?.toCGPoint(in: size) else { break }
            let fontSize = 18.0 * scaleFactor
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: fontSize, weight: .medium),
                .foregroundColor: item.kind == .stickyNote ? NSColor.black : item.color.nsColor
            ]
            let nsStr = item.text as NSString
            let textSize = nsStr.size(withAttributes: attrs)
            let padding = 8.0 * scaleFactor
            let boxRect = CGRect(
                x: pt.x,
                y: pt.y,
                width: max(80 * scaleFactor, textSize.width + padding * 2),
                height: textSize.height + padding * 2
            )
            if item.kind == .stickyNote {
                ctx.setFillColor(CodableColor.stickyYellow.nsColor.cgColor)
                ctx.fill(boxRect)
                ctx.setStrokeColor(NSColor(white: 0.55, alpha: 0.8).cgColor)
                ctx.setLineWidth(1.5 * scaleFactor)
                ctx.stroke(boxRect)
            }
            // Flip text back upright
            ctx.saveGState()
            ctx.translateBy(x: boxRect.origin.x + padding, y: boxRect.origin.y + padding + textSize.height)
            ctx.scaleBy(x: 1, y: -1)
            nsStr.draw(at: .zero, withAttributes: attrs)
            ctx.restoreGState()
        }
        ctx.restoreGState()
    }

    // MARK: - System Actions (Print, Wallpaper, Copy To, Edit, Trash)

    @MainActor
    public static func printImage(_ image: NSImage, title: String, printerName: String? = nil) {
        let imageView = NSImageView(frame: NSRect(origin: .zero, size: image.size))
        imageView.image = image
        imageView.imageScaling = .scaleProportionallyUpOrDown

        let printInfo = NSPrintInfo.shared.copy() as! NSPrintInfo
        printInfo.horizontalPagination = .fit
        printInfo.verticalPagination = .fit
        printInfo.isHorizontallyCentered = true
        printInfo.isVerticallyCentered = true

        var directPrinterFound = false
        if let printerName, !printerName.isEmpty, let printer = NSPrinter(name: printerName) {
            printInfo.printer = printer
            directPrinterFound = true
        }

        let op = NSPrintOperation(view: imageView, printInfo: printInfo)
        op.jobTitle = title
        op.showsPrintPanel = !directPrinterFound
        op.showsProgressPanel = true
        op.run()
    }

    private static func describeCompression(uti: String?, tiff: [CFString: Any]?) -> String? {
        if let tiffComp = tiff?[kCGImagePropertyTIFFCompression] as? Int {
            switch tiffComp {
            case 1: return "Uncompressed"
            case 2: return "CCITT 1D"
            case 3: return "CCITT Group 3 (Fax)"
            case 4: return "CCITT Group 4 (Fax)"
            case 5: return "LZW"
            case 6, 7: return "JPEG"
            case 8, 32946: return "Deflate (ZIP)"
            case 32773: return "PackBits"
            default: return "TIFF Compression (\(tiffComp))"
            }
        }
        guard let uti else { return nil }
        switch uti {
        case UTType.jpeg.identifier: return "JPEG (Lossy)"
        case UTType.png.identifier: return "Deflate (Lossless)"
        case UTType.gif.identifier: return "LZW"
        case UTType.bmp.identifier: return "Uncompressed / RLE"
        case UTType.heic.identifier, UTType.heif.identifier: return "HEVC"
        case UTType.webP.identifier: return "WebP"
        default: return nil
        }
    }

    @MainActor
    public static func printWithLayout(
        items: [(url: URL, image: NSImage)],
        template: PrintLayoutTemplate,
        copiesPerImage: Int,
        cropToFill: Bool,
        showFilenames: Bool,
        landscape: Bool,
        jobTitle: String
    ) {
        var expanded: [(name: String, image: NSImage)] = []
        let count = max(1, copiesPerImage)
        for item in items {
            for _ in 0..<count {
                expanded.append((item.url.lastPathComponent, item.image))
            }
        }
        guard !expanded.isEmpty else { return }

        let printInfo = NSPrintInfo.shared.copy() as! NSPrintInfo
        printInfo.orientation = landscape ? .landscape : .portrait
        printInfo.horizontalPagination = .fit
        printInfo.verticalPagination = .fit
        printInfo.isHorizontallyCentered = true
        printInfo.isVerticallyCentered = true

        let paperSize = printInfo.paperSize
        let margin: CGFloat = 28
        let printableRect = NSRect(
            x: 0,
            y: 0,
            width: max(200, paperSize.width - margin * 2),
            height: max(200, paperSize.height - margin * 2)
        )

        let view = PrintableLayoutView(
            items: expanded,
            template: template,
            cropToFill: cropToFill,
            showFilenames: showFilenames,
            pageSize: printableRect.size
        )

        let op = NSPrintOperation(view: view, printInfo: printInfo)
        op.jobTitle = jobTitle
        op.showsPrintPanel = true
        op.showsProgressPanel = true
        op.run()
    }

    @MainActor
    public static func copyToFolder(sourceURL: URL) {
        let panel = NSSavePanel()
        panel.title = "Copy Picture To..."
        panel.nameFieldStringValue = sourceURL.lastPathComponent
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let dest = panel.url {
            do {
                if FileManager.default.fileExists(atPath: dest.path) {
                    try FileManager.default.removeItem(at: dest)
                }
                try FileManager.default.copyItem(at: sourceURL, to: dest)
            } catch {
                let alert = NSAlert(error: error)
                alert.runModal()
            }
        }
    }

    @MainActor
    public static func exportAnnotatedImage(_ image: NSImage, suggestedName: String) {
        let panel = NSSavePanel()
        panel.title = "Save Annotated Image"
        panel.nameFieldStringValue = suggestedName
        panel.allowedContentTypes = [.tiff, .png, .jpeg]
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let dest = panel.url {
            guard let tiffData = image.tiffRepresentation,
                  let bitmap = NSBitmapImageRep(data: tiffData) else { return }
            let ext = dest.pathExtension.lowercased()
            let data: Data?
            if ext == "png" {
                data = bitmap.representation(using: .png, properties: [:])
            } else if ext == "jpg" || ext == "jpeg" {
                data = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.92])
            } else {
                data = bitmap.representation(using: .tiff, properties: [.compressionMethod: NSBitmapImageRep.TIFFCompression.lzw])
            }
            if let data {
                try? data.write(to: dest)
            }
        }
    }

    @MainActor
    public static func emailPicture(url: URL) {
        if let mailService = NSSharingService(named: .composeEmail), mailService.canPerform(withItems: [url]) {
            mailService.perform(withItems: [url])
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    @MainActor
    public static func openForEditing(url: URL) {
        // Open with default editor or Preview
        if let previewURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Preview") {
            let config = NSWorkspace.OpenConfiguration()
            NSWorkspace.shared.open([url], withApplicationAt: previewURL, configuration: config)
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    @MainActor
    public static func setAsDesktopBackground(url: URL) throws {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:])
    }

    public static func moveToTrash(url: URL) throws {
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
    }
}

/// Multi-page NSView renderer for Photo Printing Wizard layout templates.
final class PrintableLayoutView: NSView {
    private let items: [(name: String, image: NSImage)]
    private let template: PrintLayoutTemplate
    private let cropToFill: Bool
    private let showFilenames: Bool
    private let pageSize: NSSize
    private let totalPages: Int

    init(
        items: [(name: String, image: NSImage)],
        template: PrintLayoutTemplate,
        cropToFill: Bool,
        showFilenames: Bool,
        pageSize: NSSize
    ) {
        self.items = items
        self.template = template
        self.cropToFill = cropToFill
        self.showFilenames = showFilenames
        self.pageSize = pageSize
        let slots = max(1, template.slotsPerPage)
        self.totalPages = max(1, Int(ceil(Double(items.count) / Double(slots))))
        super.init(frame: NSRect(x: 0, y: 0, width: pageSize.width, height: pageSize.height * CGFloat(totalPages)))
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    override var isFlipped: Bool { true }

    override func knowsPageRange(_ range: NSRangePointer) -> Bool {
        range.pointee = NSRange(location: 1, length: totalPages)
        return true
    }

    override func rectForPage(_ page: Int) -> NSRect {
        let idx = max(0, page - 1)
        return NSRect(x: 0, y: CGFloat(idx) * pageSize.height, width: pageSize.width, height: pageSize.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        let slots = template.slotsPerPage
        let cols = template.columns
        let rows = template.rows
        let spacing: CGFloat = template == .contactSheet ? 8 : 12
        let labelHeight: CGFloat = showFilenames ? 14 : 0

        let cellW = (pageSize.width - spacing * CGFloat(cols - 1)) / CGFloat(cols)
        let cellH = (pageSize.height - spacing * CGFloat(rows - 1)) / CGFloat(rows)

        for pageIdx in 0..<totalPages {
            let pageOriginY = CGFloat(pageIdx) * pageSize.height
            let pageRect = NSRect(x: 0, y: pageOriginY, width: pageSize.width, height: pageSize.height)
            guard dirtyRect.intersects(pageRect) else { continue }

            let startItem = pageIdx * slots
            let endItem = min(items.count, startItem + slots)

            for i in startItem..<endItem {
                let slotIdx = i - startItem
                let row = slotIdx / cols
                let col = slotIdx % cols

                let cellX = CGFloat(col) * (cellW + spacing)
                let cellY = pageOriginY + CGFloat(row) * (cellH + spacing)
                let imageBox = NSRect(x: cellX, y: cellY, width: cellW, height: max(20, cellH - labelHeight))

                let entry = items[i]
                drawImage(entry.image, in: imageBox, cropToFill: cropToFill)

                if showFilenames {
                    let labelRect = NSRect(x: cellX, y: cellY + imageBox.height + 2, width: cellW, height: 12)
                    let style = NSMutableParagraphStyle()
                    style.alignment = .center
                    style.lineBreakMode = .byTruncatingMiddle
                    let attrs: [NSAttributedString.Key: Any] = [
                        .font: NSFont.systemFont(ofSize: 8.5),
                        .foregroundColor: NSColor.black,
                        .paragraphStyle: style
                    ]
                    (entry.name as NSString).draw(in: labelRect, withAttributes: attrs)
                }
            }
        }
    }

    private func drawImage(_ image: NSImage, in box: NSRect, cropToFill: Bool) {
        let imgSize = image.size
        guard imgSize.width > 0, imgSize.height > 0 else { return }

        let scaleX = box.width / imgSize.width
        let scaleY = box.height / imgSize.height
        let scale = cropToFill ? max(scaleX, scaleY) : min(scaleX, scaleY)

        let drawW = imgSize.width * scale
        let drawH = imgSize.height * scale
        let drawRect = NSRect(
            x: box.midX - drawW / 2,
            y: box.midY - drawH / 2,
            width: drawW,
            height: drawH
        )

        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: box).addClip()
        image.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0, respectFlipped: true, hints: nil)
        NSGraphicsContext.restoreGraphicsState()
    }
}
