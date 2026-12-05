import SwiftUI

/// Interactive annotation overlay rendered directly over the image in normalized [0, 1] coordinates.
struct AnnotationOverlayView: View {
    @ObservedObject var viewModel: ViewerViewModel
    let displaySize: CGSize

    @State private var activePoints: [NormalizedPoint] = []
    @State private var isDrawing: Bool = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { context, size in
                for item in viewModel.currentPageAnnotations {
                    draw(item: item, in: &context, size: size)
                }
                if isDrawing, let preview = buildPreviewItem() {
                    draw(item: preview, in: &context, size: size)
                }
            }
            .frame(width: displaySize.width, height: displaySize.height)

            // Render text & sticky note overlays
            ForEach(viewModel.currentPageAnnotations.filter { $0.kind == .text || $0.kind == .stickyNote }) { item in
                if let pt = item.points.first {
                    let pos = pt.toCGPoint(in: displaySize)
                    Text(item.text)
                        .font(.system(size: max(11, 14 * (displaySize.width / 800.0)), weight: .medium))
                        .foregroundColor(item.kind == .stickyNote ? .black : item.color.swiftUIColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            Group {
                                if item.kind == .stickyNote {
                                    RoundedRectangle(cornerRadius: 2)
                                        .fill(CodableColor.stickyYellow.swiftUIColor)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 2)
                                                .stroke(Color.black.opacity(0.35), lineWidth: 1)
                                        )
                                        .shadow(color: .black.opacity(0.2), radius: 2, x: 1, y: 2)
                                } else {
                                    Color.clear
                                }
                            }
                        )
                        .position(x: pos.x + 40, y: pos.y + 14)
                }
            }
        }
        .frame(width: displaySize.width, height: displaySize.height)
        .contentShape(Rectangle())
        .gesture(annotationDragGesture)
        .allowsHitTesting(viewModel.showAnnotationToolbar && viewModel.selectedTool != .select)
    }

    private var annotationDragGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard displaySize.width > 0, displaySize.height > 0 else { return }
                let norm = NormalizedPoint(
                    x: min(max(0, value.location.x / displaySize.width), 1),
                    y: min(max(0, value.location.y / displaySize.height), 1)
                )

                if viewModel.selectedTool == .text || viewModel.selectedTool == .stickyNote {
                    return
                }

                if !isDrawing {
                    isDrawing = true
                    activePoints = [norm]
                } else {
                    switch viewModel.selectedTool {
                    case .freehand, .highlighter:
                        if let last = activePoints.last {
                            let dist = hypot(norm.x - last.x, norm.y - last.y)
                            if dist > 0.0025 {
                                activePoints.append(norm)
                            }
                        } else {
                            activePoints.append(norm)
                        }
                    case .line, .rectangle, .redaction:
                        if activePoints.count == 1 {
                            activePoints.append(norm)
                        } else if activePoints.count >= 2 {
                            activePoints[1] = norm
                        }
                    default:
                        break
                    }
                }
            }
            .onEnded { value in
                guard displaySize.width > 0, displaySize.height > 0 else { return }
                let norm = NormalizedPoint(
                    x: min(max(0, value.location.x / displaySize.width), 1),
                    y: min(max(0, value.location.y / displaySize.height), 1)
                )

                if viewModel.selectedTool == .text || viewModel.selectedTool == .stickyNote {
                    viewModel.pendingTextLocation = norm
                    viewModel.pendingTextIsSticky = (viewModel.selectedTool == .stickyNote)
                    viewModel.pendingTextDraft = ""
                    return
                }

                if let item = buildPreviewItem() {
                    viewModel.addAnnotation(item)
                }
                isDrawing = false
                activePoints = []
            }
    }

    private func buildPreviewItem() -> AnnotationItem? {
        guard !activePoints.isEmpty else { return nil }
        let kind: AnnotationItem.Kind
        var color = viewModel.selectedColor

        switch viewModel.selectedTool {
        case .freehand:
            kind = .freehand
        case .highlighter:
            kind = .highlighter
            color = .classicYellowHighlight
        case .line:
            kind = .line
        case .rectangle:
            kind = .rectangle
        case .redaction:
            kind = .redaction
            color = .classicBlack
        default:
            return nil
        }

        return AnnotationItem(
            pageIndex: viewModel.currentPage,
            kind: kind,
            points: activePoints,
            color: color,
            lineWidth: viewModel.lineWidth
        )
    }

    private func draw(item: AnnotationItem, in context: inout GraphicsContext, size: CGSize) {
        let scale = max(0.6, min(size.width, size.height) / 800.0)
        let strokeW = item.lineWidth * scale

        switch item.kind {
        case .freehand, .highlighter:
            guard item.points.count >= 2 else { return }
            var path = Path()
            path.move(to: item.points[0].toCGPoint(in: size))
            for p in item.points.dropFirst() {
                path.addLine(to: p.toCGPoint(in: size))
            }
            let width = item.kind == .highlighter ? strokeW * 4.5 : strokeW
            context.stroke(
                path,
                with: .color(item.color.swiftUIColor),
                style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
            )

        case .line:
            guard item.points.count >= 2 else { return }
            var path = Path()
            path.move(to: item.points[0].toCGPoint(in: size))
            path.addLine(to: item.points[1].toCGPoint(in: size))
            context.stroke(
                path,
                with: .color(item.color.swiftUIColor),
                style: StrokeStyle(lineWidth: strokeW, lineCap: .round)
            )

        case .rectangle:
            let norm = item.normalizedBounds
            let rect = CGRect(
                x: norm.origin.x * size.width,
                y: norm.origin.y * size.height,
                width: norm.width * size.width,
                height: norm.height * size.height
            )
            context.stroke(
                Path(rect),
                with: .color(item.color.swiftUIColor),
                lineWidth: strokeW
            )

        case .redaction:
            let norm = item.normalizedBounds
            let rect = CGRect(
                x: norm.origin.x * size.width,
                y: norm.origin.y * size.height,
                width: norm.width * size.width,
                height: norm.height * size.height
            )
            context.fill(Path(rect), with: .color(item.color.swiftUIColor))

        case .text, .stickyNote:
            break // Rendered as SwiftUI views above for crisp typography
        }
    }
}
