import Foundation

public struct GridSize: Codable, Equatable, Sendable {
    public let columns: Int
    public let rows: Int

    public init(columns: Int, rows: Int) {
        self.columns = columns
        self.rows = rows
    }

    public var capacity: Int { columns * rows }
    public static let standard = GridSize(columns: 7, rows: 4)
    public static let single = GridSize(columns: 1, rows: 1)
}

public struct GridLocation: Codable, Hashable, Comparable, Sendable {
    public var page: Int
    public var column: Int
    public var row: Int

    public init(page: Int, column: Int, row: Int) {
        self.page = page
        self.column = column
        self.row = row
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.page, lhs.row, lhs.column) < (rhs.page, rhs.row, rhs.column)
    }
}

public enum FolderSize: String, Codable, CaseIterable, Sendable {
    case compact, twoByOne, threeByOne
    case vertical, square, threeByTwo
    case oneByThree, twoByThree, large

    public var grid: GridSize {
        switch self {
        case .compact: .single
        case .twoByOne: GridSize(columns: 2, rows: 1)
        case .threeByOne: GridSize(columns: 3, rows: 1)
        case .vertical: GridSize(columns: 1, rows: 2)
        case .square: GridSize(columns: 2, rows: 2)
        case .threeByTwo: GridSize(columns: 3, rows: 2)
        case .oneByThree: GridSize(columns: 1, rows: 3)
        case .twoByThree: GridSize(columns: 2, rows: 3)
        case .large: GridSize(columns: 3, rows: 3)
        }
    }

    public var title: String { "\(grid.columns)×\(grid.rows)" }

    public static func nearest(columns: Double, rows: Double) -> Self {
        allCases.min {
            $0.distance(columns: columns, rows: rows) < $1.distance(columns: columns, rows: rows)
        } ?? .compact
    }

    private func distance(columns: Double, rows: Double) -> Double {
        let width = Double(grid.columns) - columns
        let height = Double(grid.rows) - rows
        return width * width + height * height
    }
}

public enum FolderResizeGrip: CaseIterable, Hashable, Sendable {
    case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left

    public var horizontal: Int {
        switch self {
        case .topLeft, .left, .bottomLeft: -1
        case .topRight, .right, .bottomRight: 1
        case .top, .bottom: 0
        }
    }

    public var vertical: Int {
        switch self {
        case .topLeft, .top, .topRight: -1
        case .bottomLeft, .bottom, .bottomRight: 1
        case .left, .right: 0
        }
    }
}

public enum FolderPresentation: String, Codable, CaseIterable, Sendable {
    case icons, list

    public var title: String { self == .icons ? "图标" : "列表" }
}

public struct AppFolder: Codable, Equatable, Sendable {
    public var title: String
    public var size: FolderSize
    public var members: [String]
    public var presentation: FolderPresentation

    public init(title: String, size: FolderSize, members: [String], presentation: FolderPresentation = .icons) {
        self.title = title
        self.size = size
        self.members = members
        self.presentation = presentation
    }

    private enum CodingKeys: String, CodingKey { case title, size, members, presentation }

    public init(from decoder: any Decoder) throws {
        let data = try decoder.container(keyedBy: CodingKeys.self)
        title = try data.decode(String.self, forKey: .title)
        size = try data.decode(FolderSize.self, forKey: .size)
        members = try data.decode([String].self, forKey: .members)
        presentation = try data.decodeIfPresent(FolderPresentation.self, forKey: .presentation) ?? .icons
    }
}

public struct PlacedTile: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public var location: GridLocation
    public var folder: AppFolder?

    public init(id: String, location: GridLocation, folder: AppFolder? = nil) {
        self.id = id
        self.location = location
        self.folder = folder
    }

    public var span: GridSize { folder?.size.grid ?? .single }

    public func contains(_ cell: GridLocation) -> Bool {
        cell.page == location.page &&
            cell.column >= location.column && cell.column < location.column + span.columns &&
            cell.row >= location.row && cell.row < location.row + span.rows
    }

    public func overlaps(_ other: Self) -> Bool {
        location.page == other.location.page &&
            location.column < other.location.column + other.span.columns &&
            other.location.column < location.column + span.columns &&
            location.row < other.location.row + other.span.rows &&
            other.location.row < location.row + span.rows
    }

    fileprivate func fits(_ grid: GridSize) -> Bool {
        location.page >= 0 && location.column >= 0 && location.row >= 0 &&
            location.column <= grid.columns - span.columns && location.row <= grid.rows - span.rows
    }

    public func resizing(
        from grip: FolderResizeGrip, deltaColumns: Double, deltaRows: Double,
        previous: FolderSize?, in grid: GridSize
    ) -> (columns: Double, rows: Double, location: GridLocation, size: FolderSize)? {
        guard let folder, fits(grid), deltaColumns.isFinite, deltaRows.isFinite else { return nil }
        let startSize = folder.size.grid
        let lastSize = previous?.grid ?? startSize
        let width = Self.resizeAxis(
            start: location.column, length: startSize.columns, limit: grid.columns, direction: grip.horizontal,
            travel: deltaColumns, previous: lastSize.columns
        )
        let height = Self.resizeAxis(
            start: location.row, length: startSize.rows, limit: grid.rows, direction: grip.vertical,
            travel: deltaRows, previous: lastSize.rows
        )
        let location = GridLocation(page: location.page, column: width.origin, row: height.origin)
        return (width.live, height.live, location,
                FolderSize.nearest(columns: Double(width.snapped), rows: Double(height.snapped)))
    }

    private static func resizeAxis(
        start: Int, length: Int, limit: Int, direction: Int, travel: Double, previous: Int
    ) -> (live: Double, origin: Int, snapped: Int) {
        guard direction != 0 else { return (Double(length), start, length) }
        let end = start + length
        let available = min(3, direction < 0 ? end : limit - start)
        let live = min(Double(available), max(1, Double(length) + Double(direction) * travel))
        // Separate the expand and shrink thresholds so the preview stays steady near a grid line.
        let current = min(available, max(1, previous))
        let snapped = abs(live - Double(current)) < 0.57 ? current : Int(live.rounded())
        return (live, direction < 0 ? end - snapped : start, snapped)
    }
}

public struct LauncherLayout: Codable, Equatable, Sendable {
    public var tiles: [PlacedTile]
    public var pageCount: Int

    public init(tiles: [PlacedTile] = [], pageCount: Int = 1) {
        self.tiles = tiles
        self.pageCount = max(pageCount, (tiles.map(\.location.page).max() ?? -1) + 1, 1)
    }

    public func tile(_ id: String) -> PlacedTile? {
        tiles.first { $0.id == id }
    }

    public func validated(in grid: GridSize) -> Bool {
        guard (1...10_000).contains(pageCount) else { return false }
        var tileIDs = Set<String>()
        var appIDs = Set<String>()
        var occupied = Set<GridLocation>()
        for item in tiles {
            guard item.fits(grid), item.location.page < pageCount, tileIDs.insert(item.id).inserted else { return false }
            let apps = item.folder?.members ?? [item.id]
            guard !apps.isEmpty, apps.allSatisfy({ appIDs.insert($0).inserted }) else { return false }
            for row in item.location.row ..< item.location.row + item.span.rows {
                for column in item.location.column ..< item.location.column + item.span.columns {
                    guard occupied.insert(GridLocation(page: item.location.page, column: column, row: row)).inserted else {
                        return false
                    }
                }
            }
        }
        return true
    }

    public mutating func appendApplications(_ ids: [String], in grid: GridSize = .standard) {
        var known = Set(tiles.flatMap { $0.folder?.members ?? [$0.id] })
        let lastPage = pageCount - 1
        let lastSlot = tiles.filter { $0.location.page == lastPage }.map {
            ($0.location.row + $0.span.rows - 1) * grid.columns + $0.location.column + $0.span.columns
        }.max() ?? 0
        var slot = lastPage * grid.capacity + lastSlot
        for id in ids where known.insert(id).inserted {
            let location = Self.location(of: slot, in: grid)
            tiles.append(PlacedTile(id: id, location: location))
            pageCount = max(pageCount, location.page + 1)
            slot += 1
        }
    }

    public func movingTile(
        _ id: String, to location: GridLocation, size: FolderSize? = nil, in grid: GridSize
    ) -> Self? {
        guard let original = tile(id) else { return nil }
        var moving = original
        moving.location = location
        if let size { moving.folder?.size = size }
        if moving == original { return self }
        return placing([moving], in: grid)
    }

    public func resizingFolder(_ id: String, to size: FolderSize, in grid: GridSize) -> Self? {
        let target = size.grid
        guard let original = tile(id), let folder = original.folder, original.fits(grid),
              target.columns <= grid.columns, target.rows <= grid.rows else { return nil }
        if size == folder.size { return self }
        let start = original.location
        let fixedFolders = tiles.filter { $0.id != id && $0.location.page == start.page && $0.folder != nil }
        let columns = max(0, start.column - target.columns + 1) ...
            min(grid.columns - target.columns, start.column + original.span.columns - 1)
        let rows = max(0, start.row - target.rows + 1) ...
            min(grid.rows - target.rows, start.row + original.span.rows - 1)
        var candidate = original
        candidate.folder?.size = size
        var nearest: (location: GridLocation, distance: Int, rows: Int)?
        for row in rows {
            for column in columns {
                candidate.location = GridLocation(page: start.page, column: column, row: row)
                guard !fixedFolders.contains(where: candidate.overlaps) else { continue }
                let rowTravel = abs(start.row - row)
                let distance = abs(start.column - column) + rowTravel
                if let nearest, (nearest.distance, nearest.rows) <= (distance, rowTravel) { continue }
                nearest = (candidate.location, distance, rowTravel)
            }
        }
        return nearest.flatMap { movingTile(id, to: $0.location, size: size, in: grid) }
    }

    public func movingApp(_ id: String, to location: GridLocation, in grid: GridSize) -> Self? {
        movingApps([id], to: location, in: grid)
    }

    public func movingApp(_ id: String, into folderID: String, before member: String? = nil) -> Self? {
        movingApps([id], into: folderID, before: member)
    }

    public func movingApps(_ ids: [String], to location: GridLocation, in grid: GridSize) -> Self? {
        guard location.page <= pageCount, location.page >= 0,
              (0..<grid.columns).contains(location.column), (0..<grid.rows).contains(location.row),
              let remaining = removingApps(ids) else { return nil }
        if ids.count == 1, let id = ids.first, tile(id)?.location == location { return self }
        let folders = remaining.tiles.filter { $0.folder != nil }
        guard !folders.contains(where: { $0.contains(location) }) else { return nil }
        var slot = location.page * grid.capacity + location.row * grid.columns + location.column
        var moved: [PlacedTile] = []
        for id in ids {
            var cell: GridLocation
            repeat {
                cell = Self.location(of: slot, in: grid)
                slot += 1
            } while folders.contains(where: { $0.contains(cell) })
            moved.append(PlacedTile(id: id, location: cell))
        }
        return remaining.placing(moved, in: grid)
    }

    public func movingApps(_ ids: [String], into folderID: String, before member: String? = nil) -> Self? {
        guard let destination = tile(folderID)?.folder,
              var result = removingApps(ids, keepingFolder: folderID),
              let index = result.tiles.firstIndex(where: { $0.id == folderID }),
              var updated = result.tiles[index].folder else { return nil }
        let selected = Set(ids)
        let oldAnchor = member.flatMap { destination.members.firstIndex(of: $0) }
        let anchor = oldAnchor.flatMap { start in destination.members[start...].first { !selected.contains($0) } }
        let insertion = anchor.flatMap { updated.members.firstIndex(of: $0) } ?? updated.members.endIndex
        updated.members.insert(contentsOf: ids, at: insertion)
        result.tiles[index].folder = updated
        return result
    }

    public func grouping(_ id: String, with targetID: String, folderID: String) -> Self? {
        groupingApps([id], with: targetID, folderID: folderID)
    }

    public func groupingApps(_ ids: [String], with targetID: String, folderID: String) -> Self? {
        guard !ids.isEmpty, tile(folderID) == nil, let target = tile(targetID), target.folder == nil,
              var result = removingApps([targetID] + ids) else { return nil }
        let folder = AppFolder(title: "新文件夹", size: .compact, members: [targetID] + ids)
        result.tiles.append(PlacedTile(id: folderID, location: target.location, folder: folder))
        return result
    }

    public func groupingApps(_ ids: [String], folderID: String, at location: GridLocation, in grid: GridSize) -> Self? {
        guard ids.count > 1, tile(folderID) == nil, (0...pageCount).contains(location.page),
              let result = removingApps(ids) else { return nil }
        let folder = AppFolder(title: "新文件夹", size: .compact, members: ids)
        return result.placing([PlacedTile(id: folderID, location: location, folder: folder)], in: grid)
    }

    public func renamedFolder(_ id: String, title: String) -> Self? {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        return editingFolder(id) { $0.title = title }
    }

    public func presentingFolder(_ id: String, as presentation: FolderPresentation) -> Self? {
        editingFolder(id) { $0.presentation = presentation }
    }

    public func projected(on grid: GridSize) -> Self {
        guard grid != .standard, grid.columns >= 3, grid.rows >= 3 else { return self }
        var projected = LauncherLayout()
        var firstPage = 0
        let grouped = Dictionary(grouping: tiles, by: \.location.page)
        for logicalPage in 0 ..< pageCount {
            let original = (grouped[logicalPage] ?? []).sorted { $0.location < $1.location }
            if original.allSatisfy({ $0.fits(grid) }) {
                projected.tiles += original.map { tile in
                    var mapped = tile
                    mapped.location.page = firstPage
                    return mapped
                }
                firstPage += 1
                continue
            }
            var lastPage = firstPage
            var occupied: [PlacedTile] = []
            for var tile in original {
                var slot = firstPage * grid.capacity
                repeat {
                    tile.location = Self.location(of: slot, in: grid)
                    slot += 1
                } while !tile.fits(grid) || occupied.contains(where: { $0.overlaps(tile) })
                lastPage = max(lastPage, tile.location.page)
                occupied.append(tile)
            }
            projected.tiles.append(contentsOf: occupied)
            firstPage = lastPage + 1
        }
        projected.pageCount = firstPage
        return projected
    }

    private func editingFolder(_ id: String, update: (inout AppFolder) -> Void) -> Self? {
        guard let index = tiles.firstIndex(where: { $0.id == id }), var folder = tiles[index].folder else { return nil }
        var result = self
        update(&folder)
        result.tiles[index].folder = folder
        return result
    }

    private func removingApps(_ ids: [String], keepingFolder: String? = nil) -> Self? {
        let selected = Set(ids)
        guard !selected.isEmpty, selected.count == ids.count else { return nil }
        var found = Set<String>()
        let remaining = tiles.compactMap { original -> PlacedTile? in
            if var folder = original.folder {
                folder.members.removeAll { id in
                    guard selected.contains(id) else { return false }
                    found.insert(id)
                    return true
                }
                guard !folder.members.isEmpty || original.id == keepingFolder else { return nil }
                var tile = original
                tile.folder = folder
                return tile
            }
            if selected.contains(original.id) {
                found.insert(original.id)
                return nil
            }
            return original
        }
        guard found == selected else { return nil }
        return Self(tiles: remaining, pageCount: pageCount)
    }

    private func placing(_ items: [PlacedTile], in grid: GridSize) -> Self? {
        guard let firstPage = items.first?.location.page, firstPage <= pageCount,
              items.allSatisfy({ $0.fits(grid) }) else { return nil }
        let ids = Set(items.map(\.id))
        let others = tiles.filter { !ids.contains($0.id) }
        let overlaps = others.filter { other in items.contains(where: { $0.overlaps(other) }) }
        guard overlaps.allSatisfy({ $0.folder == nil }) else { return nil }
        let displacedIDs = Set(overlaps.map(\.id))
        var result = Self(tiles: others.filter { !displacedIDs.contains($0.id) } + items, pageCount: pageCount)
        var slot = firstPage * grid.capacity
        for var displaced in overlaps.sorted(by: { $0.location < $1.location }) {
            repeat {
                displaced.location = Self.location(of: slot, in: grid)
                slot += 1
            } while result.tiles.contains(where: { $0.overlaps(displaced) })
            result.tiles.append(displaced)
            result.pageCount = max(result.pageCount, displaced.location.page + 1)
        }
        return result
    }

    private static func location(of slot: Int, in grid: GridSize) -> GridLocation {
        GridLocation(page: slot / grid.capacity, column: slot % grid.columns, row: slot % grid.capacity / grid.columns)
    }
}
