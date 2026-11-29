import AppKit
import LauncherCore
import Observation
import SwiftUI

enum LauncherMotion {
    static let show = Animation.spring(response: 0.34, dampingFraction: 0.88)
    static let shift = Animation.interactiveSpring(response: 0.28, dampingFraction: 0.87, blendDuration: 0.14)
    static let settle = Animation.spring(response: 0.34, dampingFraction: 0.85)
    static let page = Animation.spring(response: 0.38, dampingFraction: 0.92)
    static let close = Animation.easeOut(duration: 0.16)
    static let fade = Animation.easeOut(duration: 0.13)
}

enum LaunchTarget: Hashable {
    case app(String, folder: String? = nil)
    case folder(String)
}

struct KeyTarget {
    let target: LaunchTarget
    let rect: CGRect
}

@MainActor @Observable
final class PagePose {
    var horizontalOffset: CGFloat = 0
}

@Observable @MainActor
final class LauncherModel {
    private(set) var canvas = CanvasMetrics(size: CGSize(width: 1440, height: 900))
    private(set) var arrangement: LauncherLayout
    private(set) var projected: LauncherLayout
    private(set) var apps: [String: InstalledApp]
    private(set) var ready: Bool
    var editing = false
    var page: Int
    var visible = false
    var selectedFolder: String?
    private(set) var selectedApps: Set<String> = []
    var expandedFolder: String?
    var expandedPage = 0
    var folderPages: [String: Int] = [:]
    var renameID: String?
    var renameText = ""
    var focusRequest = 0
    var gridFocusRequest = 0
    var searchFieldHasFocus = false
    var keySelection: LaunchTarget?
    var notice: String?
    var reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    var reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    var query = "" {
        didSet {
            guard query != oldValue else { return }
            updateSearch()
        }
    }
    private(set) var searchMatches: [InstalledApp] = []
    private(set) var searchPage = 0
    private(set) var recentPage: Int?
    let pagePose = PagePose()

    @ObservationIgnored lazy var drag = DragCoordinator(model: self)
    @ObservationIgnored lazy var paging = PagingCoordinator(model: self)
    @ObservationIgnored var dismiss: (() -> Void)?
    @ObservationIgnored var didLaunchApp: (() -> Void)?
    @ObservationIgnored private let storage: LauncherStorage
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let iconCache = NSCache<NSString, NSImage>()
    @ObservationIgnored private var catalog: [InstalledApp]
    @ObservationIgnored private var needsSeed: Bool
    @ObservationIgnored private var needsFirstSave: Bool
    @ObservationIgnored private var pendingCatalog: [InstalledApp]?
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var iconTask: Task<Void, Never>?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?
    @ObservationIgnored private var outgoingTask: Task<Void, Never>?
    @ObservationIgnored private var lastScan = Date.distantPast
    @ObservationIgnored private var presentationToken = UUID()
    @ObservationIgnored private var launching = false
    private var undoStack: [SavedArrangement] = []

    init(storage: LauncherStorage, defaults: UserDefaults = .standard) {
        self.storage = storage
        self.defaults = defaults
        let cached = storage.cachedApps()
        let saved = storage.arrangement()
        catalog = cached
        apps = Dictionary(cached.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        ready = !cached.isEmpty
        needsSeed = saved == nil && cached.isEmpty
        needsFirstSave = saved == nil
        let initialLayout = saved?.layout ?? AppCatalog.firstLayout(for: cached)
        let density = defaults.string(forKey: "gridDensity").flatMap(GridDensity.init(rawValue:)) ?? .standard
        let metrics = CanvasMetrics(size: CGSize(width: 1440, height: 900), density: density)
        canvas = metrics
        arrangement = initialLayout
        let viewLayout = initialLayout.projected(on: metrics.grid)
        projected = viewLayout
        let initialPage = min(max(0, saved?.lastPage ?? 0), initialLayout.pageCount - 1)
        let anchor = initialLayout.tiles.filter { $0.location.page == initialPage }.min { $0.location < $1.location }?.id
        page = min(anchor.flatMap { viewLayout.tile($0)?.location.page } ?? initialPage, viewLayout.pageCount - 1)
        iconCache.countLimit = 220
    }

    var searching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var visiblePage: Int { searching ? searchPage : page }
    var displayLayout: LauncherLayout { drag.preview ?? projected }
    var pageCount: Int {
        searching ? max(1, (searchMatches.count + canvas.grid.capacity - 1) / canvas.grid.capacity) : displayLayout.pageCount
    }
    var canUndo: Bool { !undoStack.isEmpty }
    var density: GridDensity { canvas.density }
    var orderedSelectedApps: [String] {
        projected.tiles.sorted { $0.location < $1.location }
            .flatMap { $0.folder?.members ?? [$0.id] }.filter { selectedApps.contains($0) }
    }

    func animate(_ animation: Animation, _ action: () -> Void) {
        withAnimation(reduceMotion ? LauncherMotion.fade : animation, action)
    }

    func setCanvas(_ size: CGSize) {
        updateCanvas(CanvasMetrics(size: size, density: density))
    }

    func setDensity(_ density: GridDensity) {
        guard density != self.density else { return }
        defaults.set(density.rawValue, forKey: "gridDensity")
        animate(LauncherMotion.settle) {
            updateCanvas(CanvasMetrics(size: canvas.size, density: density))
        }
    }

    private func updateCanvas(_ metrics: CanvasMetrics) {
        guard canvas != metrics else { return }
        drag.cancel()
        let anchor = projected.tiles.filter { $0.location.page == page }.min { $0.location < $1.location }?.id
        canvas = metrics
        projected = arrangement.projected(on: canvas.grid)
        page = min(anchor.flatMap { projected.tile($0)?.location.page } ?? page, projected.pageCount - 1)
        searchPage = min(searchPage, pageCount - 1)
        paging.reset()
        preloadIcons()
    }

    func preparePresentation() {
        presentationToken = UUID()
        launching = false
        query = ""
        editing = false
        expandedFolder = nil
        renameID = nil
        selectedFolder = nil
        selectedApps.removeAll()
        keySelection = nil
        notice = nil
        paging.reset()
        paging.beganTransition()
        focusRequest += 1
        preloadIcons()
        refreshCatalog()
    }

    func finishPresentation() {
        drag.cancel()
        paging.reset()
        iconTask?.cancel()
        noticeTask?.cancel()
        outgoingTask?.cancel()
        recentPage = nil
        storeLayout()
    }

    func stop() {
        scanTask?.cancel()
        refreshTask?.cancel()
        iconTask?.cancel()
        storage.flush()
    }

    func refreshAccessibility() {
        reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    }

    func refreshSoon() {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(320))
            guard !Task.isCancelled else { return }
            self?.refreshCatalog(force: true)
        }
    }

    func refreshCatalog(force: Bool = false) {
        guard scanTask == nil, force || Date().timeIntervalSince(lastScan) > 4 else { return }
        let ownID = Bundle.main.bundleIdentifier?.lowercased()
        let registeredSystemApps = AppCatalog.registeredSystemApps()
        scanTask = Task { [weak self] in
            let scan = Task.detached(priority: .utility) {
                AppCatalog.scan(excluding: ownID, registeredSystemApps: registeredSystemApps)
            }
            let updated = await scan.value
            guard let self, !Task.isCancelled else { return }
            scanTask = nil
            lastScan = Date()
            if drag.hasPress { pendingCatalog = updated }
            else { applyCatalog(updated) }
        }
    }

    func applyPendingCatalog() {
        guard let pendingCatalog else { return }
        self.pendingCatalog = nil
        applyCatalog(pendingCatalog)
    }

    private func applyCatalog(_ updated: [InstalledApp]) {
        ready = true
        if updated != catalog {
            paging.reset()
            for app in updated where apps[app.id] != app {
                if let previous = apps[app.id] { iconCache.removeObject(forKey: previous.path as NSString) }
            }
            catalog = updated
            apps = Dictionary(uniqueKeysWithValues: updated.map { ($0.id, $0) })
            selectedApps = selectedApps.filter { apps[$0] != nil }
            storage.saveCache(updated)
        }
        var updatedLayout = needsSeed ? AppCatalog.firstLayout(for: updated) : arrangement
        updatedLayout.appendApplications(updated.map(\.id))
        needsSeed = updated.isEmpty && needsSeed
        if updatedLayout != arrangement || (needsFirstSave && !updated.isEmpty) {
            arrangement = updatedLayout
            projected = arrangement.projected(on: canvas.grid)
            storeLayout()
        }
        if searching { updateSearch() }
        preloadIcons()
    }

    func icon(for app: InstalledApp) -> NSImage {
        let key = app.path as NSString
        if let icon = iconCache.object(forKey: key) { return icon }
        let icon = NSWorkspace.shared.icon(forFile: app.path)
        iconCache.setObject(icon, forKey: key)
        return icon
    }

    func preloadIcons() {
        iconTask?.cancel()
        guard !drag.active else { return }
        let visiblePages = [page, page + 1, page - 1]
        let candidates = visiblePages.flatMap { number in
            projected.tiles.lazy.filter { $0.location.page == number }.flatMap { tile in
                (tile.folder?.members ?? [tile.id]).compactMap { self.apps[$0] }
            }
        }
        iconTask = Task { [weak self] in
            for (index, app) in candidates.enumerated() {
                guard let self, !Task.isCancelled, !drag.active else { return }
                _ = icon(for: app)
                if index % 4 == 3 { await Task.yield() }
            }
        }
    }

    func tiles(on page: Int) -> [PlacedTile] {
        displayLayout.tiles.filter { tile in
            guard tile.location.page == page else { return false }
            if let folder = tile.folder { return folder.members.contains { apps[$0] != nil } }
            return apps[tile.id] != nil
        }
    }

    func members(of folder: AppFolder) -> [InstalledApp] {
        folder.members.compactMap { apps[$0] }
    }

    func searchResults(on page: Int) -> ArraySlice<InstalledApp> {
        searchMatches.dropFirst(page * canvas.grid.capacity).prefix(canvas.grid.capacity)
    }

    private func updateSearch() {
        let term = SearchTerms.normalize(query)
        let ranked = catalog.compactMap { app in app.search.rank(for: term).map { (app, $0) } }
        animate(LauncherMotion.fade) {
            searchMatches = ranked.sorted { lhs, rhs in
                lhs.1 == rhs.1 ? lhs.0.name.localizedStandardCompare(rhs.0.name) == .orderedAscending : lhs.1 < rhs.1
            }.map(\.0)
            searchPage = 0
            keySelection = nil
            paging.reset()
        }
        if visible && !editing { paging.beganTransition() }
    }

    func changePage(to number: Int, duringDrag: Bool = false) {
        let target = min(max(0, number), pageCount - 1)
        let previous = visiblePage
        if abs(target - previous) > 1 { recentPage = previous }
        animate(LauncherMotion.page) {
            if searching { searchPage = target }
            else { page = target }
            if !duringDrag {
                keySelection = nil
                if target != previous { selectedFolder = nil }
            }
            paging.reset()
        }
        if previous != target {
            paging.beganTransition()
            outgoingTask?.cancel()
            outgoingTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(420))
                if !Task.isCancelled { self?.recentPage = nil }
            }
            if !duringDrag { preloadIcons() }
        }
    }

    func toggleEditing() {
        drag.cancel()
        animate(LauncherMotion.shift) {
            paging.reset()
            editing.toggle()
            selectedApps.removeAll()
            keySelection = nil
            if editing {
                query = ""
                gridFocusRequest += 1
                selectedFolder = tiles(on: page).first { $0.folder != nil }?.id
            } else {
                selectedFolder = nil
                focusRequest += 1
            }
        }
    }

    func editHeldApp(_ id: String) {
        guard !editing, apps[id] != nil else { return }
        let revealFromSearch = searching
        toggleEditing()
        if revealFromSearch, let tile = projected.tiles.first(where: { item in
            item.folder?.members.contains(id) ?? (item.id == id)
        }) {
            changePage(to: tile.location.page)
            if let folder = tile.folder {
                openFolder(tile.id)
                let members = members(of: folder)
                let metrics = FolderMetrics.expanded(in: canvas, count: members.count, presentation: folder.presentation)
                expandedPage = (members.firstIndex { $0.id == id } ?? 0) / metrics.capacity
            }
        }
        toggleAppSelection(id)
    }

    func openFolder(_ id: String) {
        guard displayLayout.tile(id)?.folder != nil else { return }
        paging.beganTransition()
        gridFocusRequest += 1
        animate(LauncherMotion.show) {
            paging.reset()
            expandedFolder = id
            expandedPage = 0
            keySelection = nil
            if editing { selectedFolder = id }
        }
    }

    func closeFolder() {
        guard let id = expandedFolder else { return }
        paging.beganTransition()
        animate(LauncherMotion.close) {
            paging.reset()
            expandedFolder = nil
            keySelection = .folder(id)
        }
    }

    func folderPage(for id: String, capacity: Int, count: Int) -> Int {
        min(folderPages[id, default: 0], max(0, (count - 1) / capacity))
    }

    func changeFolderPage(_ id: String, by delta: Int, capacity: Int, count: Int, expanded: Bool) {
        let last = max(0, (count - 1) / capacity)
        let current = expanded ? min(expandedPage, last) : folderPage(for: id, capacity: capacity, count: count)
        let target = min(last, max(0, current + delta))
        if target != current { paging.beganTransition() }
        animate(LauncherMotion.shift) {
            if expanded {
                expandedPage = target
            } else {
                folderPages[id] = target
            }
            keySelection = nil
            paging.reset()
        }
    }

    func apply(_ layout: LauncherLayout, page newPage: Int? = nil, animated: Bool = true) {
        guard layout != projected else { return }
        rememberUndo()
        let update = {
            self.paging.reset()
            self.arrangement = layout
            self.projected = layout
            self.page = min(newPage ?? self.page, layout.pageCount - 1)
        }
        if animated { animate(LauncherMotion.settle, update) }
        else { update() }
        storeLayout()
    }

    func undo() {
        guard editing, !drag.active, var prior = undoStack.popLast() else { return }
        prior.layout.appendApplications(catalog.map(\.id))
        animate(LauncherMotion.settle) {
            paging.reset()
            arrangement = prior.layout
            projected = arrangement.projected(on: canvas.grid)
            page = min(prior.lastPage, projected.pageCount - 1)
            if let selectedFolder, projected.tile(selectedFolder) == nil { self.selectedFolder = nil }
            if let expandedFolder, projected.tile(expandedFolder) == nil { self.expandedFolder = nil }
        }
        storeLayout()
    }

    func setFolderSize(_ size: FolderSize, id: String) {
        guard !drag.hasPress, projected.tile(id)?.folder != nil else { return }
        guard let updated = projected.resizingFolder(id, to: size, in: canvas.grid) else {
            showNotice("文件夹周围没有足够空间调整为 \(size.title)")
            return
        }
        selectedFolder = id
        apply(updated)
    }

    func setFolderPresentation(_ presentation: FolderPresentation, id: String) {
        guard !drag.hasPress, projected.tile(id)?.folder?.presentation != presentation else { return }
        paging.beganTransition()
        applyFolderMetadata { $0.presentingFolder(id, as: presentation) }
        folderPages[id] = 0
        if expandedFolder == id { expandedPage = 0 }
    }

    func toggleAppSelection(_ id: String) {
        guard editing, apps[id] != nil else { return }
        if selectedApps.remove(id) == nil { selectedApps.insert(id) }
        if !selectedApps.isEmpty { selectedFolder = nil }
    }

    func clearAppSelection() {
        selectedApps.removeAll()
    }

    func selectVisibleApps() {
        guard editing else { return }
        selectedApps = Set(keyboardTargets().compactMap { item in
            if case let .app(id, _) = item.target { return id }
            return nil
        })
        if !selectedApps.isEmpty { selectedFolder = nil }
    }

    func selectFolder(_ id: String) {
        clearAppSelection()
        selectedFolder = id
    }

    func groupSelection() {
        let ids = orderedSelectedApps
        guard editing, ids.count > 1 else { return }
        let selected = Set(ids)
        let anchor = projected.tiles.filter {
            $0.folder == nil && selected.contains($0.id) && $0.location.page == page
        }.min { $0.location < $1.location }?.location ?? firstAvailableCell()
        let id = "folder." + UUID().uuidString
        guard let anchor, let result = projected.groupingApps(ids, folderID: id, at: anchor, in: canvas.grid) else { return }
        closeFolder()
        apply(result, page: anchor.page)
        selectFolder(id)
        beginRename(id)
    }

    func moveSelection(to id: String) {
        let ids = orderedSelectedApps
        guard editing, !ids.isEmpty, let result = projected.movingApps(ids, into: id),
              let destination = result.tile(id)?.location.page else { return }
        closeFolder()
        apply(result, page: destination)
        selectFolder(id)
    }

    func firstAvailableCell() -> GridLocation? {
        for number in page ... projected.pageCount {
            for row in 0 ..< canvas.grid.rows {
                for column in 0 ..< canvas.grid.columns {
                    let cell = GridLocation(page: number, column: column, row: row)
                    if !projected.tiles.contains(where: { $0.contains(cell) }) { return cell }
                }
            }
        }
        return nil
    }

    func addPage() {
        var updated = projected
        updated.pageCount += 1
        let new = updated.pageCount - 1
        apply(updated)
        changePage(to: new)
    }

    func beginRename(_ id: String) {
        guard let folder = projected.tile(id)?.folder else { return }
        renameText = folder.title
        renameID = id
    }

    func confirmRename() {
        guard let renameID, !renameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        applyFolderMetadata { $0.renamedFolder(renameID, title: renameText) }
        self.renameID = nil
    }

    func moveFocusedFolder(dx: Int, dy: Int) -> Bool {
        guard editing, expandedFolder == nil, let selectedFolder,
              let tile = projected.tile(selectedFolder), tile.location.page == page else { return false }
        var location = tile.location
        location.column += dx
        location.row += dy
        if let updated = projected.movingTile(selectedFolder, to: location, in: canvas.grid) { apply(updated) }
        else { showNotice("这个位置放不下此文件夹") }
        return true
    }

    func showNotice(_ text: String) {
        noticeTask?.cancel()
        animate(LauncherMotion.fade) { notice = text }
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3.2))
            if let self, !Task.isCancelled { animate(LauncherMotion.fade) { notice = nil } }
        }
    }

    func launch(_ id: String) {
        guard !editing, !launching, let app = apps[id] else { return }
        launching = true
        let token = presentationToken
        Task {
            let options = NSWorkspace.OpenConfiguration()
            options.activates = true
            do {
                _ = try await NSWorkspace.shared.openApplication(at: app.url, configuration: options)
                guard token == presentationToken else { return }
                launching = false
                didLaunchApp?()
            } catch {
                guard token == presentationToken else { return }
                launching = false
                showNotice("无法打开「\(app.name)」 · \(error.localizedDescription)")
                refreshSoon()
            }
        }
    }

    func escape() {
        if drag.hasPress { drag.cancel(); return }
        if renameID != nil { renameID = nil; return }
        if expandedFolder != nil { closeFolder(); return }
        if searching { query = ""; focusRequest += 1; return }
        if editing && !selectedApps.isEmpty { clearAppSelection(); return }
        if editing { toggleEditing(); return }
        dismiss?()
    }

    func activateSelection() -> Bool {
        if let renameID, projected.tile(renameID) != nil { confirmRename(); return true }
        if let keySelection {
            perform(keySelection)
            return true
        }
        if searching, let app = searchResults(on: searchPage).first { launch(app.id); return true }
        return false
    }

    func focusGrid() {
        gridFocusRequest += 1
        keySelection = keyboardTargets().first?.target
    }

    func navigate(dx: CGFloat, dy: CGFloat) {
        let targets = keyboardTargets()
        guard let current = targets.first(where: { $0.target == keySelection }) else {
            keySelection = targets.first?.target
            return
        }
        let origin = current.rect.center
        let nearest = targets.compactMap { item -> (KeyTarget, CGFloat)? in
            let x = item.rect.midX - origin.x
            let y = item.rect.midY - origin.y
            let forward = x * dx + y * dy
            guard forward > 4 else { return nil }
            let across = abs(x * dy - y * dx)
            return (item, forward + across * 2.4)
        }.min { $0.1 < $1.1 }
        if let nearest { keySelection = nearest.0.target }
    }

    private func perform(_ target: LaunchTarget) {
        switch target {
        case let .app(id, _):
            if editing { toggleAppSelection(id) }
            else { launch(id) }
        case let .folder(id): openFolder(id)
        }
    }

    func appHit(at point: CGPoint) -> LaunchTarget? {
        keyboardTargets().first { item in
            if case .app = item.target { return item.rect.contains(point) }
            return false
        }?.target
    }

    private func keyboardTargets() -> [KeyTarget] {
        if let id = expandedFolder, let folder = displayLayout.tile(id)?.folder {
            let apps = members(of: folder)
            let metrics = FolderMetrics.expanded(in: canvas, count: apps.count, presentation: folder.presentation)
            let current = min(expandedPage, max(0, (apps.count - 1) / metrics.capacity))
            let members = apps.dropFirst(current * metrics.capacity).prefix(metrics.capacity)
            return members.enumerated().map { index, app in
                KeyTarget(target: .app(app.id, folder: id), rect: metrics.member(index))
            }
        }
        if searching {
            return searchResults(on: searchPage).enumerated().map { index, app in
                let location = GridLocation(page: searchPage, column: index % canvas.grid.columns, row: index / canvas.grid.columns)
                return KeyTarget(target: .app(app.id), rect: canvas.rect(for: location))
            }
        }
        var result: [KeyTarget] = []
        for tile in tiles(on: page).sorted(by: { $0.location < $1.location }) {
            let rect = canvas.rect(for: tile.location, span: tile.span)
            guard let folder = tile.folder else {
                result.append(KeyTarget(target: .app(tile.id), rect: rect))
                continue
            }
            let metrics = FolderMetrics.inline(in: rect, folder: folder)
            result.append(KeyTarget(target: .folder(tile.id), rect: folder.size == .compact ? rect : metrics.header))
            if folder.size == .compact { continue }
            let members = members(of: folder)
            let page = folderPage(for: tile.id, capacity: metrics.capacity, count: members.count)
            for (index, app) in members.dropFirst(page * metrics.capacity).prefix(metrics.capacity).enumerated() {
                result.append(KeyTarget(target: .app(app.id, folder: tile.id), rect: metrics.member(index)))
            }
        }
        return result
    }

    private func canonicalPage() -> Int {
        let anchor = projected.tiles.first { $0.location.page == page }?.id
        return anchor.flatMap { arrangement.tile($0)?.location.page } ?? min(page, arrangement.pageCount - 1)
    }

    private func rememberUndo() {
        undoStack.append(SavedArrangement(layout: arrangement, lastPage: canonicalPage()))
        if undoStack.count > 32 { undoStack.removeFirst() }
    }

    private func applyFolderMetadata(_ edit: (LauncherLayout) -> LauncherLayout?) {
        guard let result = edit(arrangement), result != arrangement, let viewLayout = edit(projected) else { return }
        rememberUndo()
        animate(LauncherMotion.settle) {
            paging.reset()
            arrangement = result
            projected = viewLayout
        }
        storeLayout()
    }

    private func storeLayout() {
        guard !needsSeed else { return }
        needsFirstSave = false
        storage.save(SavedArrangement(layout: arrangement, lastPage: canonicalPage())) { [weak self] error in
            Task { @MainActor in self?.showNotice("无法保存应用布局 · \(error)") }
        }
    }
}
