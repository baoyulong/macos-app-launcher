import AppKit
import LauncherCore
import Observation

struct FolderPageKey: Equatable {
    let id: String
    let expanded: Bool
}

@MainActor @Observable
final class FolderPagePose {
    var key: FolderPageKey?
    var offset: CGFloat = 0
}

@MainActor
final class PagingCoordinator {
    private enum Destination: Equatable {
        case launcher
        case folder(FolderPageKey, capacity: Int, memberCount: Int, extent: CGFloat)
    }

    private struct Gesture {
        let destination: Destination
        let horizontal: Bool
        var travel: CGFloat = 0
        var velocity: CGFloat = 0
        var lastTimestamp: TimeInterval?
    }

    private unowned let model: LauncherModel
    private var tracking: Gesture?
    private var gestureOrigin: CGPoint?
    private var discrete: (target: Destination, time: Date, step: Int)?
    private var consumesMomentum = false
    private var lastRelease: TimeInterval = -.infinity
    private var settleUntil: TimeInterval = 0

    let folderPose = FolderPagePose()

    init(model: LauncherModel) { self.model = model }

    var geometryInMotion: Bool {
        tracking != nil || ProcessInfo.processInfo.systemUptime < settleUntil
    }

    func beganTransition() {
        settleUntil = ProcessInfo.processInfo.systemUptime + (model.reduceMotion ? 0.14 : 0.38)
    }

    func reset() {
        tracking = nil
        gestureOrigin = nil
        if model.pagePose.horizontalOffset != 0 { model.pagePose.horizontalOffset = 0 }
        if folderPose.offset != 0 { folderPose.offset = 0 }
        if folderPose.key != nil { folderPose.key = nil }
    }

    func scroll(_ event: NSEvent, at point: CGPoint) -> Bool {
        guard !model.drag.hasPress, model.renameID == nil else { return false }
        if !event.momentumPhase.isEmpty {
            let consume = consumesMomentum
            if event.momentumPhase.contains(.ended) || event.momentumPhase.contains(.cancelled) {
                consumesMomentum = false
            }
            return consume
        }
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            gestureOrigin = nil
            guard let gesture = tracking else { return false }
            let limit = threshold(for: gesture.destination)
            let fling = abs(gesture.travel) > limit * 0.42 && abs(gesture.velocity) > 670 &&
                gesture.travel.sign == gesture.velocity.sign &&
                event.timestamp - (gesture.lastTimestamp ?? event.timestamp) < 0.1
            let commit = !event.phase.contains(.cancelled) && (abs(gesture.travel) >= limit || fling)
            consumesMomentum = true
            lastRelease = event.timestamp
            navigate(gesture.destination, by: commit ? (gesture.travel < 0 ? 1 : -1) : 0)
            return true
        }
        if event.phase.contains(.began) {
            consumesMomentum = false
            if tracking != nil { reset() }
            // The first trackpad event can carry a position without any movement.
            gestureOrigin = event.hasPreciseScrollingDeltas ? point : nil
        }
        let x = event.scrollingDeltaX
        let y = event.scrollingDeltaY
        let horizontal = tracking?.horizontal ?? (abs(x) > abs(y) * 1.13)
        let delta = horizontal ? x : y
        let discreteInput = tracking == nil && (event.phase.isEmpty || !event.hasPreciseScrollingDeltas)
        let origin = discreteInput ? point : (gestureOrigin ?? point)
        guard tracking != nil || abs(delta) > 0.2 else {
            return gestureOrigin != nil && event.phase.contains(.began) && folderDestination(at: origin) != nil
        }
        guard let target = tracking?.destination ??
            destination(at: origin, horizontal: horizontal, verticalWheel: discreteInput && !horizontal) else { return false }
        if discreteInput {
            let step = delta < 0 ? 1 : -1
            if discrete?.target != target || discrete?.step != step ||
                Date().timeIntervalSince(discrete?.time ?? .distantPast) >= 0.23 {
                discrete = (target, Date(), step)
                navigate(target, by: step)
            }
            return true
        }

        var gesture = tracking ?? Gesture(destination: target, horizontal: horizontal)
        gesture.travel += delta
        if abs(delta) > 0.1 {
            if let last = gesture.lastTimestamp, event.timestamp > last {
                let velocity = delta / max(0.006, event.timestamp - last)
                gesture.velocity = gesture.velocity * 0.4 + velocity * 0.6
            }
            gesture.lastTimestamp = event.timestamp
        }
        tracking = gesture
        guard !model.reduceMotion else { return true }
        let bounds = pagingBounds(target)
        let edge = (bounds.current == 0 && gesture.travel > 0) || (bounds.current == bounds.last && gesture.travel < 0)
        let extent = bounds.extent
        let movement = edge ? gesture.travel * 0.26 / (1 + abs(gesture.travel) / extent) : gesture.travel
        let offset = min(extent, max(-extent, movement))
        switch target {
        case .launcher:
            model.pagePose.horizontalOffset = offset
        case let .folder(key, _, _, _):
            if folderPose.key != key { folderPose.key = key }
            folderPose.offset = offset
        }
        return true
    }

    func swipe(_ event: NSEvent, at point: CGPoint) -> Bool {
        guard !model.drag.hasPress, model.renameID == nil else { return false }
        if tracking != nil || abs(event.timestamp - lastRelease) < 0.17 { return true }
        let horizontal = abs(event.deltaX) > abs(event.deltaY)
        let delta = horizontal ? event.deltaX : event.deltaY
        guard delta != 0, let target = destination(at: gestureOrigin ?? point, horizontal: horizontal) else { return false }
        navigate(target, by: delta < 0 ? 1 : -1)
        return true
    }

    private func destination(at point: CGPoint, horizontal: Bool, verticalWheel: Bool = false) -> Destination? {
        if let folder = folderDestination(at: point) { return folder }
        guard model.expandedFolder == nil, horizontal || verticalWheel, model.pageCount > 1 else { return nil }
        return .launcher
    }

    private func folderDestination(at point: CGPoint) -> Destination? {
        if let id = model.expandedFolder {
            guard let folder = model.displayLayout.tile(id)?.folder else { return nil }
            let count = model.members(of: folder).count
            let metrics = FolderMetrics.expanded(in: model.canvas, count: count, presentation: folder.presentation)
            guard metrics.frame.contains(point), count > metrics.capacity else { return nil }
            return .folder(FolderPageKey(id: id, expanded: true), capacity: metrics.capacity,
                           memberCount: count, extent: metrics.pageExtent)
        }
        guard !model.searching else { return nil }
        for item in model.tiles(on: model.page) {
            guard let folder = item.folder, folder.size != .compact else { continue }
            let frame = model.canvas.rect(for: item.location, span: item.span)
            guard frame.contains(point) else { continue }
            let metrics = FolderMetrics.inline(in: frame, folder: folder)
            let count = model.members(of: folder).count
            guard count > metrics.capacity else { return nil }
            return .folder(FolderPageKey(id: item.id, expanded: false), capacity: metrics.capacity,
                           memberCount: count, extent: metrics.pageExtent)
        }
        return nil
    }

    private func pagingBounds(_ target: Destination) -> (current: Int, last: Int, extent: CGFloat) {
        switch target {
        case .launcher:
            return (model.visiblePage, model.pageCount - 1, max(1, model.canvas.size.width))
        case let .folder(key, capacity, count, extent):
            let last = max(0, (count - 1) / capacity)
            let current = key.expanded ? min(model.expandedPage, last) :
                model.folderPage(for: key.id, capacity: capacity, count: count)
            return (current, last, extent)
        }
    }

    private func threshold(for target: Destination) -> CGFloat {
        switch target {
        case .launcher: min(82, model.canvas.board.width * 0.11)
        case let .folder(_, _, _, extent): min(57, max(19, extent * 0.16))
        }
    }

    private func navigate(_ target: Destination, by step: Int) {
        switch target {
        case .launcher:
            model.changePage(to: model.visiblePage + step)
        case let .folder(key, capacity, count, _):
            model.changeFolderPage(key.id, by: step, capacity: capacity, count: count, expanded: key.expanded)
        }
    }
}
