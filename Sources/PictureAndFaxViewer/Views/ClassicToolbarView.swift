import SwiftUI

/// Classic Windows Picture and Fax Viewer bottom toolbar + multi-page TIFF bar.
struct ClassicToolbarView: View {
    @ObservedObject var viewModel: ViewerViewModel
    let viewportSize: CGSize
    @State private var showZoomSliderPopover = false

    var body: some View {
        VStack(spacing: 6) {
            // Multi-page TIFF / Fax Navigation Bar
            if viewModel.isMultiPageDocument {
                HStack(spacing: 10) {
                    ToolbarIconButton(
                        systemName: "chevron.left.square",
                        helpText: "Previous Page",
                        disabled: viewModel.currentPage <= 0
                    ) {
                        viewModel.previousPage()
                    }

                    Text("Page \(viewModel.currentPage + 1) of \(viewModel.pageCount)")
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundColor(.primary)

                    ToolbarIconButton(
                        systemName: "chevron.right.square",
                        helpText: "Next Page",
                        disabled: viewModel.currentPage + 1 >= viewModel.pageCount
                    ) {
                        viewModel.nextPage()
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(toolbarBackground)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(toolbarBorder)
            }

            // Main Classic Bottom Toolbar
            HStack(spacing: 4) {
                // Navigation: Previous / Next Picture
                ToolbarIconButton(
                    systemName: "arrow.left.circle.fill",
                    tint: Color(red: 0.16, green: 0.56, blue: 0.25),
                    helpText: "Previous Picture (Left Arrow)",
                    disabled: !viewModel.hasImages
                ) {
                    viewModel.previousPicture()
                }

                ToolbarIconButton(
                    systemName: "arrow.right.circle.fill",
                    tint: Color(red: 0.16, green: 0.56, blue: 0.25),
                    helpText: "Next Picture (Right Arrow)",
                    disabled: !viewModel.hasImages
                ) {
                    viewModel.nextPicture()
                }

                ToolbarDivider()

                // Best Fit / Actual Size
                ToolbarIconButton(
                    systemName: "arrow.up.left.and.arrow.down.right",
                    isActive: viewModel.zoomMode == .bestFit,
                    helpText: "Best Fit (/)",
                    disabled: viewModel.currentImage == nil
                ) {
                    viewModel.setBestFit()
                }

                ToolbarIconButton(
                    systemName: "1.square",
                    isActive: viewModel.zoomMode == .actualSize,
                    helpText: "Actual Size 100% (*)",
                    disabled: viewModel.currentImage == nil
                ) {
                    viewModel.setActualSize()
                }

                // Start Slide Show
                ToolbarIconButton(
                    systemName: "play.rectangle.fill",
                    tint: Color(red: 0.15, green: 0.45, blue: 0.85),
                    helpText: "Start Slide Show (F11)",
                    disabled: !viewModel.hasImages
                ) {
                    viewModel.startSlideshow()
                }

                ToolbarDivider()

                // Zoom In / Zoom Out / Popup Zoom Slider (Photos_PopupSlider)
                ToolbarIconButton(
                    systemName: "plus.magnifyingglass",
                    helpText: "Zoom In (+)",
                    disabled: viewModel.currentImage == nil
                ) {
                    viewModel.zoomIn(viewportSize: viewportSize)
                }

                Button {
                    showZoomSliderPopover.toggle()
                } label: {
                    Text(viewModel.zoomMode.label)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundColor(viewModel.currentImage == nil ? .secondary.opacity(0.45) : .primary)
                        .padding(.horizontal, 6)
                        .frame(height: 24)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .disabled(viewModel.currentImage == nil)
                .help("Zoom Slider")
                .popover(isPresented: $showZoomSliderPopover, arrowEdge: .top) {
                    ZoomSliderPopoverView(viewModel: viewModel, viewportSize: viewportSize)
                }

                ToolbarIconButton(
                    systemName: "minus.magnifyingglass",
                    helpText: "Zoom Out (-)",
                    disabled: viewModel.currentImage == nil
                ) {
                    viewModel.zoomOut(viewportSize: viewportSize)
                }

                ToolbarDivider()

                // Rotate Clockwise / Counterclockwise
                ToolbarIconButton(
                    systemName: "rotate.right",
                    helpText: "Rotate Clockwise (Cmd+K)",
                    disabled: viewModel.currentImage == nil
                ) {
                    viewModel.rotateClockwise()
                }

                ToolbarIconButton(
                    systemName: "rotate.left",
                    helpText: "Rotate Counterclockwise (Cmd+L)",
                    disabled: viewModel.currentImage == nil
                ) {
                    viewModel.rotateCounterclockwise()
                }

                ToolbarDivider()

                // Delete / Print / Copy To / Open for Editing
                ToolbarIconButton(
                    systemName: "xmark.bin",
                    tint: Color(red: 0.78, green: 0.18, blue: 0.18),
                    helpText: "Delete (Move to Trash)",
                    disabled: viewModel.currentURL == nil
                ) {
                    viewModel.deleteCurrentPicture()
                }

                ToolbarIconButton(
                    systemName: "printer",
                    helpText: "Print / Photo Printing Wizard (Cmd+P)",
                    disabled: viewModel.currentImage == nil
                ) {
                    viewModel.printCurrentPicture()
                }

                ToolbarIconButton(
                    systemName: "envelope",
                    helpText: "E-mail Picture",
                    disabled: viewModel.currentURL == nil
                ) {
                    viewModel.emailCurrentPicture()
                }

                ToolbarIconButton(
                    systemName: "doc.on.doc",
                    helpText: "Copy To...",
                    disabled: viewModel.currentURL == nil
                ) {
                    viewModel.copyToFolder()
                }

                ToolbarIconButton(
                    systemName: "paintbrush.pointed",
                    helpText: "Open for Editing (Cmd+E)",
                    disabled: viewModel.currentURL == nil
                ) {
                    viewModel.openForEditing()
                }

                ToolbarDivider()

                // Filmstrip, Annotation Toolbar Toggle & Properties
                ToolbarIconButton(
                    systemName: "rectangle.grid.1x2",
                    isActive: viewModel.showFilmstrip,
                    helpText: "Show/Hide Folder Thumbnails (Cmd+T)",
                    disabled: viewModel.folderFiles.count <= 1
                ) {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        viewModel.showFilmstrip.toggle()
                    }
                }

                ToolbarIconButton(
                    systemName: "highlighter",
                    isActive: viewModel.showAnnotationToolbar,
                    helpText: "Show/Hide Annotations Toolbar",
                    disabled: viewModel.currentImage == nil
                ) {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        viewModel.showAnnotationToolbar.toggle()
                    }
                }

                ToolbarIconButton(
                    systemName: "info.circle",
                    helpText: "Properties (Cmd+I)",
                    disabled: viewModel.metadata == nil
                ) {
                    viewModel.showPropertiesSheet = true
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(toolbarBackground)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(toolbarBorder)
            .shadow(color: .black.opacity(0.15), radius: 4, x: 0, y: 2)
        }
    }

    @ViewBuilder
    private var toolbarBackground: some View {
        if viewModel.classicXPTheme {
            LinearGradient(
                colors: [
                    Color(red: 0.22, green: 0.24, blue: 0.28),
                    Color(red: 0.16, green: 0.17, blue: 0.20)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        } else {
            Color(red: 0.13, green: 0.14, blue: 0.17).opacity(0.92)
        }
    }

    private var toolbarBorder: some View {
        RoundedRectangle(cornerRadius: 6)
            .stroke(Color.white.opacity(0.14), lineWidth: 1)
    }
}

/// Floating Annotation Toolbar matching Windows Picture and Fax Viewer's TIFF markup palette.
struct AnnotationPaletteView: View {
    @ObservedObject var viewModel: ViewerViewModel

    private let paletteColors: [(String, CodableColor)] = [
        ("Red", .classicRed),
        ("Blue", .classicBlue),
        ("Black", .classicBlack)
    ]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(AnnotationTool.allCases) { tool in
                Button {
                    viewModel.selectedTool = tool
                } label: {
                    Image(systemName: tool.systemImage)
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 26, height: 26)
                        .background(
                            RoundedRectangle(cornerRadius: 4)
                                .fill(viewModel.selectedTool == tool ? Color.accentColor.opacity(0.22) : Color.clear)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 4)
                                .stroke(viewModel.selectedTool == tool ? Color.accentColor : Color.clear, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .help(tool.rawValue)
            }

            ToolbarDivider()

            // Color swatches
            ForEach(paletteColors, id: \.0) { name, color in
                Button {
                    viewModel.selectedColor = color
                } label: {
                    Circle()
                        .fill(color.swiftUIColor)
                        .frame(width: 14, height: 14)
                        .overlay(
                            Circle()
                                .stroke(Color.primary, lineWidth: viewModel.selectedColor == color ? 2 : 0.5)
                        )
                }
                .buttonStyle(.plain)
                .help(name)
            }

            ToolbarDivider()

            Button {
                viewModel.showAnnotationsLayer.toggle()
            } label: {
                Image(systemName: viewModel.showAnnotationsLayer ? "eye" : "eye.slash")
                    .font(.system(size: 13))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help("Toggle Annotations Visibility")

            Button {
                viewModel.undoAnnotation()
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 13))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .disabled(viewModel.currentPageAnnotations.isEmpty)
            .help("Undo Last Annotation")

            Button {
                viewModel.clearPageAnnotations()
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 13))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .disabled(viewModel.currentPageAnnotations.isEmpty)
            .help("Clear Page Annotations")

            Button("Export Annotated...") {
                viewModel.exportAnnotatedCopy()
            }
            .font(.system(size: 11, weight: .medium))
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color.black.opacity(0.2), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.15), radius: 4, x: 0, y: 2)
    }
}

private struct ToolbarIconButton: View {
    let systemName: String
    var tint: Color = .primary
    var isActive: Bool = false
    let helpText: String
    var disabled: Bool = false
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 15, weight: .regular))
                .foregroundColor(disabled ? .secondary.opacity(0.45) : tint)
                .frame(width: 28, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 4)
                        .fill(
                            isActive
                                ? Color.accentColor.opacity(0.28)
                                : (isHovering && !disabled ? Color.white.opacity(0.12) : Color.clear)
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(isActive ? Color.accentColor.opacity(0.6) : Color.clear, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { hovering in
            isHovering = hovering
        }
        .help(helpText)
    }
}

private struct ToolbarDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.white.opacity(0.16))
            .frame(width: 1, height: 18)
            .padding(.horizontal, 3)
    }
}

/// Popup Zoom Slider matching PhotoViewer.dll's `Photos_PopupSlider`.
private struct ZoomSliderPopoverView: View {
    @ObservedObject var viewModel: ViewerViewModel
    let viewportSize: CGSize

    var body: some View {
        let current = Double(viewModel.effectiveScale(in: viewportSize))
        VStack(spacing: 10) {
            HStack {
                Text("Zoom")
                    .font(.caption.weight(.semibold))
                Spacer()
                Text("\(Int((current * 100).rounded()))%")
                    .font(.caption.monospacedDigit())
                    .foregroundColor(.secondary)
            }

            Slider(
                value: Binding(
                    get: { current },
                    set: { viewModel.zoomMode = .custom(CGFloat($0)) }
                ),
                in: 0.1...8.0
            )
            .frame(width: 180)

            HStack(spacing: 8) {
                Button("Best Fit") {
                    viewModel.setBestFit()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("100%") {
                    viewModel.setActualSize()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(12)
    }
}
