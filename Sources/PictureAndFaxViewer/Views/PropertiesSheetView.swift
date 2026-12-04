import SwiftUI

/// Properties / Summary inspector sheet displaying file, image, TIFF page, and EXIF details.
struct PropertiesSheetView: View {
    let metadata: ImageMetadata
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 26))
                    .foregroundColor(.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(metadata.fileName)
                        .font(.headline)
                        .lineLimit(1)
                    Text(metadata.formatName)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                Spacer()
            }

            Divider()

            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                propertyRow("Location", metadata.fileURL.deletingLastPathComponent().path)
                propertyRow("Size", metadata.formattedFileSize)
                propertyRow("Dimensions", metadata.dimensionsText)
                if let dpiW = metadata.dpiWidth, let dpiH = metadata.dpiHeight {
                    propertyRow("Resolution", "\(Int(dpiW.rounded())) × \(Int(dpiH.rounded())) DPI")
                }
                propertyRow("Color Model", metadata.colorModel + (metadata.bitDepth.map { " (\($0)-bit)" } ?? ""))
                if let profile = metadata.colorProfileName {
                    propertyRow("Color Profile", profile)
                }
                if let compression = metadata.compression {
                    propertyRow("Compression", compression)
                }
                if let rawFmt = metadata.rawDataFormat {
                    propertyRow("Raw Format", rawFmt)
                }
                if metadata.pageCount > 1 {
                    propertyRow("Pages / Frames", "\(metadata.pageCount)" + (metadata.isAnimatedGIF ? " (Animated GIF)" : " (Multi-page)"))
                }
                propertyRow("Attributes", metadata.isReadOnly ? "Read-Only" : "Read / Write")

                if metadata.exifCamera != nil || metadata.exifDateTaken != nil || metadata.exifExposure != nil {
                    Divider()
                    if let camera = metadata.exifCamera {
                        propertyRow("Camera", camera)
                    }
                    if let date = metadata.exifDateTaken {
                        propertyRow("Date Taken", date)
                    }
                    if let exposure = metadata.exifExposure {
                        propertyRow("Exposure", exposure)
                    }
                }
            }
            .font(.system(size: 12.5))

            Spacer(minLength: 12)

            HStack {
                Button("Reveal in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([metadata.fileURL])
                }
                Spacer()
                Button("OK") {
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(minWidth: 500, idealWidth: 540, minHeight: 420)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func propertyRow(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label + ":")
                .foregroundColor(.secondary)
                .frame(width: 115, alignment: .trailing)
            Text(value)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
