import CoreGraphics
import LauncherCore
import Observation
import SwiftUI

enum DragSubject: Equatable {
    case folder(String)
    case resize(String, FolderResizeGrip)
    case app(String, folder: String? = nil)
    case batch([String], lead: String, folder: String?)

    var appIDs: [String] {
        switch self {
        case let .app(id, _): [id]
        case let .batch(ids, _, _): ids
        default: []
        }
    }
}

struct DropMarker: Equatable {
    enum Kind { case space, insertion, group, blocked }
    let rect: CGRect
    let kind: Kind
}

@MainActor @Observable
final class DragVisual {
    let subject: DragSubject
    let sourceSize: CGSize
    let fromExpandedFolder: Bool
    var frame: CGRect
    var opacity = 1.0
    var lifted = true

    init(subject: DragSubject, frame: CGRect, fromExpandedFolder: Bool) {
        self.subject = subject
        self.frame = frame
        self.fromExpandedFolder = fromExpandedFolder
        sourceSize = frame.size
    }
}

@MainActor @Observable
final class ResizeGuide {
    let grip: FolderResizeGrip
    var frame: CGRect
    var blocked = false
    var opacity = 1.0

    init(grip: FolderResizeGrip, frame: CGRect) {
        self.grip = grip
        self.frame = frame
    }
}

@Observable @MainActor
final class DragCoordinator {
    private struct Press {
        let subject: DragSubject
        let start: CGPoint
        let origin: CGRect
        let firstPage: Int
        let newFolderID = "folder." + UUID().uuidString
    }

    private struct BrowsePress {
        let target: LaunchTarget
        let start: CGPoint
        var point: CGPoint
        var valid = true
    }

    private enum Destination: Equatable {
        case place(GridLocation)
        case resize(GridLocation, FolderSize)
        case insert(GridLocation, rightSide: Bool)
        case folder(String, before: String?)
        case group(String)
        case none
    }

    private(set) var active = false
    private(set) var preview: LauncherLayout?
    private(set) var marker: DropMarker?
    private(set) var visual: DragVisual?
    private(set) var resizeGuide: ResizeGuide?
    private(set) var hiddenSubject: DragSubject?
    private(set) var pressedApp: LaunchTarget?

    @ObservationIgnored private unowned let model: LauncherModel
    @ObservationIgnored private var press: Press?
    @ObservationIgnored private var browsePress: BrowsePress?
    @ObservationIgnored private var holdTask: Task<Void, Never>?
    @ObservationIgnored private var destination: Destination?
    @ObservationIgnored private var landing: CGRect?
    @ObservationIgnored private var pageHover: Int?
    @ObservationIgnored private var pageTask: Task<Void, Never>?
    @ObservationIgnored private var groupTask: Task<Void, Never>?
    @ObservationIgnored private var settleTask: Task<Void, Never>?

    init(model: LauncherModel) { self.model = model }

    var hasPress: Bool { press != nil || browsePress?.valid == true }

    func beginAppPress(at point: CGPoint) -> Bool {
        clearAppPress()
        guard !model.editing, model.renameID == nil, !model.paging.geometryInMotion,
              let target = model.appHit(at: point) else { return false }
        browsePress = BrowsePress(target: target, start: point, point: point)
        pressedApp = target
        holdTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.enterEditingOnHold()
        }
        return true
    }

    func begin(at point: CGPoint, clickCount: Int, command: Bool = false) -> Bool {
        guard model.editing, model.renameID == nil, let hit = hitTest(point) else { return false }
        clearAppPress()
        model.paging.reset()
        var subject = hit.subject
        if case let .folder(id) = hit.subject {
            model.selectFolder(id)
            if clickCount > 1 {
                model.openFolder(id)
                return true
            }
        }
        if case let .app(id, folder) = hit.subject {
            if command {
                model.toggleAppSelection(id)
                return true
            }
            if model.selectedApps.contains(id), model.selectedApps.count > 1 {
                subject = .batch(model.orderedSelectedApps, lead: id, folder: folder)
            } else if !model.selectedApps.contains(id) {
                model.clearAppSelection()
            }
        }
        press = Press(subject: subject, start: point, origin: hit.rect, firstPage: model.page)
        return true
    }

    func move(to point: CGPoint) -> Bool {
        if let captured = browsePress {
            if captured.valid {
                browsePress?.point = point
                if hypot(point.x - captured.start.x, point.y - captured.start.y) > 8 {
                    cancelAppPress()
                }
            }
            return true
        }
        guard let press else { return false }
        if !active {
            guard hypot(point.x - press.start.x, point.y - press.start.y) >= 5 else { return true }
            settleTask?.cancel()
            active = true
            if case let .resize(_, grip) = press.subject {
                visual = nil
                resizeGuide = ResizeGuide(grip: grip, frame: press.origin)
            } else {
                resizeGuide = nil
                visual = DragVisual(subject: press.subject, frame: press.origin,
                                    fromExpandedFolder: model.expandedFolder != nil)
                hiddenSubject = press.subject
            }
        }

        let dx = point.x - press.start.x
        let dy = point.y - press.start.y
        if case let .resize(id, grip) = press.subject {
            let canvas = model.canvas
            let step = canvas.step
            let previous: FolderSize?
            if case let .resize(_, size) = destination { previous = size } else { previous = nil }
            if let proposal = model.projected.tile(id)?.resizing(
                from: grip, deltaColumns: dx / step.width, deltaRows: dy / step.height,
                previous: previous, in: canvas.grid
            ) {
                let width = proposal.columns * step.width - canvas.gap
                let height = proposal.rows * step.height - canvas.gap
                resizeGuide?.frame = CGRect(
                    x: grip.horizontal < 0 ? press.origin.maxX - width : press.origin.minX,
                    y: grip.vertical < 0 ? press.origin.maxY - height : press.origin.minY,
                    width: width, height: height
                )
                updateDestination(.resize(proposal.location, proposal.size))
            }
            return true
        }
        visual?.frame = press.origin.offsetBy(dx: dx, dy: dy)

        if let panel = expandedMetrics(), !panel.frame.insetBy(dx: -8, dy: -8).contains(point) {
            model.closeFolder()
        }
        if model.expandedFolder == nil, let hover = model.canvas.pageTarget(
            at: point, count: model.projected.pageCount, current: model.page
        ), hover != model.page {
            schedulePage(hover)
            updateDestination(.none)
            return true
        }
        schedulePage(nil)
        let target = target(at: point, liftedOrigin: CGPoint(x: press.origin.minX + dx, y: press.origin.minY + dy))
        updateDestination(target)
        return true
    }

    func end(at point: CGPoint) -> Bool {
        if let captured = browsePress {
            let stayedOnApp = hypot(point.x - captured.start.x, point.y - captured.start.y) <= 8 &&
                model.appHit(at: point) == captured.target
            clearAppPress()
            if captured.valid, stayedOnApp, !model.editing, case let .app(id, _) = captured.target {
                model.launch(id)
            }
            model.applyPendingCatalog()
            return true
        }
        guard press != nil else { return false }
        if active {
            _ = move(to: point)
            finish(commit: true)
        } else {
            press = nil
            model.applyPendingCatalog()
        }
        return true
    }

    func cancel() {
        if browsePress?.valid == true { cancelAppPress() }
        if active { finish(commit: false) }
        else if press != nil {
            press = nil
            model.applyPendingCatalog()
        }
    }

    private func enterEditingOnHold() {
        guard let captured = browsePress, captured.valid, !model.editing, model.visible,
              case let .app(id, folder) = captured.target else { return }
        guard model.appHit(at: captured.point) == captured.target else {
            cancelAppPress()
            return
        }
        let fromSearch = model.searching
        clearAppPress()
        model.editHeldApp(id)
        // A browse tile stays under the pointer. A search result can move to another page or folder.
        if !fromSearch, let hit = hitTest(captured.point), hit.subject == .app(id, folder: folder) {
            press = Press(subject: hit.subject, start: captured.point, origin: hit.rect, firstPage: model.page)
        } else {
            var finished = captured
            finished.valid = false
            browsePress = finished
            model.applyPendingCatalog()
        }
    }

    private func clearAppPress() {
        holdTask?.cancel()
        holdTask = nil
        browsePress = nil
        pressedApp = nil
    }

    private func cancelAppPress() {
        holdTask?.cancel()
        holdTask = nil
        browsePress?.valid = false
        pressedApp = nil
        model.applyPendingCatalog()
    }

    private func finish(commit: Bool) {
        guard let press else { return }
        let arrangement = commit ? preview : nil
        let realLanding = arrangement == nil ? press.origin : (landing ?? press.origin)
        let finishing = visual
        let finishingGuide = resizeGuide
        pageTask?.cancel()
        groupTask?.cancel()
        pageHover = nil
        destination = nil
        landing = nil
        self.press = nil
        model.animate(LauncherMotion.settle) {
            preview = nil
            marker = nil
            hiddenSubject = nil
            active = false
            if let arrangement {
                if arrangement != model.projected, case .batch = press.subject { model.clearAppSelection() }
                model.apply(arrangement, animated: false)
            } else if model.page != press.firstPage {
                model.changePage(to: press.firstPage, duringDrag: true)
            }
            finishing?.frame = realLanding
            finishing?.opacity = 0
            finishing?.lifted = false
            if !model.reduceMotion { finishingGuide?.frame = realLanding }
            finishingGuide?.opacity = 0
        }
        if finishing != nil || finishingGuide != nil {
            settleTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(430))
                guard let self, !Task.isCancelled, visual === finishing, resizeGuide === finishingGuide else { return }
                visual = nil
                resizeGuide = nil
            }
        }
        model.applyPendingCatalog()
        model.preloadIcons()
    }

    private func schedulePage(_ page: Int?) {
        guard pageHover != page else { return }
        pageTask?.cancel()
        pageHover = page
        guard let page else { return }
        pageTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(430))
            guard let self, !Task.isCancelled, active, pageHover == page else { return }
            model.changePage(to: page, duringDrag: true)
            destination = nil
            // Wait for the pointer to return to the board before creating the next proposal.
            pageHover = nil
        }
    }

    private func updateDestination(_ target: Destination) {
        guard target != destination else { return }
        destination = target
        groupTask?.cancel()
        guard let press else { return }
        let layout = model.projected
        switch target {
        case .none:
            setPreview(nil, marker: nil, landing: nil)
        case let .place(location):
            place(press.subject, at: location, insertionRight: nil)
        case let .resize(location, size):
            guard case let .resize(id, _) = press.subject else { return }
            let canvas = model.canvas
            let proposed = layout.movingTile(id, to: location, size: size, in: canvas.grid)
            resizeGuide?.blocked = proposed == nil
            // Keep the last placeable shape while the pointer crosses a neighboring folder.
            guard let proposed else { return }
            setPreview(proposed, marker: nil, landing: canvas.rect(for: location, span: size.grid))
        case let .insert(location, rightSide):
            place(press.subject, at: location, insertionRight: rightSide)
        case let .folder(id, before):
            guard let folder = layout.tile(id) else { return }
            let rect = model.expandedFolder == id ? expandedMetrics()?.frame : model.canvas.rect(for: folder.location, span: folder.span)
            let updated = layout.movingApps(press.subject.appIDs, into: id, before: before)
            setPreview(updated, marker: rect.map { DropMarker(rect: $0, kind: .group) }, landing: rect)
        case let .group(id):
            guard let item = layout.tile(id) else { return }
            place(press.subject, at: item.location, insertionRight: false)
            groupTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(360))
                guard let self, !Task.isCancelled, destination == target, active,
                      let result = model.projected.groupingApps(press.subject.appIDs, with: id, folderID: press.newFolderID)
                else { return }
                let rect = model.canvas.rect(for: item.location)
                setPreview(result, marker: DropMarker(rect: rect, kind: .group), landing: rect)
            }
        }
    }

    private func place(_ subject: DragSubject, at location: GridLocation, insertionRight: Bool?) {
        let layout = model.projected
        let grid = model.canvas.grid
        let proposed: LauncherLayout?
        let span: GridSize
        switch subject {
        case let .folder(id):
            proposed = layout.movingTile(id, to: location, in: grid)
            span = layout.tile(id)?.span ?? .single
        case .app, .batch:
            proposed = layout.movingApps(subject.appIDs, to: location, in: grid)
            span = .single
        case .resize:
            return
        }
        let rect = model.canvas.rect(for: location, span: span)
        let visible = rect.intersection(model.canvas.board)
        let marker: DropMarker?
        if visible.isNull || visible.isEmpty {
            marker = nil
        } else if let insertionRight, proposed != nil {
            marker = DropMarker(rect: CGRect(
                x: insertionRight ? visible.maxX - 2 : visible.minX, y: visible.minY + 9,
                width: 3, height: max(1, visible.height - 18)
            ), kind: .insertion)
        } else {
            marker = DropMarker(rect: visible, kind: proposed == nil ? .blocked : .space)
        }
        setPreview(proposed, marker: marker, landing: rect)
    }

    private func setPreview(_ updated: LauncherLayout?, marker: DropMarker?, landing: CGRect?) {
        self.landing = landing
        model.animate(LauncherMotion.shift) {
            preview = updated
            self.marker = marker
        }
    }

    private func target(at point: CGPoint, liftedOrigin: CGPoint) -> Destination {
        guard let press else { return .none }
        let board = model.canvas
        if case .folder = press.subject {
            guard board.board.insetBy(dx: -24, dy: -24).contains(point) else { return .none }
            return .place(board.slot(at: liftedOrigin, page: model.page, nearestOrigin: true))
        }
        if let id = model.expandedFolder, let panel = expandedMetrics(), panel.frame.contains(point),
           let folder = model.projected.tile(id)?.folder {
            let target = insertionMember(at: point, id: id, folder: folder, metrics: panel)
            return .folder(id, before: target)
        }
        guard board.board.contains(point) else { return .none }
        let location = board.slot(at: point, page: model.page)
        guard let item = model.projected.tiles.first(where: { $0.contains(location) }) else { return .place(location) }
        if let folder = item.folder {
            let metrics = FolderMetrics.inline(in: board.rect(for: item.location, span: item.span), folder: folder)
            let target = insertionMember(at: point, id: item.id, folder: folder, metrics: metrics)
            return .folder(item.id, before: target)
        }
        let rect = board.rect(for: location)
        if !press.subject.appIDs.contains(item.id),
           rect.insetBy(dx: rect.width * 0.25, dy: rect.height * 0.2).contains(point) {
            return .group(item.id)
        }
        return .insert(location, rightSide: point.x >= rect.midX)
    }

    private func hitTest(_ point: CGPoint) -> (subject: DragSubject, rect: CGRect)? {
        if let id = model.expandedFolder, let metrics = expandedMetrics(), let folder = model.projected.tile(id)?.folder {
            return hitMember(point, folder: folder, id: id, metrics: metrics)
        }
        for item in model.tiles(on: model.page) {
            let frame = model.canvas.rect(for: item.location, span: item.span)
            guard frame.contains(point) else { continue }
            guard let folder = item.folder else { return (.app(item.id), frame) }
            if model.selectedFolder == item.id,
               let grip = FolderResizeGrip.allCases.first(where: { $0.handle(in: frame).contains(point) }) {
                return (.resize(item.id, grip), frame)
            }
            let metrics = FolderMetrics.inline(in: frame, folder: folder)
            if folder.size == .compact { return (.folder(item.id), frame) }
            var header = metrics.header
            if model.members(of: folder).count > metrics.capacity { header.size.width = max(20, header.width - 64) }
            if header.contains(point) { return (.folder(item.id), frame) }
            return hitMember(point, folder: folder, id: item.id, metrics: metrics)
        }
        return nil
    }

    private func insertionMember(at point: CGPoint, id: String, folder: AppFolder, metrics: FolderMetrics) -> String? {
        guard metrics.expanded || folder.size != .compact else { return nil }
        let visibleMembers = activeMembers(folder, id: id, metrics: metrics)
        for (index, app) in visibleMembers.enumerated() {
            let rect = metrics.member(index)
            if rect.contains(point) {
                if metrics.vertical ? point.y < rect.midY : point.x < rect.midX { return app.id }
                let next = visibleMembers.startIndex + index + 1
                return next < visibleMembers.endIndex ? visibleMembers[next].id : model.members(of: folder).dropFirst(next).first?.id
            }
        }
        return nil
    }

    private func hitMember(_ point: CGPoint, folder: AppFolder, id: String, metrics: FolderMetrics) -> (DragSubject, CGRect)? {
        for (index, app) in activeMembers(folder, id: id, metrics: metrics).enumerated() {
            let rect = metrics.member(index)
            if rect.contains(point) { return (.app(app.id, folder: id), rect) }
        }
        return nil
    }

    private func activeMembers(_ folder: AppFolder, id: String, metrics: FolderMetrics) -> ArraySlice<InstalledApp> {
        let members = model.members(of: folder)
        let page = metrics.expanded ? min(model.expandedPage, max(0, (members.count - 1) / metrics.capacity)) :
            model.folderPage(for: id, capacity: metrics.capacity, count: members.count)
        return members.dropFirst(page * metrics.capacity).prefix(metrics.capacity)
    }

    private func expandedMetrics() -> FolderMetrics? {
        guard let id = model.expandedFolder, let folder = model.projected.tile(id)?.folder else { return nil }
        return FolderMetrics.expanded(in: model.canvas, count: model.members(of: folder).count, presentation: folder.presentation)
    }
}
