import Foundation
import CoreGraphics
import SwiftUI

/// Supported image and fax file extensions matching Windows Picture and Fax Viewer
/// plus modern macOS formats.
public enum SupportedImageFormat {
    public static let extensions: Set<String> = [
        "jpg", "jpeg", "jpe", "jfif",
        "png",
        "gif",
        "bmp", "dib",
        "tif", "tiff", "fax",
        "heic", "heif",
        "webp",
        "ico", "icns"
    ]

    public static func isSupported(url: URL) -> Bool {
        extensions.contains(url.pathExtension.lowercased())
    }
}

/// Zoom behavior for the image canvas.
public enum ZoomMode: Equatable {
    case bestFit
    case actualSize
    case custom(CGFloat)

    public var label: String {
        switch self {
        case .bestFit:
            return "Best Fit"
        case .actualSize:
            return "100%"
        case .custom(let scale):
            return "\(Int((scale * 100).rounded()))%"
        }
    }
}

/// Classic Windows Picture and Fax Viewer annotation tools for TIFF/Fax and images.
public enum AnnotationTool: String, CaseIterable, Identifiable {
    case select = "Select"
    case freehand = "Freehand"
    case highlighter = "Highlighter"
    case line = "Line"
    case rectangle = "Hollow Box"
    case redaction = "Redaction"
    case text = "Text"
    case stickyNote = "Sticky Note"

    public var id: String { rawValue }

    public var systemImage: String {
        switch self {
        case .select: return "cursorarrow"
        case .freehand: return "pencil.tip"
        case .highlighter: return "highlighter"
        case .line: return "line.diagonal"
        case .rectangle: return "rectangle"
        case .redaction: return "rectangle.fill"
        case .text: return "textformat"
        case .stickyNote: return "note.text"
        }
    }
}

/// Codable RGBA color representation for annotations.
public struct CodableColor: Codable, Equatable, Hashable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1.0) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public var swiftUIColor: Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }

    public var nsColor: NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    public static let classicYellowHighlight = CodableColor(red: 1.0, green: 0.92, blue: 0.15, alpha: 0.45)
    public static let classicRed = CodableColor(red: 0.85, green: 0.12, blue: 0.12, alpha: 1.0)
    public static let classicBlue = CodableColor(red: 0.08, green: 0.35, blue: 0.85, alpha: 1.0)
    public static let classicBlack = CodableColor(red: 0.05, green: 0.05, blue: 0.05, alpha: 1.0)
    public static let stickyYellow = CodableColor(red: 1.0, green: 0.96, blue: 0.62, alpha: 0.95)
}

/// Normalized 2D point in [0, 1] image-space coordinates.
public struct NormalizedPoint: Codable, Equatable, Hashable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public func toCGPoint(in size: CGSize) -> CGPoint {
        CGPoint(x: x * size.width, y: y * size.height)
    }
}

/// A single annotation overlay item bound to a specific page of an image/TIFF document.
public struct AnnotationItem: Identifiable, Codable, Equatable {
    public enum Kind: String, Codable {
        case freehand
        case highlighter
        case line
        case rectangle
        case redaction
        case text
        case stickyNote
    }

    public var id: UUID
    public var pageIndex: Int
    public var kind: Kind
    public var points: [NormalizedPoint]
    public var color: CodableColor
    public var lineWidth: Double
    public var text: String

    public init(
        id: UUID = UUID(),
        pageIndex: Int,
        kind: Kind,
        points: [NormalizedPoint],
        color: CodableColor,
        lineWidth: Double = 3.0,
        text: String = ""
    ) {
        self.id = id
        self.pageIndex = pageIndex
        self.kind = kind
        self.points = points
        self.color = color
        self.lineWidth = lineWidth
        self.text = text
    }

    /// Bounding rectangle in normalized [0, 1] coordinates.
    public var normalizedBounds: CGRect {
        guard let first = points.first else { return .zero }
        var minX = first.x
        var maxX = first.x
        var minY = first.y
        var maxY = first.y
        for p in points.dropFirst() {
            minX = min(minX, p.x)
            maxX = max(maxX, p.x)
            minY = min(minY, p.y)
            maxY = max(maxY, p.y)
        }
        return CGRect(x: minX, y: minY, width: max(0.01, maxX - minX), height: max(0.01, maxY - minY))
    }
}

/// Metadata extracted from an image or multi-page TIFF/fax file.
public struct ImageMetadata: Equatable {
    public var fileName: String
    public var fileURL: URL
    public var fileSizeBytes: Int64
    public var pixelWidth: Int
    public var pixelHeight: Int
    public var dpiWidth: Double?
    public var dpiHeight: Double?
    public var colorModel: String
    public var bitDepth: Int?
    public var pageCount: Int
    public var isAnimatedGIF: Bool
    public var formatName: String
    public var compression: String?
    public var rawDataFormat: String?
    public var colorProfileName: String?
    public var exifCamera: String?
    public var exifDateTaken: String?
    public var exifExposure: String?
    public var gpsLatitude: Double?
    public var gpsLongitude: Double?
    public var isReadOnly: Bool

    public var formattedFileSize: String {
        ByteCountFormatter.string(fromByteCount: fileSizeBytes, countStyle: .file)
    }

    public var dimensionsText: String {
        "\(pixelWidth) × \(pixelHeight) px"
    }
}

/// Command-line entrypoints mirroring `shimgvw.dll` exports (`ImageView_Fullscreen`, `ImageView_PrintTo`).
public enum LaunchCommand: Equatable {
    case open(URL, slideshow: Bool)
    case printTo(URL, printerName: String?)
    case none

    public static func parse(_ args: [String]) -> LaunchCommand {
        let filtered = args.filter { !$0.hasPrefix("-NS") && !$0.hasPrefix("-Apple") }
        guard let first = filtered.first else { return .none }

        switch first.lowercased() {
        case "--print-to", "/pt", "imageview_printto", "imageview_printtoa", "imageview_printtow":
            guard filtered.count >= 2 else { return .none }
            let url = URL(fileURLWithPath: filtered[1])
            let printer = filtered.count >= 3 ? filtered[2] : nil
            return .printTo(url, printerName: printer)

        case "--slideshow":
            guard filtered.count >= 2 else { return .none }
            return .open(URL(fileURLWithPath: filtered[1]), slideshow: true)

        case "--fullscreen", "imageview_fullscreen", "imageview_fullscreena", "imageview_fullscreenw":
            guard filtered.count >= 2 else { return .none }
            return .open(URL(fileURLWithPath: filtered[1]), slideshow: false)

        default:
            if !first.hasPrefix("-") {
                return .open(URL(fileURLWithPath: first), slideshow: false)
            }
            return .none
        }
    }
}

/// Photo Printing Wizard layout templates matching Windows `photowiz.dll`.
public enum PrintLayoutTemplate: String, CaseIterable, Identifiable {
    case fullPage = "Full Page Photo"
    case twoUp = "13×18 cm (2 per page)"
    case fourUp = "10×15 cm (4 per page)"
    case nineUp = "9×13 cm (9 per page)"
    case wallet = "Wallet Prints (12 per page)"
    case contactSheet = "Contact Sheet (35 per page)"

    public var id: String { rawValue }

    public var columns: Int {
        switch self {
        case .fullPage: return 1
        case .twoUp: return 1
        case .fourUp: return 2
        case .nineUp: return 3
        case .wallet: return 3
        case .contactSheet: return 5
        }
    }

    public var rows: Int {
        switch self {
        case .fullPage: return 1
        case .twoUp: return 2
        case .fourUp: return 2
        case .nineUp: return 3
        case .wallet: return 4
        case .contactSheet: return 7
        }
    }

    public var slotsPerPage: Int {
        columns * rows
    }

    public var subtitle: String {
        switch self {
        case .fullPage: return "1 photo per page"
        case .twoUp: return "2 photos (5×7 in)"
        case .fourUp: return "4 photos (4×6 in)"
        case .nineUp: return "9 photos (3.5×5 in)"
        case .wallet: return "12 wallet-size photos"
        case .contactSheet: return "35 thumbnails with filenames"
        }
    }
}

/// Errors surfaced cleanly to the user.
public enum ViewerError: LocalizedError {
    case cannotReadImage(URL)
    case readOnlyFile(URL)
    case rotationFailed(String)
    case saveFailed(String)

    public var errorDescription: String? {
        switch self {
        case .cannotReadImage(let url):
            return "Windows Picture and Fax Viewer cannot open \"\(url.lastPathComponent)\". The file may be corrupted or in an unsupported format."
        case .readOnlyFile(let url):
            return "Cannot modify \"\(url.lastPathComponent)\" because the file is read-only or you do not have write permission."
        case .rotationFailed(let msg):
            return "Failed to rotate image: \(msg)"
        case .saveFailed(let msg):
            return "Failed to save changes: \(msg)"
        }
    }
}
