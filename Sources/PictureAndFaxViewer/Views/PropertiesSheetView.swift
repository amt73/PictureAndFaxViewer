import MapKit
import SwiftUI

/// Properties / Summary inspector sheet displaying file, image, TIFF page, EXIF, and GPS map details.
struct PropertiesSheetView: View {
    let metadata: ImageMetadata
    @Environment(\.dismiss) private var dismiss

    private var gpsCoordinate: CLLocationCoordinate2D? {
        guard let lat = metadata.gpsLatitude, let lon = metadata.gpsLongitude else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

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

                if let lat = metadata.gpsLatitude, let lon = metadata.gpsLongitude {
                    Divider()
                    propertyRow("GPS", formatCoordinate(lat: lat, lon: lon))
                }
            }
            .font(.system(size: 12.5))

            // Real Apple Maps view when GPS coordinates exist
            if let coord = gpsCoordinate {
                let region = MKCoordinateRegion(
                    center: coord,
                    span: MKCoordinateSpan(latitudeDelta: 0.015, longitudeDelta: 0.015)
                )
                Map(initialPosition: .region(region)) {
                    Marker(metadata.fileName, coordinate: coord)
                }
                .mapStyle(.standard(elevation: .realistic))
                .frame(height: 195)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.white.opacity(0.14), lineWidth: 1)
                )
            }

            Spacer(minLength: 8)

            HStack {
                Button("Reveal in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([metadata.fileURL])
                }
                if let coord = gpsCoordinate {
                    Button("Open in Maps") {
                        if let url = URL(string: "https://maps.apple.com/?ll=\(coord.latitude),\(coord.longitude)&q=\(metadata.fileName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "Photo")") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
                Spacer()
                Button("OK") {
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(minWidth: 520, idealWidth: 560, minHeight: gpsCoordinate != nil ? 600 : 420)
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

    private func formatCoordinate(lat: Double, lon: Double) -> String {
        let latDir = lat >= 0 ? "N" : "S"
        let lonDir = lon >= 0 ? "E" : "W"
        return String(format: "%.5f° %@, %.5f° %@", abs(lat), latDir, abs(lon), lonDir)
    }
}
