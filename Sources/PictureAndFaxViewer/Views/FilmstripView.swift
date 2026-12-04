import SwiftUI

/// Horizontal filmstrip thumbnail bar showing all pictures in the current folder
/// for instant visual switching.
struct FilmstripView: View {
    @ObservedObject var viewModel: ViewerViewModel

    private let thumbWidth: CGFloat = 68
    private let thumbHeight: CGFloat = 52

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 8) {
                    ForEach(Array(viewModel.folderFiles.enumerated()), id: \.element) { index, url in
                        let isSelected = (index == viewModel.currentIndex)
                        FilmstripThumbnailCell(
                            url: url,
                            image: viewModel.thumbnails[url],
                            isSelected: isSelected,
                            width: thumbWidth,
                            height: thumbHeight
                        ) {
                            viewModel.selectPicture(at: index)
                        }
                        .id(url)
                        .onAppear {
                            viewModel.loadThumbnailIfNeeded(for: url)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            .frame(height: thumbHeight + 16)
            .background(Color(red: 0.11, green: 0.12, blue: 0.15).opacity(0.92))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.28), radius: 6, x: 0, y: 2)
            .padding(.horizontal, 20)
            .onChange(of: viewModel.currentIndex) { _, _ in
                if let url = viewModel.currentURL {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        proxy.scrollTo(url, anchor: .center)
                    }
                }
            }
            .onAppear {
                if let url = viewModel.currentURL {
                    proxy.scrollTo(url, anchor: .center)
                }
            }
        }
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
