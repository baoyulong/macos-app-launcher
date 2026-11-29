import CoreGraphics
import Foundation
import LauncherCore

@main
struct LayoutChecks {
    static func main() throws {
        let grid = GridSize.standard
        func at(_ column: Int, _ row: Int, _ page: Int = 0) -> GridLocation {
            GridLocation(page: page, column: column, row: row)
        }
        func app(_ id: String, _ column: Int, _ row: Int, _ page: Int = 0) -> PlacedTile {
            PlacedTile(id: id, location: at(column, row, page))
        }
        let work = PlacedTile(id: "work", location: at(0, 1), folder: AppFolder(
            title: "工作", size: .large, members: ["notes", "pages", "mail"]
        ))
        let studio = PlacedTile(id: "studio", location: at(3, 1), folder: AppFolder(
            title: "创作", size: .square, members: ["preview", "capture"]
        ))
        let tools = PlacedTile(id: "tools", location: at(5, 1), folder: AppFolder(
            title: "工具", size: .vertical, members: ["terminal", "activity"]
        ))
        let original = LauncherLayout(tiles: [
            work, studio, tools, app("browser", 0, 0), app("calendar", 1, 0), app("photos", 2, 0),
            app("finder", 6, 3), app("settings", 0, 0, 1)
        ])
        try require(original.validated(in: grid), "Initial layout")
        let shifted = try requireValue(original.movingTile("work", to: at(0, 0), in: grid), "Move across occupied cells")
        try require(shifted.validated(in: grid), "No collisions after displacement")
        try require(shifted.tile("browser")?.location == at(3, 0), "Displaced apps take the next free slots in order")
        try require(shifted.tile("finder")?.location == original.tile("finder")?.location, "Uncovered apps keep their place")
        try require(shifted.tile("studio") == studio && shifted.tile("tools") == tools, "Other folders stay fixed")
        try require(original.movingTile("work", to: at(1, 1), in: grid) == nil, "Folder collisions reject the move")
        try require(original.movingTile("tools", to: at(5, 1), size: .large, in: grid) == nil, "Dimensions respect page bounds")
        try require(original.movingTile("work", to: at(0, 1), in: grid) == original, "No-op drag keeps stable order")

        var packed = LauncherLayout(tiles: [studio] + (0..<grid.capacity).map {
            app("packed-\($0)", $0 % grid.columns, $0 / grid.columns, 1)
        })
        packed = try requireValue(packed.movingTile("studio", to: at(0, 0, 1), in: grid), "Cross-page drag")
        try require(packed.validated(in: grid) && packed.pageCount == 3, "Displaced apps overflow to a new page")
        try require(packed.tiles.filter { $0.location.page == 2 }.count == 4, "Only overlapped apps overflow")

        let small = GridSize(columns: 4, rows: 3)
        let projected = original.projected(on: small)
        try require(projected.validated(in: small), "Compact displays reflow without breaking folders")
        try require(projected.tile("work")?.span == work.span, "Large folder stays intact on compact displays")
        try require(original.tile("work") == work, "Projection never mutates the saved arrangement")
        let smallerLayout = LauncherLayout(tiles: [app("one", 0, 0), app("spaced", 3, 1)])
        try require(smallerLayout.projected(on: small) == smallerLayout, "Changing density keeps placements that fit")

        let reordered = try requireValue(original.movingApp("mail", into: "work", before: "notes"), "Folder member drag")
        try require(reordered.tile("work")?.folder?.members == ["mail", "notes", "pages"], "Reorder preserves membership")
        let extracted = try requireValue(reordered.movingApp("terminal", to: at(6, 0), in: grid), "Drag out of a folder")
        try require(extracted.tile("terminal")?.location == at(6, 0) &&
                    extracted.tile("tools")?.folder?.members == ["activity"], "App leaves its source group")
        let emptied = try requireValue(extracted.movingApp("activity", into: "studio"), "Move the last member")
        try require(emptied.tile("tools") == nil && emptied.validated(in: grid), "Empty folder disappears")
        let grouped = try requireValue(original.grouping("calendar", with: "browser", folderID: "new"), "Create by overlap")
        try require(grouped.tile("new")?.folder?.members == ["browser", "calendar"] &&
                    grouped.tile("new")?.folder?.size == .compact && grouped.validated(in: grid), "Grouping is one transaction")

        let batch = try requireValue(original.movingApps(["browser", "calendar", "terminal"], to: at(6, 3), in: grid),
                                     "Batch move across page boundary")
        try require(batch.tile("browser")?.location == at(6, 3) &&
                    batch.tile("calendar")?.location == at(0, 0, 1) &&
                    batch.tile("terminal")?.location == at(1, 0, 1), "Batch move preserves selected order across pages")
        try require(batch.tile("tools")?.folder?.members == ["activity"] && batch.validated(in: grid),
                    "Batch move frees source placements and reflows displaced apps")
        try require(original.movingApps(["browser", "terminal"], to: at(0, 1), in: grid) == nil,
                    "A batch drop cannot overwrite a folder")
        try require(original.movingApps(["browser", "browser"], to: at(6, 3), in: grid) == nil,
                    "Duplicate selection cannot create duplicate placements")
        let filled = try requireValue(original.movingApps(["terminal", "activity", "photos"], into: "tools", before: "terminal"),
                                      "Batch reorders all members alongside a loose app")
        try require(filled.tile("tools")?.folder?.members == ["terminal", "activity", "photos"] &&
                    filled.validated(in: grid), "Destination folder stays present while its members are moved")
        let batchFolder = try requireValue(original.groupingApps(["browser", "calendar", "terminal"],
                          folderID: "batch-folder", at: at(0, 0), in: grid), "Create folder from a selection")
        try require(batchFolder.tile("batch-folder")?.folder?.members == ["browser", "calendar", "terminal"] &&
                    batchFolder.validated(in: grid), "Batch grouping saves each selected app exactly once")

        var updated = original
        updated.appendApplications(["notes", "browser", "new-app"])
        try require(updated.tiles.count == original.tiles.count + 1, "Refresh skips IDs already in folders")
        try require(updated.tile("new-app")?.location == at(1, 0, 1), "New app appends at the last page")
        let encoded = try JSONEncoder().encode(updated)
        try require(JSONDecoder().decode(LauncherLayout.self, from: encoded) == updated, "Layout round-trip")
        let legacy = Data(#"{"title":"工作","size":"large","members":["notes","pages"]}"#.utf8)
        try require(JSONDecoder().decode(AppFolder.self, from: legacy).presentation == .icons, "Existing folders decode using icon mode")
        let listLayout = try requireValue(updated.presentingFolder("work", as: .list), "Per-folder list style")
        let listSnapshot = try JSONEncoder().encode(listLayout)
        try require(JSONDecoder().decode(LauncherLayout.self, from: listSnapshot).tile("work")?.folder?.presentation == .list,
                    "Folder presentation survives a save and reload")
        try require(listLayout.tile("work")?.location == updated.tile("work")?.location, "Changing folder style keeps its grid anchor")

        try require(FolderSize.allCases.map(\.title) == ["1×1", "2×1", "3×1", "1×2", "2×2", "3×2", "1×3", "2×3", "3×3"],
                    "All width and height combinations are available")
        for size in FolderSize.allCases {
            try require(FolderSize.nearest(columns: Double(size.grid.columns), rows: Double(size.grid.rows)) == size,
                        "Resize snaps to \(size.title)")
            let encodedSize = try JSONEncoder().encode(size)
            try require(JSONDecoder().decode(FolderSize.self, from: encodedSize) == size,
                        "Folder size \(size.title) survives a save and reload")
        }
        try require([FolderSize.compact, .vertical, .square, .large].map(\.rawValue) == ["compact", "vertical", "square", "large"],
                    "Existing sizes retain their saved identifiers")

        let narrower = try requireValue(work.resizing(from: .right, deltaColumns: -0.8, deltaRows: 1.5,
                                        previous: nil, in: grid), "Resize the right edge only")
        try require(narrower.size == .twoByThree && narrower.location == work.location && narrower.rows == 3 &&
                    abs(narrower.columns - 2.2) < 0.001, "Width follows the pointer while height stays fixed")
        let shorter = work.resizing(from: .bottom, deltaColumns: -1.5, deltaRows: -0.8, previous: nil, in: grid)
        try require(shorter?.size == .threeByTwo && shorter?.location == work.location && shorter?.columns == 3,
                    "The bottom edge changes height independently")
        let corner = work.resizing(from: .topLeft, deltaColumns: 0.8, deltaRows: 1.8, previous: nil, in: grid)
        try require(corner?.size == .twoByOne && corner?.location == at(1, 3),
                    "Top-left resize keeps the opposite corner fixed")
        let boundary = work.resizing(from: .bottomRight, deltaColumns: 12, deltaRows: 12, previous: nil, in: grid)
        try require(boundary?.size == .large && boundary?.columns == 3 && boundary?.rows == 3,
                    "Live resizing honors the page bounds and maximum dimensions")
        let minimum = work.resizing(from: .bottomRight, deltaColumns: -12, deltaRows: -12, previous: nil, in: grid)
        try require(minimum?.size == .compact && minimum?.columns == 1 && minimum?.rows == 1,
                    "Live resizing cannot cross the opposite edge or collapse")
        let unchanged = work.resizing(from: .right, deltaColumns: -0.52, deltaRows: 0, previous: .large, in: grid)
        let stayedNarrow = work.resizing(from: .right, deltaColumns: -0.48, deltaRows: 0, previous: .twoByThree, in: grid)
        try require(unchanged?.size == .large && stayedNarrow?.size == .twoByThree,
                    "Small pointer movement around a snap point does not toggle dimensions")

        var edgeFolder = tools
        edgeFolder.location = at(6, 2, 1)
        let edgeLayout = LauncherLayout(tiles: [edgeFolder, work, app("displaced", 4, 1, 1)])
        let grown = try requireValue(edgeLayout.resizingFolder("tools", to: .large, in: grid), "Grow near a corner")
        try require(grown.tile("tools")?.location == at(4, 1, 1) && grown.tile("tools")?.folder?.size == .large &&
                    grown.tile("work") == work && grown.tile("displaced")?.location != at(4, 1, 1) && grown.validated(in: grid),
                    "Preset resizing chooses a nearby anchor on the same page and moves only covered apps")
        let expanded = try requireValue(original.resizingFolder("tools", to: .twoByThree, in: grid), "Grow in place")
        try require(expanded.tile("tools")?.location == tools.location && expanded.tile("studio") == studio,
                    "Preset resizing prefers the original anchor when it fits")
        try require(original.resizingFolder("studio", to: .threeByTwo, in: grid) == nil,
                    "Preset resizing cannot replace other folders or move to a distant position")

        let terms = SearchTerms(names: ["系统设置", "System Settings"])
        try require(terms.rank(for: SearchTerms.normalize("系统设置")) == 0, "Chinese exact search")
        try require(terms.rank(for: SearchTerms.normalize("system se")) == 1, "English prefix")
        try require(terms.rank(for: SearchTerms.normalize("xi tong she zhi")) == 2, "Pinyin search")
        try require(terms.rank(for: SearchTerms.normalize("xtsz")) == 2, "Pinyin initials")
        try checkListCapacity()
        print("Layout, folder metrics, and search checks passed.")
    }

    private static func checkListCapacity() throws {
        var folder = AppFolder(title: "创作", size: .square, members: ["preview"], presentation: .list)
        let roomyFrame = CGRect(x: 10, y: 20, width: 500, height: 570)
        let roomy = FolderMetrics.inline(in: roomyFrame, folder: folder)
        try require(roomy.columns == 1 && roomy.capacity == 13, "A tall 2×2 list fills the available height")
        try require(roomy.member(12).maxY <= roomy.body.maxY + 0.001, "The last visible row stays inside the folder")

        let shortFrame = CGRect(x: 10, y: 20, width: 500, height: 220)
        let short = FolderMetrics.inline(in: shortFrame, folder: folder)
        try require(short.capacity == 4, "A shorter list has fewer rows at the same width")
        let compact = FolderMetrics.inline(in: CGRect(x: 0, y: 0, width: 100, height: 64), folder: folder)
        try require(compact.capacity == 1 && compact.member(0).maxY <= compact.body.maxY,
                    "A compact list still fits one row")
        folder.presentation = .icons
        try require(FolderMetrics.inline(in: roomyFrame, folder: folder).capacity == 4, "A 2×2 icon folder keeps its four slots")

        let desktop = CanvasMetrics(size: CGSize(width: 2560, height: 1440))
        let expanded = FolderMetrics.expanded(in: desktop, count: 50, presentation: .list)
        try require(expanded.capacity == 30 && expanded.member(29).maxY <= expanded.body.maxY + 0.001,
                    "An expanded list uses the screen height and keeps its last row visible")
        let few = FolderMetrics.expanded(in: desktop, count: 3, presentation: .list)
        try require(few.capacity == 3 && few.frame.height < expanded.frame.height, "A small folder opens in a compact panel")
        let smallDisplay = CanvasMetrics(size: CGSize(width: 800, height: 480))
        try require(FolderMetrics.expanded(in: smallDisplay, count: 50, presentation: .list).capacity == 6,
                    "An expanded list fits fewer rows on a shorter display")
    }

    private static func require(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
        if try !condition() { throw CheckError(message: message) }
    }

    private static func requireValue<Value>(_ value: Value?, _ message: String) throws -> Value {
        guard let value else { throw CheckError(message: message) }
        return value
    }

    private struct CheckError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }
}
