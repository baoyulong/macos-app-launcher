import CoreGraphics
import LauncherCore

enum GridDensity: String, CaseIterable {
    case spacious, balanced, standard

    var grid: GridSize {
        switch self {
        case .spacious: GridSize(columns: 5, rows: 3)
        case .balanced: GridSize(columns: 6, rows: 4)
        case .standard: .standard
        }
    }

    var title: String {
        switch self {
        case .spacious: "宽松"
        case .balanced: "适中"
        case .standard: "紧凑"
        }
    }
}

struct CanvasMetrics: Equatable {
    var size: CGSize
    var density: GridDensity = .standard

    var gap: CGFloat { min(16, max(8, size.width * 0.01)) }
    var margin: CGFloat { min(105, max(24, size.width * 0.065)) }
    var headerY: CGFloat { min(72, max(37, size.height * 0.068)) }
    var footerY: CGFloat { size.height - min(54, max(33, size.height * 0.065)) }
    var board: CGRect {
        let top = max(86, headerY + min(75, size.height * 0.085))
        let bottom = min(137, max(117, size.height * 0.13))
        return CGRect(x: margin, y: top, width: max(1, size.width - margin * 2),
                      height: max(1, size.height - top - bottom))
    }

    var grid: GridSize {
        GridSize(columns: min(density.grid.columns, max(3, Int((board.width + gap) / (112 + gap)))),
                 rows: min(density.grid.rows, max(3, Int((board.height + gap) / (86 + gap)))))
    }

    var cell: CGSize {
        CGSize(width: max(1, (board.width - CGFloat(grid.columns - 1) * gap) / CGFloat(grid.columns)),
               height: max(1, (board.height - CGFloat(grid.rows - 1) * gap) / CGFloat(grid.rows)))
    }

    var step: CGSize { CGSize(width: cell.width + gap, height: cell.height + gap) }

    func rect(for location: GridLocation, span: GridSize = .single) -> CGRect {
        CGRect(x: board.minX + CGFloat(location.column) * step.width,
               y: board.minY + CGFloat(location.row) * step.height,
               width: CGFloat(span.columns) * step.width - gap,
               height: CGFloat(span.rows) * step.height - gap)
    }

    func slot(at point: CGPoint, page: Int, nearestOrigin: Bool = false) -> GridLocation {
        let dx = (point.x - board.minX) / step.width
        let dy = (point.y - board.minY) / step.height
        return GridLocation(page: page,
                            column: Int(nearestOrigin ? dx.rounded() : dx.rounded(.down)),
                            row: Int(nearestOrigin ? dy.rounded() : dy.rounded(.down)))
    }

    func pagerNumbers(count: Int, current: Int) -> [Int] {
        let head = max(0, min(count - 7, current - 3))
        return Array(head ..< min(head + 7, count))
    }

    func pageTarget(at point: CGPoint, count: Int, current: Int) -> Int? {
        if point.y >= board.minY && point.y <= board.maxY {
            if point.x < 25 && current > 0 { return current - 1 }
            if point.x > size.width - 25 && current < count - 1 { return current + 1 }
        }
        guard abs(point.y - footerY) <= 23 else { return nil }
        let numbers = pagerNumbers(count: count, current: current)
        let left = size.width / 2 - CGFloat(numbers.count + 2) * 44 / 2
        let index = Int(((point.x - left) / 44).rounded(.down))
        switch index {
        case 0: return current > 0 ? current - 1 : nil
        case 1 ... numbers.count: return numbers[index - 1]
        case numbers.count + 1: return current < count - 1 ? current + 1 : nil
        default: return nil
        }
    }
}

struct FolderMetrics {
    static let inlineListRowHeight: CGFloat = 39
    private static let expandedListRowHeight: CGFloat = 41

    let frame: CGRect
    let columns: Int
    let rows: Int
    let expanded: Bool
    var presentation: FolderPresentation = .icons

    var inset: CGFloat { expanded ? 22 : min(13, max(7, frame.width * 0.052)) }
    var headerHeight: CGFloat { expanded ? 48 : 36 }
    var footerHeight: CGFloat { expanded ? 38 : 0 }

    var header: CGRect {
        CGRect(x: frame.minX + inset, y: frame.minY + 5,
               width: max(1, frame.width - inset * 2), height: headerHeight)
    }

    var body: CGRect {
        CGRect(x: frame.minX + inset, y: header.maxY,
               width: max(1, frame.width - inset * 2),
               height: max(1, frame.maxY - header.maxY - footerHeight - inset))
    }

    var capacity: Int { columns * rows }
    var vertical: Bool { presentation == .list }
    var pageExtent: CGFloat { (vertical ? body.height : body.width) + 8 }
    private var listRowHeight: CGFloat { expanded ? Self.expandedListRowHeight : Self.inlineListRowHeight }
    private var listRowsThatFit: Int { max(1, Int(body.height / listRowHeight)) }

    func atOrigin() -> Self {
        FolderMetrics(frame: CGRect(origin: .zero, size: frame.size), columns: columns,
                      rows: rows, expanded: expanded, presentation: presentation)
    }

    func member(_ index: Int) -> CGRect {
        if vertical {
            let height = min(expanded ? 42 : 58, body.height / CGFloat(rows))
            let top = body.minY + min(14, max(0, (body.height - height * CGFloat(rows)) * 0.16))
            return CGRect(x: body.minX, y: top + CGFloat(index) * height, width: body.width, height: height)
        }
        let width = body.width / CGFloat(columns)
        let height = body.height / CGFloat(rows)
        return CGRect(x: body.minX + CGFloat(index % columns) * width,
                      y: body.minY + CGFloat(index / columns) * height,
                      width: width, height: height)
    }

    static func inline(in frame: CGRect, folder: AppFolder) -> FolderMetrics {
        let span = folder.size.grid
        let metrics = FolderMetrics(frame: frame, columns: span.columns, rows: span.rows, expanded: false,
                                    presentation: folder.presentation)
        guard metrics.vertical else { return metrics }
        return FolderMetrics(frame: frame, columns: 1, rows: metrics.listRowsThatFit, expanded: false, presentation: .list)
    }

    static func expanded(in canvas: CanvasMetrics, count: Int, presentation: FolderPresentation = .icons) -> FolderMetrics {
        let list = presentation == .list
        let columns = list ? 1 : min(4, max(1, count))
        let maximumHeight = max(210, canvas.size.height - 95)
        let width = min(list ? 488 : 715, max(240, canvas.size.width - 70), list ? 488 : CGFloat(columns) * 153 + 60)
        let rows: Int
        let height: CGFloat
        if list {
            let available = CGSize(width: width, height: maximumHeight)
            let panel = FolderMetrics(frame: CGRect(origin: .zero, size: available), columns: 1, rows: 1,
                                      expanded: true, presentation: .list)
            rows = min(panel.listRowsThatFit, max(1, count))
            let chromeHeight = maximumHeight - panel.body.height
            height = min(maximumHeight, chromeHeight + CGFloat(rows) * panel.listRowHeight)
        } else {
            rows = min(3, max(1, (count + columns - 1) / columns))
            height = min(maximumHeight, CGFloat(rows) * 114 + 100)
        }
        let frame = CGRect(x: (canvas.size.width - width) / 2, y: (canvas.size.height - height) / 2,
                           width: width, height: height)
        return FolderMetrics(frame: frame, columns: columns, rows: rows, expanded: true, presentation: presentation)
    }
}

struct AppLabelMetrics {
    let size: CGSize
    let insideFolder: Bool
    let presentation: FolderPresentation
    let inlineFolderSize: FolderSize?

    var spacing: CGFloat {
        if presentation == .list { return size.width < 108 ? 5 : 10 }
        return min(6, max(3, size.height * 0.045))
    }

    var showsTitle: Bool {
        guard inlineFolderSize != nil else { return true }
        return presentation == .list
            ? size.width >= 43 && size.height >= 17
            : size.width >= 25 && size.height >= 24
    }

    var fontSize: CGFloat {
        if presentation == .list {
            let preferred: CGFloat = size.width < 110 ? 11.5 : (size.height >= 50 ? 16 : 14)
            return inlineFolderSize == nil ? preferred : min(preferred, max(9, size.height * 0.59))
        }
        let preferred = min(insideFolder ? 16 : 18, max(12, 9 + size.width * 0.035))
        return inlineFolderSize == nil ? preferred : min(preferred, max(9, size.height * 0.29))
    }

    var iconSize: CGFloat {
        if presentation == .list {
            guard let inlineFolderSize else { return max(16, min(37, size.height - 8)) }
            // A change in page capacity can give each row more space as the folder shrinks.
            let fit = max(1, min(FolderMetrics.inlineListRowHeight - 8, size.height - 8, size.width * 0.29))
            return scaledIcon(fit, for: inlineFolderSize, weight: 0.6)
        }
        let preferred = min(insideFolder ? 119 : 136, size.width * 0.54 + 18, size.width * 0.75)
        guard let inlineFolderSize else { return max(20, min(preferred, size.height - 26)) }
        let titleSpace = showsTitle ? ceil(fontSize * 1.3) + spacing : 0
        let fit = max(1, min(preferred, size.height - titleSpace - 4))
        return scaledIcon(fit, for: inlineFolderSize, weight: 1)
    }

    private func scaledIcon(_ fit: CGFloat, for folder: FolderSize, weight: CGFloat) -> CGFloat {
        let fraction = CGFloat(folder.grid.capacity) / CGFloat(FolderSize.large.grid.capacity)
        let scale = 1 - (1 - fraction) * 0.36 * weight
        return max(min(16, fit), fit * scale)
    }
}

extension FolderResizeGrip {
    func handle(in frame: CGRect) -> CGRect {
        let width = min(frame.width / 3, horizontal == 0 ? 30 : (vertical == 0 ? 18 : 24))
        let height = min(frame.height / 3, vertical == 0 ? 30 : (horizontal == 0 ? 18 : 22))
        let x = frame.midX + CGFloat(horizontal) * (frame.width - width) / 2
        let y = frame.midY + CGFloat(vertical) * (frame.height - height) / 2
        return CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height)
    }
}

extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }
}
