import SwiftUI

/// macOS Photo Printing Wizard replicating Windows `photowiz.dll` layout templates.
struct PrintWizardSheetView: View {
    @ObservedObject var viewModel: ViewerViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTemplate: PrintLayoutTemplate = .fullPage
    @State private var includeAllInFolder: Bool = false
    @State private var copiesPerImage: Int = 1
    @State private var cropToFill: Bool = false
    @State private var showFilenames: Bool = false
    @State private var landscape: Bool = false
    @State private var previewPage: Int = 0

    @State private var loadedFolderImages: [(url: URL, image: NSImage)] = []

    private var activeItems: [(url: URL, image: NSImage)] {
        if includeAllInFolder {
            return loadedFolderImages
        }
        guard let url = viewModel.currentURL, let img = viewModel.currentImage else { return [] }
        let finalImg = viewModel.currentPageAnnotations.isEmpty
            ? img
            : ImageEngine.renderAnnotatedImage(baseImage: img, annotations: viewModel.currentPageAnnotations)
        return [(url, finalImg)]
    }

    private var expandedPreviewItems: [(name: String, image: NSImage)] {
        var result: [(String, NSImage)] = []
        let count = max(1, copiesPerImage)
        for item in activeItems {
            for _ in 0..<count {
                result.append((item.url.lastPathComponent, item.image))
            }
        }
        return result
    }

    private var totalPages: Int {
        let total = expandedPreviewItems.count
        let slots = max(1, selectedTemplate.slotsPerPage)
        return max(1, Int(ceil(Double(total) / Double(slots))))
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 10) {
                Image(systemName: "printer.filled.and.paper")
                    .font(.system(size: 22))
                    .foregroundColor(.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Photo Printing Wizard")
                        .font(.headline)
                    Text("Choose a layout template and print options")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider()

            HStack(spacing: 0) {
                // Left Controls
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Layout Template")
                            .font(.subheadline.weight(.semibold))

                        VStack(spacing: 6) {
                            ForEach(PrintLayoutTemplate.allCases) { tpl in
                                Button {
                                    selectedTemplate = tpl
                                    if tpl == .contactSheet {
                                        showFilenames = true
                                    }
                                    previewPage = 0
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(tpl.rawValue)
                                                .font(.system(size: 12.5, weight: .medium))
                                            Text(tpl.subtitle)
                                                .font(.system(size: 10.5))
                                                .foregroundColor(.secondary)
                                        }
                                        Spacer()
                                        if selectedTemplate == tpl {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundColor(.accentColor)
                                        }
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6)
                                            .fill(selectedTemplate == tpl ? Color.accentColor.opacity(0.18) : Color.white.opacity(0.05))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(selectedTemplate == tpl ? Color.accentColor : Color.white.opacity(0.08), lineWidth: 1)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        Divider()

                        Text("Pictures & Options")
                            .font(.subheadline.weight(.semibold))

                        Toggle("All pictures in folder (\(viewModel.folderFiles.count))", isOn: $includeAllInFolder)
                            .disabled(viewModel.folderFiles.count <= 1)
                            .onChange(of: includeAllInFolder) { _, newValue in
                                previewPage = 0
                                if newValue && loadedFolderImages.isEmpty {
                                    loadAllFolderImages()
                                }
                            }

                        Stepper("Copies per picture: \(copiesPerImage)", value: $copiesPerImage, in: 1...20)
                            .onChange(of: copiesPerImage) { _, _ in
                                previewPage = min(previewPage, totalPages - 1)
                            }

                        Picker("Orientation", selection: $landscape) {
                            Text("Portrait").tag(false)
                            Text("Landscape").tag(true)
                        }
                        .pickerStyle(.segmented)

                        Toggle("Crop to fill frame", isOn: $cropToFill)
                        Toggle("Show file names", isOn: $showFilenames)
                    }
                    .padding(16)
                }
                .frame(width: 280)

                Divider()

                // Right Live Page Preview
                VStack(spacing: 12) {
                    Text("Print Preview — Page \(min(previewPage + 1, totalPages)) of \(totalPages)")
                        .font(.caption.weight(.medium))
                        .foregroundColor(.secondary)

                    GeometryReader { geo in
                        let aspect: CGFloat = landscape ? (11.0 / 8.5) : (8.5 / 11.0)
                        let maxW = geo.size.width - 32
                        let maxH = geo.size.height - 16
                        let paperW = min(maxW, maxH * aspect)
                        let paperH = paperW / aspect

                        ZStack {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color.white)
                                .shadow(color: .black.opacity(0.35), radius: 8, x: 0, y: 4)

                            pagePreviewGrid(paperSize: CGSize(width: paperW, height: paperH))
                                .padding(14)
                        }
                        .frame(width: paperW, height: paperH)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }

                    if totalPages > 1 {
                        HStack(spacing: 12) {
                            Button {
                                previewPage = max(0, previewPage - 1)
                            } label: {
                                Image(systemName: "chevron.left")
                            }
                            .disabled(previewPage <= 0)

                            Text("\(previewPage + 1) / \(totalPages)")
                                .font(.system(size: 12, design: .monospaced))

                            Button {
                                previewPage = min(totalPages - 1, previewPage + 1)
                            } label: {
                                Image(systemName: "chevron.right")
                            }
                            .disabled(previewPage + 1 >= totalPages)
                        }
                        .padding(.bottom, 4)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.opacity(0.2))
            }

            Divider()

            // Footer
            HStack {
                Text("\(expandedPreviewItems.count) photo(s) • \(totalPages) page(s)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                Button("Cancel") {
                    dismiss()
                }
                Button("Print...") {
                    let items = activeItems
                    let tpl = selectedTemplate
                    let copies = copiesPerImage
                    let crop = cropToFill
                    let names = showFilenames
                    let land = landscape
                    let title = viewModel.currentURL?.lastPathComponent ?? "Photo Print"
                    dismiss()
                    DispatchQueue.main.async {
                        ImageEngine.printWithLayout(
                            items: items,
                            template: tpl,
                            copiesPerImage: copies,
                            cropToFill: crop,
                            showFilenames: names,
                            landscape: land,
                            jobTitle: title
                        )
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(activeItems.isEmpty)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .frame(width: 780, height: 560)
    }

    @ViewBuilder
    private func pagePreviewGrid(paperSize: CGSize) -> some View {
        let cols = selectedTemplate.columns
        let rows = selectedTemplate.rows
        let slots = selectedTemplate.slotsPerPage
        let pageItems = expandedPreviewItems
        let start = min(previewPage, totalPages - 1) * slots

        let gridCols = Array(repeating: GridItem(.flexible(), spacing: 4), count: cols)
        let rowHeight = max(12, (paperSize.height - 28 - CGFloat(rows - 1) * 4) / CGFloat(rows))

        LazyVGrid(columns: gridCols, spacing: 4) {
            ForEach(0..<slots, id: \.self) { offset in
                let idx = start + offset
                if idx < pageItems.count {
                    let entry = pageItems[idx]
                    VStack(spacing: 1) {
                        Image(nsImage: entry.image)
                            .resizable()
                            .aspectRatio(contentMode: cropToFill ? .fill : .fit)
                            .frame(maxWidth: .infinity, maxHeight: max(10, rowHeight - (showFilenames ? 10 : 0)))
                            .clipped()
                        if showFilenames {
                            Text(entry.name)
                                .font(.system(size: 7))
                                .foregroundColor(.black)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                    .frame(height: rowHeight)
                } else {
                    Color.clear.frame(height: rowHeight)
                }
            }
        }
    }

    private func loadAllFolderImages() {
        var loaded: [(URL, NSImage)] = []
        for url in viewModel.folderFiles {
            if let page = try? ImageEngine.loadPage(from: url, pageIndex: 0) {
                loaded.append((url, page.image))
            }
        }
        loadedFolderImages = loaded
    }
}
