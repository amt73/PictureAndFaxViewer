import SwiftUI

private enum FilmstripEntry: Identifiable, Equatable {
    case folder(URL)
    case image(index: Int, url: URL)

    var id: String {
        switch self {
        case .folder(let url): return "folder:\(url.path)"
        case .image(_, let url): return "image:\(url.path)"
        }
    }
}

/// Windowed horizontal filmstrip showing parent navigation, subfolders, and photos
/// with side arrow buttons so large directories stay clean and uncluttered.
struct FilmstripView: View {
    @ObservedObject var viewModel: ViewerViewModel

    @State private var windowStart: Int = 0

    private let cellWidth: CGFloat = 72
    private let cellHeight: CGFloat = 54
    private let cellSpacing: CGFloat = 8

    private var entries: [FilmstripEntry] {
        var list: [FilmstripEntry] = []
        for folder in viewModel.subfolders {
            list.append(.folder(folder))
        }
        for (idx, file) in viewModel.folderFiles.enumerated() {
            list.append(.image(index: idx, url: file))
        }
        return list
    }

    var body: some View {
        GeometryReader { geo in
            // Reserve space for Up button (~54px), Left/Right arrows (~56px), and padding
            let usableWidth = max(cellWidth, geo.size.width - 150)
            let maxVisible = max(2, Int((usableWidth + cellSpacing) / (cellWidth + cellSpacing)))
            let all = entries
            let clampedStart = min(windowStart, max(0, all.count - maxVisible))
            let endIdx = min(all.count, clampedStart + maxVisible)
            let visibleSlice = clampedStart < endIdx ? Array(all[clampedStart..<endIdx]) : []

            HStack(spacing: 6) {
                // Up to Parent Directory button
                Button {
                    windowStart = 0
                    viewModel.goToParentFolder()
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "arrow.up.doc")
                            .font(.system(size: 15, weight: .medium))
                        Text("..")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    }
                    .foregroundColor(viewModel.canGoToParentFolder ? .primary : .secondary.opacity(0.4))
                    .frame(width: 44, height: cellHeight)
                    .background(
                        RoundedRectangle(cornerRadius: 5)
                            .fill(Color.white.opacity(viewModel.canGoToParentFolder ? 0.08 : 0.03))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5)
                            .stroke(Color.white.opacity(0.14), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .disabled(!viewModel.canGoToParentFolder)
                .help(viewModel.currentFolder?.deletingLastPathComponent().path ?? "Parent Folder")

                // Left Carousel Arrow
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        windowStart = max(0, clampedStart - 1)
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(clampedStart > 0 ? .primary : .secondary.opacity(0.35))
                        .frame(width: 24, height: cellHeight)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.05)))
                }
                .buttonStyle(.plain)
                .disabled(clampedStart <= 0)
                .help("Show Previous Items")

                // Windowed Items (Subfolders + Photos)
                HStack(spacing: cellSpacing) {
                    ForEach(visibleSlice) { entry in
                        switch entry {
                        case .folder(let folderURL):
                            FilmstripFolderCell(
                                url: folderURL,
                                width: cellWidth,
                                height: cellHeight
                            ) {
                                windowStart = 0
                                viewModel.openURL(folderURL)
                            }
                        case .image(let index, let fileURL):
                            let isSelected = (index == viewModel.currentIndex)
                            FilmstripThumbnailCell(
                                url: fileURL,
                                image: viewModel.thumbnails[fileURL],
                                isSelected: isSelected,
                                width: cellWidth,
                                height: cellHeight
                            ) {
                                viewModel.selectPicture(at: index)
                            }
                            .onAppear {
                                viewModel.loadThumbnailIfNeeded(for: fileURL)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .center)

                // Right Carousel Arrow
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        windowStart = min(max(0, all.count - maxVisible), clampedStart + 1)
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(endIdx < all.count ? .primary : .secondary.opacity(0.35))
                        .frame(width: 24, height: cellHeight)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.05)))
                }
                .buttonStyle(.plain)
                .disabled(endIdx >= all.count)
                .help("Show Next Items")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color(red: 0.11, green: 0.12, blue: 0.15).opacity(0.92))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.28), radius: 6, x: 0, y: 2)
            .padding(.horizontal, 16)
            .onChange(of: viewModel.currentIndex) { _, newIndex in
                let targetEntryIndex = viewModel.subfolders.count + newIndex
                if targetEntryIndex < clampedStart {
                    windowStart = targetEntryIndex
                } else if targetEntryIndex >= clampedStart + maxVisible {
                    windowStart = max(0, targetEntryIndex - maxVisible + 1)
                }
            }
            .onChange(of: viewModel.currentFolder) { _, _ in
                let targetEntryIndex = viewModel.subfolders.count + viewModel.currentIndex
                if targetEntryIndex >= maxVisible {
                    windowStart = max(0, targetEntryIndex - maxVisible + 1)
                } else {
                    windowStart = 0
                }
            }
        }
        .frame(height: cellHeight + 16)
    }
}

private struct FilmstripFolderCell: View {
    let url: URL
    let width: CGFloat
    let height: CGFloat
    let onOpen: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: onOpen) {
            VStack(spacing: 3) {
                Image(systemName: "folder.fill")
                    .font(.system(size: 20))
                    .foregroundColor(Color(red: 0.95, green: 0.77, blue: 0.30))
                Text(url.lastPathComponent)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.horizontal, 4)
            }
            .frame(width: width, height: height)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(Color.white.opacity(isHovering ? 0.12 : 0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .stroke(isHovering ? Color.white.opacity(0.45) : Color.white.opacity(0.14), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovering = hovering
        }
        .help("Open Folder: \(url.lastPathComponent)")
    }
}

private struct FilmstripThumbnailCell: View {
    let url: URL
    let image: NSImage?
    let isSelected: Bool
    let width: CGFloat
    let height: CGFloat
    let onSelect: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: onSelect) {
            ZStack {
                RoundedRectangle(cornerRadius: 5)
                    .fill(Color.black.opacity(0.45))

                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: width, height: height)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                } else {
                    Image(systemName: "photo")
                        .font(.system(size: 16))
                        .foregroundColor(.secondary.opacity(0.5))
                }
            }
            .frame(width: width, height: height)
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .stroke(
                        isSelected
                            ? Color.accentColor
                            : (isHovering ? Color.white.opacity(0.45) : Color.white.opacity(0.14)),
                        lineWidth: isSelected ? 2.5 : 1
                    )
            )
            .scaleEffect(isSelected ? 1.04 : 1.0)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovering = hovering
        }
        .help(url.lastPathComponent)
    }
}
