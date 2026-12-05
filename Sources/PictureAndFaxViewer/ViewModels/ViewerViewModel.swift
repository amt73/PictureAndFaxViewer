import AppKit
import Combine
import SwiftUI

@MainActor
public final class ViewerViewModel: ObservableObject {
    // MARK: - Folder & Image State
    @Published public var currentFolder: URL?
    @Published public var subfolders: [URL] = []
    @Published public var folderFiles: [URL] = []
    @Published public var currentIndex: Int = 0
    @Published public var currentPage: Int = 0
    @Published public var currentImage: NSImage?
    @Published public var metadata: ImageMetadata?
    @Published public var errorMessage: String?
    @Published public var statusBanner: String?

    // MARK: - Zoom & Pan
    @Published public var zoomMode: ZoomMode = .bestFit
    @Published public var panOffset: CGSize = .zero

    // MARK: - Slideshow
    @Published public var isSlideshowActive: Bool = false
    @Published public var isSlideshowPaused: Bool = false
    @Published public var slideshowInterval: TimeInterval = 3.0

    // MARK: - Annotations
    @Published public var showAnnotationToolbar: Bool = false
    @Published public var selectedTool: AnnotationTool = .freehand
    @Published public var selectedColor: CodableColor = .classicRed
    @Published public var lineWidth: Double = 3.0
    @Published public var annotations: [AnnotationItem] = []
    @Published public var showAnnotationsLayer: Bool = true

    // MARK: - UI State
    @Published public var showPropertiesSheet: Bool = false
    @Published public var showPrintWizardSheet: Bool = false
    @Published public var showFilmstrip: Bool = true
    @Published public var thumbnails: [URL: NSImage] = [:]
    @Published public var classicXPTheme: Bool = false
    @Published public var pendingTextLocation: NormalizedPoint?
    @Published public var pendingTextIsSticky: Bool = false
    @Published public var pendingTextDraft: String = ""

    private var gifFrames: [(image: NSImage, delay: TimeInterval)]?
    private var gifFrameIndex: Int = 0
    private var gifTimer: Timer?
    private var slideshowTimer: Timer?
    private var statusTimer: Timer?

    private final class CachedPageBox: NSObject {
        let image: NSImage
        let metadata: ImageMetadata
        let gifFrames: [(image: NSImage, delay: TimeInterval)]?
        init(image: NSImage, metadata: ImageMetadata, gifFrames: [(image: NSImage, delay: TimeInterval)]?) {
            self.image = image
            self.metadata = metadata
            self.gifFrames = gifFrames
        }
    }

    private let pageCache: NSCache<NSString, CachedPageBox> = {
        let cache = NSCache<NSString, CachedPageBox>()
        cache.countLimit = 12
        return cache
    }()

    private var thumbnailOrder: [URL] = []
    private let maxCachedThumbnails = 350

    public init() {}

    public var currentURL: URL? {
        guard currentIndex >= 0, currentIndex < folderFiles.count else { return nil }
        return folderFiles[currentIndex]
    }

    public var hasImages: Bool {
        !folderFiles.isEmpty
    }

    public var pageCount: Int {
        metadata?.pageCount ?? 1
    }

    public var isMultiPageDocument: Bool {
        guard let meta = metadata else { return false }
        return meta.pageCount > 1 && !meta.isAnimatedGIF
    }

    public var currentPageAnnotations: [AnnotationItem] {
        guard showAnnotationsLayer else { return [] }
        return annotations.filter { $0.pageIndex == currentPage }
    }

    public var canGoToParentFolder: Bool {
        guard let folder = currentFolder else { return false }
        return folder.standardizedFileURL.path != "/"
    }

    // MARK: - Opening Files & Folders

    public func openURL(_ url: URL) {
        let result = ImageEngine.scanFolder(for: url)
        currentFolder = result.folder
        subfolders = result.subfolders
        folderFiles = result.files
        currentIndex = result.selectedIndex
        currentPage = 0
        thumbnails.removeAll()
        thumbnailOrder.removeAll()
        pageCache.removeAllObjects()
        loadCurrentImage()
    }

    public func goToParentFolder() {
        guard let folder = currentFolder, canGoToParentFolder else { return }
        openURL(folder.deletingLastPathComponent())
    }

    public func selectPicture(at index: Int) {
        guard index >= 0, index < folderFiles.count, index != currentIndex else { return }
        currentIndex = index
        currentPage = 0
        zoomMode = .bestFit
        loadCurrentImage()
    }

    public func loadThumbnailIfNeeded(for url: URL) {
        if thumbnails[url] != nil { return }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let thumb = ImageEngine.loadThumbnail(from: url, maxPixelSize: 160) else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.thumbnails[url] == nil {
                    self.thumbnailOrder.append(url)
                    if self.thumbnailOrder.count > self.maxCachedThumbnails {
                        let evicted = self.thumbnailOrder.removeFirst()
                        self.thumbnails.removeValue(forKey: evicted)
                    }
                }
                self.thumbnails[url] = thumb
            }
        }
    }

    public func openFilePanel() {
        let panel = NSOpenPanel()
        panel.title = "Open Picture or Folder"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            openURL(url)
        }
    }

    public func loadCurrentImage() {
        stopGIFPlayback()
        errorMessage = nil
        panOffset = .zero

        guard let url = currentURL else {
            currentImage = nil
            metadata = nil
            annotations = []
            return
        }

        let cacheKey = "\(url.path)#\(currentPage)" as NSString
        if let cached = pageCache.object(forKey: cacheKey) {
            currentImage = cached.image
            metadata = cached.metadata
            gifFrames = cached.gifFrames
            annotations = ImageEngine.loadAnnotations(for: url)
            if cached.gifFrames != nil {
                startGIFPlayback()
            }
            prefetchAdjacentImages()
            return
        }

        do {
            let loaded = try ImageEngine.loadPage(from: url, pageIndex: currentPage)
            let box = CachedPageBox(image: loaded.image, metadata: loaded.metadata, gifFrames: loaded.gifFrames)
            pageCache.setObject(box, forKey: cacheKey)
            currentImage = loaded.image
            metadata = loaded.metadata
            gifFrames = loaded.gifFrames
            annotations = ImageEngine.loadAnnotations(for: url)
            if loaded.gifFrames != nil {
                startGIFPlayback()
            }
            prefetchAdjacentImages()
        } catch {
            currentImage = nil
            metadata = nil
            errorMessage = error.localizedDescription
        }
    }

    private func prefetchAdjacentImages() {
        let total = folderFiles.count
        guard total > 1 else { return }
        let indices = [
            (currentIndex + 1) % total,
            (currentIndex - 1 + total) % total
        ]
        for idx in indices where idx != currentIndex {
            let targetURL = folderFiles[idx]
            let rawKey = "\(targetURL.path)#0"
            if pageCache.object(forKey: rawKey as NSString) != nil { continue }
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let loaded = try? ImageEngine.loadPage(from: targetURL, pageIndex: 0) else { return }
                Task { @MainActor [weak self] in
                    let box = CachedPageBox(image: loaded.image, metadata: loaded.metadata, gifFrames: loaded.gifFrames)
                    self?.pageCache.setObject(box, forKey: rawKey as NSString)
                }
            }
        }
    }

    // MARK: - Picture Navigation

    public func nextPicture() {
        guard !folderFiles.isEmpty else { return }
        currentIndex = (currentIndex + 1) % folderFiles.count
        currentPage = 0
        zoomMode = .bestFit
        loadCurrentImage()
    }

    public func previousPicture() {
        guard !folderFiles.isEmpty else { return }
        currentIndex = (currentIndex - 1 + folderFiles.count) % folderFiles.count
        currentPage = 0
        zoomMode = .bestFit
        loadCurrentImage()
    }

    // MARK: - Multi-page TIFF / Fax Navigation

    public func nextPage() {
        guard isMultiPageDocument, currentPage + 1 < pageCount else { return }
        currentPage += 1
        loadCurrentImage()
    }

    public func previousPage() {
        guard isMultiPageDocument, currentPage > 0 else { return }
        currentPage -= 1
        loadCurrentImage()
    }

    public func goToPage(_ page: Int) {
        guard isMultiPageDocument else { return }
        let clamped = min(max(0, page), pageCount - 1)
        if clamped != currentPage {
            currentPage = clamped
            loadCurrentImage()
        }
    }

    // MARK: - Zoom & Pan

    public func effectiveScale(in viewportSize: CGSize) -> CGFloat {
        guard let img = currentImage, img.size.width > 0, img.size.height > 0 else { return 1.0 }
        let fitScale = min(viewportSize.width / img.size.width, viewportSize.height / img.size.height)
        switch zoomMode {
        case .bestFit:
            return min(1.0, max(0.05, fitScale))
        case .actualSize:
            return 1.0
        case .custom(let s):
            return min(16.0, max(0.05, s))
        }
    }

    public func zoomIn(viewportSize: CGSize) {
        let current = effectiveScale(in: viewportSize)
        let next = min(16.0, current * 1.25)
        zoomMode = .custom(next)
    }

    public func zoomOut(viewportSize: CGSize) {
        let current = effectiveScale(in: viewportSize)
        let next = max(0.05, current / 1.25)
        zoomMode = .custom(next)
    }

    public func toggleBestFitActualSize() {
        switch zoomMode {
        case .bestFit:
            zoomMode = .actualSize
        case .actualSize, .custom:
            zoomMode = .bestFit
            panOffset = .zero
        }
    }

    public func setBestFit() {
        zoomMode = .bestFit
        panOffset = .zero
    }

    public func setActualSize() {
        zoomMode = .actualSize
        panOffset = .zero
    }

    // MARK: - Rotation

    public func rotateClockwise() {
        rotate(clockwise: true)
    }

    public func rotateCounterclockwise() {
        rotate(clockwise: false)
    }

    private func rotate(clockwise: Bool) {
        guard let url = currentURL else { return }
        do {
            try ImageEngine.rotateOnDisk(url: url, pageIndex: currentPage, clockwise: clockwise)
            pageCache.removeObject(forKey: "\(url.path)#\(currentPage)" as NSString)
            thumbnails.removeValue(forKey: url)
            loadThumbnailIfNeeded(for: url)
            loadCurrentImage()
            showTemporaryStatus(clockwise ? "Rotated 90° Clockwise" : "Rotated 90° Counterclockwise")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Slideshow

    public func startSlideshow() {
        guard hasImages else { return }
        isSlideshowActive = true
        isSlideshowPaused = false
        zoomMode = .bestFit
        panOffset = .zero
        scheduleSlideshowTimer()
    }

    public func stopSlideshow() {
        isSlideshowActive = false
        isSlideshowPaused = false
        slideshowTimer?.invalidate()
        slideshowTimer = nil
    }

    public func toggleSlideshow() {
        if isSlideshowActive {
            stopSlideshow()
        } else {
            startSlideshow()
        }
    }

    public func toggleSlideshowPause() {
        guard isSlideshowActive else { return }
        isSlideshowPaused.toggle()
        if isSlideshowPaused {
            slideshowTimer?.invalidate()
            slideshowTimer = nil
        } else {
            scheduleSlideshowTimer()
        }
    }

    private func scheduleSlideshowTimer() {
        slideshowTimer?.invalidate()
        slideshowTimer = Timer.scheduledTimer(withTimeInterval: slideshowInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.nextPicture()
            }
        }
    }

    // MARK: - File & System Actions

    public func deleteCurrentPicture() {
        guard let url = currentURL else { return }
        let alert = NSAlert()
        alert.messageText = "Are you sure you want to move \"\(url.lastPathComponent)\" to the Trash?"
        alert.informativeText = "You can restore it later from the Trash."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Move to Trash")
        alert.addButton(withTitle: "Cancel")

        if alert.runModal() == .alertFirstButtonReturn {
            do {
                try ImageEngine.moveToTrash(url: url)
                folderFiles.remove(at: currentIndex)
                if folderFiles.isEmpty {
                    currentIndex = 0
                } else if currentIndex >= folderFiles.count {
                    currentIndex = folderFiles.count - 1
                }
                currentPage = 0
                loadCurrentImage()
                showTemporaryStatus("Moved to Trash")
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    public func printCurrentPicture() {
        guard currentImage != nil, currentURL != nil else { return }
        showPrintWizardSheet = true
    }

    public func copyToFolder() {
        guard let url = currentURL else { return }
        ImageEngine.copyToFolder(sourceURL: url)
    }

    public func copyImageToClipboard() {
        guard let img = currentImage else { return }
        let toCopy = currentPageAnnotations.isEmpty
            ? img
            : ImageEngine.renderAnnotatedImage(baseImage: img, annotations: currentPageAnnotations)
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([toCopy])
        showTemporaryStatus("Copied to Clipboard")
    }

    public func emailCurrentPicture() {
        guard let url = currentURL else { return }
        ImageEngine.emailPicture(url: url)
    }

    public func openForEditing() {
        guard let url = currentURL else { return }
        ImageEngine.openForEditing(url: url)
    }

    public func setAsDesktopBackground() {
        guard let url = currentURL else { return }
        do {
            try ImageEngine.setAsDesktopBackground(url: url)
            showTemporaryStatus("Set as Desktop Background")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Annotations Management

    public func addAnnotation(_ item: AnnotationItem) {
        annotations.append(item)
        persistAnnotations()
    }

    public func undoAnnotation() {
        if let idx = annotations.lastIndex(where: { $0.pageIndex == currentPage }) {
            annotations.remove(at: idx)
            persistAnnotations()
        }
    }

    public func clearPageAnnotations() {
        annotations.removeAll { $0.pageIndex == currentPage }
        persistAnnotations()
    }

    public func commitPendingText() {
        guard let pt = pendingTextLocation else { return }
        let trimmed = pendingTextDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let item = AnnotationItem(
                pageIndex: currentPage,
                kind: pendingTextIsSticky ? .stickyNote : .text,
                points: [pt],
                color: pendingTextIsSticky ? .stickyYellow : selectedColor,
                lineWidth: lineWidth,
                text: trimmed
            )
            addAnnotation(item)
        }
        pendingTextLocation = nil
        pendingTextDraft = ""
    }

    public func exportAnnotatedCopy() {
        guard let img = currentImage, let url = currentURL else { return }
        let rendered = ImageEngine.renderAnnotatedImage(baseImage: img, annotations: currentPageAnnotations)
        let baseName = url.deletingPathExtension().lastPathComponent
        ImageEngine.exportAnnotatedImage(rendered, suggestedName: "\(baseName)-annotated.tiff")
    }

    private func persistAnnotations() {
        guard let url = currentURL else { return }
        try? ImageEngine.saveAnnotations(annotations, for: url)
    }

    // MARK: - Animated GIF Playback

    private func startGIFPlayback() {
        guard let frames = gifFrames, frames.count > 1 else { return }
        gifFrameIndex = 0
        scheduleNextGIFFrame()
    }

    private func scheduleNextGIFFrame() {
        guard let frames = gifFrames, !frames.isEmpty else { return }
        let frame = frames[gifFrameIndex]
        currentImage = frame.image
        gifTimer?.invalidate()
        gifTimer = Timer.scheduledTimer(withTimeInterval: frame.delay, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self, let frames = self.gifFrames, !frames.isEmpty else { return }
                self.gifFrameIndex = (self.gifFrameIndex + 1) % frames.count
                self.scheduleNextGIFFrame()
            }
        }
    }

    private func stopGIFPlayback() {
        gifTimer?.invalidate()
        gifTimer = nil
        gifFrames = nil
    }

    private func showTemporaryStatus(_ message: String) {
        statusBanner = message
        statusTimer?.invalidate()
        statusTimer = Timer.scheduledTimer(withTimeInterval: 2.2, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.statusBanner = nil
            }
        }
    }
}
