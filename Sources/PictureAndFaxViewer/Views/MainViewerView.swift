import SwiftUI
import UniformTypeIdentifiers

struct MainViewerView: View {
    @ObservedObject var viewModel: ViewerViewModel

    @State private var dragStartOffset: CGSize = .zero
    @State private var isDraggingImage: Bool = false
    @State private var isDropTargeted: Bool = false
    @State private var lastMagnification: CGFloat = 1.0

    var body: some View {
        GeometryReader { geo in
            ZStack {
                canvasBackground

                if viewModel.isSlideshowActive {
                    slideshowView(viewportSize: geo.size)
                } else if let image = viewModel.currentImage {
                    imageCanvas(image: image, viewportSize: geo.size)
                } else {
                    emptyStateView
                }

                // Top Annotation Toolbar when toggled
                if !viewModel.isSlideshowActive && viewModel.showAnnotationToolbar && viewModel.currentImage != nil {
                    VStack {
                        AnnotationPaletteView(viewModel: viewModel)
                            .padding(.top, 10)
                        Spacer()
                    }
                }

                // Bottom Filmstrip + Classic Floating Toolbar
                if !viewModel.isSlideshowActive {
                    VStack(spacing: 8) {
                        Spacer()
                        if viewModel.showFilmstrip && shouldShowFilmstrip {
                            FilmstripView(viewModel: viewModel)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                        ClassicToolbarView(viewModel: viewModel, viewportSize: geo.size)
                            .padding(.bottom, 14)
                    }
                }

                // Transient status banner
                if let banner = viewModel.statusBanner {
                    VStack {
                        Text(banner)
                            .font(.system(size: 12.5, weight: .medium))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(.ultraThickMaterial)
                            .clipShape(Capsule())
                            .shadow(radius: 4)
                            .padding(.top, viewModel.showAnnotationToolbar ? 56 : 14)
                        Spacer()
                    }
                    .transition(.opacity)
                }

                // Pending Text / Sticky Note Input Dialog
                if viewModel.pendingTextLocation != nil {
                    textInputOverlay
                }
            }
            .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                handleDrop(providers: providers)
            }
            .onChange(of: geo.size) { _, _ in
                if viewModel.zoomMode != .actualSize {
                    viewModel.setBestFit()
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(Color.accentColor, lineWidth: isDropTargeted ? 3 : 0)
            )
            .background(
                KeyEventBridge { event in
                    handleKeyDown(event, viewportSize: geo.size)
                }
            )
        }
        .frame(minWidth: 820, minHeight: 580)
        .navigationTitle(windowTitle)
        .sheet(isPresented: $viewModel.showPropertiesSheet) {
            if let meta = viewModel.metadata {
                PropertiesSheetView(metadata: meta)
            }
        }
        .sheet(isPresented: $viewModel.showPrintWizardSheet) {
            PrintWizardSheetView(viewModel: viewModel)
        }
        .alert("Picture and Fax Viewer", isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { viewModel.errorMessage = nil }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }

    private var shouldShowFilmstrip: Bool {
        viewModel.currentFolder != nil && (viewModel.folderFiles.count > 1 || !viewModel.subfolders.isEmpty || viewModel.canGoToParentFolder)
    }

    private var windowTitle: String {
        guard let url = viewModel.currentURL else {
            return "Windows Picture and Fax Viewer"
        }
        let pos = viewModel.folderFiles.isEmpty ? "" : " (\(viewModel.currentIndex + 1)/\(viewModel.folderFiles.count))"
        return "\(url.lastPathComponent)\(pos) - Picture and Fax Viewer"
    }

    @ViewBuilder
    private var canvasBackground: some View {
        if viewModel.isSlideshowActive {
            Color.black.ignoresSafeArea()
        } else if viewModel.classicXPTheme {
            Color(red: 0.16, green: 0.18, blue: 0.21).ignoresSafeArea()
        } else {
            Color(red: 0.09, green: 0.10, blue: 0.12).ignoresSafeArea()
        }
    }

    @ViewBuilder
    private func imageCanvas(image: NSImage, viewportSize: CGSize) -> some View {
        let padding: CGFloat = 40
        let hasFilmstrip = viewModel.showFilmstrip && shouldShowFilmstrip
        let toolbarReserve: CGFloat = (viewModel.isMultiPageDocument ? 140 : 108) + (hasFilmstrip ? 78 : 0)
        let usableSize = CGSize(
            width: max(120, viewportSize.width - padding),
            height: max(120, viewportSize.height - toolbarReserve)
        )
        let scale = viewModel.effectiveScale(in: usableSize)
        let displaySize = CGSize(
            width: image.size.width * scale,
            height: image.size.height * scale
        )

        ZStack {
            Image(nsImage: image)
                .resizable()
                .interpolation(scale < 1.0 ? .high : .none)
                .frame(width: displaySize.width, height: displaySize.height)
                .shadow(color: .black.opacity(0.25), radius: 8, x: 0, y: 3)

            AnnotationOverlayView(viewModel: viewModel, displaySize: displaySize)
        }
        .padding(.bottom, (viewModel.isMultiPageDocument ? 84 : 56) + (hasFilmstrip ? 76 : 0))
        .offset(viewModel.panOffset)
        .frame(width: viewportSize.width, height: viewportSize.height)
        .clipped()
        .contentShape(Rectangle())
        .gesture(
            DragGesture()
                .onChanged { value in
                    guard !viewModel.showAnnotationToolbar || viewModel.selectedTool == .select else { return }
                    if !isDraggingImage {
                        isDraggingImage = true
                        dragStartOffset = viewModel.panOffset
                    }
                    viewModel.panOffset = CGSize(
                        width: dragStartOffset.width + value.translation.width,
                        height: dragStartOffset.height + value.translation.height
                    )
                }
                .onEnded { _ in
                    isDraggingImage = false
                }
        )
        .gesture(
            MagnificationGesture()
                .onChanged { value in
                    let base = viewModel.effectiveScale(in: usableSize)
                    let delta = value / lastMagnification
                    lastMagnification = value
                    viewModel.zoomMode = .custom(min(16.0, max(0.05, base * delta)))
                }
                .onEnded { _ in
                    lastMagnification = 1.0
                }
        )
        .onTapGesture(count: 2) {
            viewModel.toggleBestFitActualSize()
        }
        .contextMenu {
            contextMenuItems
        }
    }

    @ViewBuilder
    private func slideshowView(viewportSize: CGSize) -> some View {
        ZStack {
            if let image = viewModel.currentImage {
                let scale = min(
                    viewportSize.width / max(1, image.size.width),
                    viewportSize.height / max(1, image.size.height)
                )
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: image.size.width * scale, height: image.size.height * scale)
            }

            VStack {
                Spacer()
                HStack(spacing: 14) {
                    Button { viewModel.previousPicture() } label: {
                        Image(systemName: "backward.fill")
                    }
                    Button { viewModel.toggleSlideshowPause() } label: {
                        Image(systemName: viewModel.isSlideshowPaused ? "play.fill" : "pause.fill")
                    }
                    Button { viewModel.nextPicture() } label: {
                        Image(systemName: "forward.fill")
                    }
                    Divider().frame(height: 16)
                    Button("Exit Slideshow") {
                        viewModel.stopSlideshow()
                    }
                }
                .buttonStyle(.plain)
                .foregroundColor(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(.black.opacity(0.65))
                .clipShape(Capsule())
                .padding(.bottom, 24)
            }
        }
    }

    @ViewBuilder
    private var emptyStateView: some View {
        VStack(spacing: 14) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 54))
                .foregroundColor(.secondary)
            Text("Windows Picture and Fax Viewer")
                .font(.title2.weight(.semibold))
            Text("Drag and drop an image, multi-page TIFF, fax, or folder here,\nor click Open to browse.")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            Button("Open Picture or Folder...") {
                viewModel.openFilePanel()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(40)
    }

    @ViewBuilder
    private var contextMenuItems: some View {
        Button("Next Picture") { viewModel.nextPicture() }
        Button("Previous Picture") { viewModel.previousPicture() }
        Divider()
        Button("Set as Desktop Background") { viewModel.setAsDesktopBackground() }
        Button("Copy") { viewModel.copyImageToClipboard() }
        Button("Copy To...") { viewModel.copyToFolder() }
        Divider()
        Button("Rotate Clockwise") { viewModel.rotateClockwise() }
        Button("Rotate Counterclockwise") { viewModel.rotateCounterclockwise() }
        Divider()
        Button("Open for Editing") { viewModel.openForEditing() }
        Button("Delete") { viewModel.deleteCurrentPicture() }
        Divider()
        Button("Properties") { viewModel.showPropertiesSheet = true }
    }

    @ViewBuilder
    private var textInputOverlay: some View {
        ZStack {
            Color.black.opacity(0.25).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 10) {
                Text(viewModel.pendingTextIsSticky ? "Add Sticky Note" : "Add Text Annotation")
                    .font(.headline)
                TextField("Enter note text...", text: $viewModel.pendingTextDraft)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 280)
                    .onSubmit {
                        viewModel.commitPendingText()
                    }
                HStack {
                    Spacer()
                    Button("Cancel") {
                        viewModel.pendingTextLocation = nil
                        viewModel.pendingTextDraft = ""
                    }
                    Button("Add") {
                        viewModel.commitPendingText()
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(16)
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .shadow(radius: 10)
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
            return false
        }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            guard let data = item as? Data,
                  let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
            Task { @MainActor in
                viewModel.openURL(url)
            }
        }
        return true
    }

    private func handleKeyDown(_ event: NSEvent, viewportSize: CGSize) -> Bool {
        // Don't intercept typing when text field is open
        if viewModel.pendingTextLocation != nil { return false }

        switch event.keyCode {
        case 123: // Left arrow
            viewModel.previousPicture()
            return true
        case 124: // Right arrow
            viewModel.nextPicture()
            return true
        case 116: // Page Up
            if viewModel.isMultiPageDocument { viewModel.previousPage() } else { viewModel.previousPicture() }
            return true
        case 121: // Page Down
            if viewModel.isMultiPageDocument { viewModel.nextPage() } else { viewModel.nextPicture() }
            return true
        case 49: // Spacebar
            if viewModel.isSlideshowActive {
                viewModel.toggleSlideshowPause()
            } else {
                viewModel.nextPicture()
            }
            return true
        case 53: // Escape
            if viewModel.isSlideshowActive {
                viewModel.stopSlideshow()
                return true
            }
        case 51, 117: // Backspace / Forward Delete
            if event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty {
                viewModel.deleteCurrentPicture()
                return true
            }
        default:
            break
        }

        if let chars = event.charactersIgnoringModifiers {
            switch chars {
            case "+", "=":
                viewModel.zoomIn(viewportSize: viewportSize)
                return true
            case "-", "_":
                viewModel.zoomOut(viewportSize: viewportSize)
                return true
            case "/":
                viewModel.setBestFit()
                return true
            case "*":
                viewModel.setActualSize()
                return true
            default:
                break
            }
        }

        return false
    }
}

/// Bridges AppKit keyDown events cleanly into SwiftUI without stealing focus from text fields.
struct KeyEventBridge: NSViewRepresentable {
    let onKeyDown: (NSEvent) -> Bool

    func makeNSView(context: Context) -> KeyBridgeNSView {
        let view = KeyBridgeNSView()
        view.onKeyDown = onKeyDown
        return view
    }

    func updateNSView(_ nsView: KeyBridgeNSView, context: Context) {
        nsView.onKeyDown = onKeyDown
    }

    final class KeyBridgeNSView: NSView {
        var onKeyDown: ((NSEvent) -> Bool)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if monitor == nil, window != nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                    guard let self,
                          self.window?.isKeyWindow == true,
                          !(self.window?.firstResponder is NSTextView) else {
                        return event
                    }
                    if self.onKeyDown?(event) == true {
                        return nil
                    }
                    return event
                }
            }
        }

        deinit {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
        }
    }
}
