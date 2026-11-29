import AppKit
import LauncherCore
import SwiftUI

enum LauncherColors {
    static let navy = Color(red: 0.068, green: 0.095, blue: 0.17)
    static let panel = Color(red: 0.153, green: 0.189, blue: 0.295)
    static let gold = Color(red: 0.98, green: 0.82, blue: 0.49)
    static let blocked = Color(red: 1, green: 0.57, blue: 0.62)
    static let line = Color.white.opacity(0.17)
    static let label = Color(red: 0.95, green: 0.96, blue: 0.99)
    static let secondary = Color(red: 0.77, green: 0.80, blue: 0.87)
}

@MainActor
struct LauncherView: View {
    @Bindable var model: LauncherModel
    @FocusState private var searchFocused: Bool

    var body: some View {
        ZStack {
            backdrop.opacity(model.visible ? 1 : 0)
            ZStack {
                LauncherPages(model: model)
                toolbar
                pager
                if model.editing { editingControls }
                if let id = model.expandedFolder, let folder = model.displayLayout.tile(id)?.folder {
                    expandedPanel(id: id, folder: folder)
                }
                if let visual = model.drag.visual {
                    LiftedTile(model: model, visual: visual)
                }
                if let guide = model.drag.resizeGuide {
                    ResizeOutline(guide: guide)
                }
                if model.renameID != nil {
                    RenamePanel(model: model)
                        .transition(model.reduceMotion ? .opacity : .scale(scale: 0.96).combined(with: .opacity))
                }
                if let text = model.notice {
                    Text(text)
                        .font(.system(size: 13, weight: .medium))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(LauncherColors.panel, in: Capsule())
                        .overlay { Capsule().strokeBorder(LauncherColors.line) }
                        .frame(maxWidth: min(590, model.canvas.size.width - 40))
                        .position(x: model.canvas.size.width / 2, y: model.canvas.footerY - 51)
                        .accessibilityAddTraits(.updatesFrequently)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .opacity(model.visible ? 1 : 0)
            .scaleEffect(model.reduceMotion || model.visible ? 1 : 0.975)
            .allowsHitTesting(model.visible)
        }
        .frame(width: model.canvas.size.width, height: model.canvas.size.height)
        .foregroundStyle(LauncherColors.label)
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
        .onChange(of: model.visible, initial: true) { _, visible in
            searchFocused = visible && !model.editing
        }
        .onChange(of: model.focusRequest) { _, _ in searchFocused = true }
        .onChange(of: model.gridFocusRequest) { _, _ in searchFocused = false }
        .onChange(of: searchFocused) { _, focused in model.searchFieldHasFocus = focused }
    }

    private var backdrop: some View {
        ZStack {
            if !model.reduceTransparency {
                DeskMaterial()
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }
            LauncherColors.navy.opacity(model.reduceTransparency ? 1 : 0.89)
            RadialGradient(
                colors: [Color(red: 0.39, green: 0.22, blue: 0.43).opacity(0.72), .clear],
                center: .topLeading, startRadius: 0, endRadius: model.canvas.size.width * 0.48
            )
            RadialGradient(
                colors: [Color(red: 0.24, green: 0.20, blue: 0.44).opacity(0.49), .clear],
                center: .bottomTrailing, startRadius: 0, endRadius: model.canvas.size.width * 0.56
            )
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if model.editing { model.clearAppSelection() }
            else if !model.drag.active { model.escape() }
        }
    }

    private var toolbar: some View {
        let width = model.canvas.board.width
        return ZStack {
            HStack {
                Text("应用台").font(.system(size: model.canvas.size.width >= 1030 ? 27 : 22, weight: .semibold))
                Spacer()
                Button(model.editing ? "完成" : "整理") { model.toggleEditing() }
                    .buttonStyle(ChromeButtonStyle(selected: model.editing))
                    .accessibilityIdentifier("launcher.organize")
                    .help(model.editing ? "结束整理" : "整理应用和文件夹")
            }
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(LauncherColors.secondary)
                TextField("搜索应用", text: $model.query, prompt: Text("搜索应用").foregroundStyle(LauncherColors.secondary))
                    .textFieldStyle(.plain)
                    .font(.system(size: 16))
                    .focused($searchFocused)
                    .disabled(model.editing)
                    .accessibilityIdentifier("launcher.search")
                    .onSubmit { _ = model.activateSelection() }
                if !model.query.isEmpty {
                    Button {
                        model.query = ""
                        searchFocused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(LauncherColors.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("清空搜索")
                    .accessibilityLabel("清空搜索")
                }
            }
            .padding(.horizontal, 15)
            .frame(width: min(500, width * 0.43), height: 43)
            .background(Color.white.opacity(model.editing ? 0.045 : 0.09), in: Capsule())
            .overlay { Capsule().strokeBorder(Color.white.opacity(searchFocused ? 0.27 : 0.17)) }
        }
        .frame(width: width, height: 47)
        .position(x: model.canvas.size.width / 2, y: model.canvas.headerY)
    }

    private var pager: some View {
        let current = model.visiblePage
        let count = model.pageCount
        let show = count > 1 || model.editing
        return ZStack(alignment: .trailing) {
            if show {
                HStack(spacing: 0) {
                    pageArrow("chevron.left", name: "上一页", target: current - 1)
                    ForEach(model.canvas.pagerNumbers(count: count, current: current), id: \.self) { number in
                        Button {
                            model.changePage(to: number)
                        } label: {
                            Text("\(number + 1)")
                                .font(.system(size: 15, weight: number == current ? .semibold : .medium))
                                .monospacedDigit()
                                .frame(width: 30, height: 28)
                                .background(number == current ? LauncherColors.gold : .clear, in: RoundedRectangle(cornerRadius: 9))
                                .foregroundStyle(number == current ? LauncherColors.navy : LauncherColors.label)
                        }
                        .buttonStyle(PressStyle(reduceMotion: model.reduceMotion))
                        .frame(width: 44, height: 40)
                        .accessibilityLabel("第 \(number + 1) 页")
                        .accessibilityAddTraits(number == current ? .isSelected : [])
                    }
                    pageArrow("chevron.right", name: "下一页", target: current + 1)
                }
                .frame(maxWidth: .infinity)
            }
            if model.editing {
                Button {
                    model.addPage()
                } label: {
                    Label("添加页面", systemImage: "plus")
                }
                .buttonStyle(ChromeButtonStyle())
                .help("添加页面")
            }
        }
        .frame(width: model.canvas.board.width, height: 40)
        .position(x: model.canvas.size.width / 2, y: model.canvas.footerY)
    }

    private func pageArrow(_ symbol: String, name: String, target: Int) -> some View {
        Button {
            model.changePage(to: target)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 34, height: 31)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(reduceMotion: model.reduceMotion))
        .opacity((0..<model.pageCount).contains(target) ? 1 : 0.32)
        .disabled(!(0..<model.pageCount).contains(target))
        .frame(width: 44, height: 40)
        .accessibilityLabel(name)
    }

    @ViewBuilder private var editingControls: some View {
        if !model.selectedApps.isEmpty {
            HStack(spacing: 8) {
                Text("已选 \(model.selectedApps.count) 项")
                    .foregroundStyle(LauncherColors.secondary)
                    .monospacedDigit()
                if model.selectedApps.count > 1 {
                    Button("新建文件夹") { model.groupSelection() }
                        .buttonStyle(ChromeButtonStyle(selected: true))
                }
                let folders = model.projected.tiles.filter { $0.folder != nil }.sorted { $0.location < $1.location }
                if !folders.isEmpty {
                    Menu {
                        ForEach(folders) { tile in
                            Button(tile.folder?.title ?? "文件夹") { model.moveSelection(to: tile.id) }
                        }
                    } label: {
                        Label("移入文件夹", systemImage: "folder")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
                Button { model.clearAppSelection() } label: { Image(systemName: "xmark") }
                    .buttonStyle(ChromeButtonStyle())
                    .accessibilityLabel("清除选择")
                    .help("清除选择")
                undoButton
            }
            .font(.system(size: 13, weight: .medium))
            .position(x: model.canvas.size.width / 2, y: model.canvas.footerY - 46)
            .transition(.opacity)
        } else if let id = model.selectedFolder, let folder = model.displayLayout.tile(id)?.folder {
            HStack(spacing: 7) {
                Text(folder.title)
                    .foregroundStyle(LauncherColors.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: 108, alignment: .trailing)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        ForEach(FolderSize.allCases, id: \.self) { size in
                            Button(size.title) { model.setFolderSize(size, id: id) }
                                .buttonStyle(ChromeButtonStyle(selected: size == folder.size))
                                .accessibilityLabel("设为 \(size.title)")
                                .accessibilityAddTraits(size == folder.size ? .isSelected : [])
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    Menu("尺寸 \(folder.size.title)") {
                        ForEach(FolderSize.allCases, id: \.self) { size in
                            Button {
                                model.setFolderSize(size, id: id)
                            } label: {
                                if size == folder.size { Label(size.title, systemImage: "checkmark") }
                                else { Text(size.title) }
                            }
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
                undoButton
            }
            .font(.system(size: 13, weight: .medium))
            .position(x: model.canvas.size.width / 2, y: model.canvas.footerY - 46)
            .transition(.opacity)
        }
    }

    @ViewBuilder private var undoButton: some View {
        if model.canUndo {
            Button { model.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .buttonStyle(ChromeButtonStyle())
                .accessibilityLabel("撤销整理")
                .help("撤销整理")
        }
    }

    private func expandedPanel(id: String, folder: AppFolder) -> some View {
        let layout = FolderMetrics.expanded(in: model.canvas, count: model.members(of: folder).count,
                                            presentation: folder.presentation)
        return ZStack {
            Color.black.opacity(0.51)
                .contentShape(Rectangle())
                .onTapGesture { model.closeFolder() }
                .accessibilityHidden(true)
            FolderCard(model: model, id: id, folder: folder, size: layout.frame.size, expanded: true)
                .placed(in: layout.frame)
                .transition(model.reduceMotion ? .opacity : .scale(scale: 0.94).combined(with: .opacity))
        }
        .transition(.opacity)
        .frame(width: model.canvas.size.width, height: model.canvas.size.height)
    }
}

@MainActor
private struct LauncherPages: View {
    let model: LauncherModel

    var body: some View {
        ZStack {
            if model.reduceMotion {
                LauncherPage(model: model, number: model.visiblePage)
                    .id(model.visiblePage)
                    .transition(.opacity)
            } else {
                ZStack {
                    ForEach(nearbyPages, id: \.self) { number in
                        LauncherPage(model: model, number: number)
                            .offset(x: horizontalOffset(for: number))
                            .accessibilityHidden(number != model.visiblePage || model.expandedFolder != nil)
                            .allowsHitTesting(number == model.visiblePage)
                    }
                }
                .modifier(TrackpadOffset(pose: model.pagePose))
            }
        }
        .frame(width: model.canvas.size.width, height: model.canvas.size.height)
        .clipped()
    }

    private var nearbyPages: [Int] {
        let current = model.visiblePage
        return Set([current - 1, current, current + 1, model.recentPage ?? current])
            .filter { (0..<model.pageCount).contains($0) }
            .sorted()
    }

    private func horizontalOffset(for number: Int) -> CGFloat {
        let difference = max(-2, min(2, number - model.visiblePage))
        return CGFloat(difference) * model.canvas.size.width
    }
}

@MainActor
private struct TrackpadOffset: ViewModifier {
    let pose: PagePose

    func body(content: Content) -> some View {
        content.offset(x: pose.horizontalOffset)
    }
}

@MainActor
private struct LauncherPage: View {
    let model: LauncherModel
    let number: Int

    var body: some View {
        let canvas = model.canvas
        ZStack {
            if model.searching {
                let results = Array(model.searchResults(on: number))
                ForEach(Array(results.enumerated()), id: \.element.id) { index, app in
                    let location = GridLocation(page: number, column: index % canvas.grid.columns, row: index / canvas.grid.columns)
                    let rect = canvas.rect(for: location)
                    AppButton(model: model, app: app, size: rect.size)
                        .placed(in: rect)
                }
                if results.isEmpty, number == 0 { emptyText("没有找到匹配的应用") }
            } else {
                if model.editing {
                    ForEach(0..<canvas.grid.capacity, id: \.self) { index in
                        let location = GridLocation(page: number, column: index % canvas.grid.columns, row: index / canvas.grid.columns)
                        RoundedRectangle(cornerRadius: 13)
                            .fill(Color.white.opacity(0.025))
                            .overlay {
                                RoundedRectangle(cornerRadius: 13)
                                    .strokeBorder(Color.white.opacity(0.21), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                            }
                            .placed(in: canvas.rect(for: location))
                            .accessibilityHidden(true)
                            .allowsHitTesting(false)
                    }
                }
                let tiles = model.tiles(on: number)
                ForEach(tiles) { tile in
                    tileView(for: tile)
                }
                if tiles.isEmpty, !model.drag.active {
                    if !model.ready {
                        HStack(spacing: 10) {
                            ProgressView().controlSize(.small)
                            Text("正在查找应用…")
                        }
                        .foregroundStyle(LauncherColors.secondary)
                        .position(canvas.board.center)
                    } else {
                        emptyText(model.apps.isEmpty ? "暂无可用应用" : "此页暂无应用")
                    }
                }
                if number == model.page, let marker = model.drag.marker {
                    DropOutline(marker: marker)
                }
            }
        }
        .frame(width: canvas.size.width, height: canvas.size.height)
    }

    @ViewBuilder private func tileView(for tile: PlacedTile) -> some View {
        let rect = model.canvas.rect(for: tile.location, span: tile.span)
        if let folder = tile.folder {
            FolderCard(model: model, id: tile.id, folder: folder, size: rect.size)
                .placed(in: rect)
                .opacity(model.drag.hiddenSubject == .folder(tile.id) ? 0 : 1)
        } else if let app = model.apps[tile.id] {
            AppButton(model: model, app: app, size: rect.size)
                .placed(in: rect)
                .opacity(model.drag.hiddenSubject?.appIDs.contains(tile.id) == true ? 0 : 1)
        }
    }

    private func emptyText(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(LauncherColors.secondary)
            .position(model.canvas.board.center)
            .allowsHitTesting(false)
    }
}

@MainActor
struct AppButton: View {
    let model: LauncherModel
    let app: InstalledApp
    let size: CGSize
    var folderID: String?
    var presentation: FolderPresentation = .icons
    var inlineFolderSize: FolderSize?
    @State private var hovering = false

    var body: some View {
        let selected = model.selectedApps.contains(app.id)
        let focused = model.keySelection == .app(app.id, folder: folderID)
        let held = model.drag.pressedApp == .app(app.id, folder: folderID)
        let rounded = RoundedRectangle(cornerRadius: presentation == .list ? 7 : 13)
        let inlineScale = presentation == .icons && hovering && !model.editing && !model.reduceMotion
        Button {
            if model.editing { model.toggleAppSelection(app.id) }
            else { model.launch(app.id) }
        } label: {
            AppLabel(app: app, image: model.icon(for: app), size: size, insideFolder: folderID != nil,
                     presentation: presentation, inlineFolderSize: inlineFolderSize)
                .scaleEffect(held && !model.reduceMotion ? 0.96 : (inlineScale ? 1.045 : 1))
                .opacity(held ? 0.85 : 1)
                .animation(model.reduceMotion ? nil : .easeOut(duration: 0.12), value: held)
                .frame(width: size.width, height: size.height)
                .background(selected ? LauncherColors.gold.opacity(0.12) :
                                (hovering && !model.editing ? Color.white.opacity(0.055) : .clear), in: rounded)
                .overlay(alignment: .bottom) {
                    if presentation == .list {
                        Rectangle().fill(LauncherColors.line.opacity(0.55))
                            .frame(height: 1)
                            .padding(.horizontal, size.width < 108 ? 4 : 9)
                            .allowsHitTesting(false)
                    }
                }
                .overlay {
                    if focused || selected { rounded.strokeBorder(LauncherColors.gold.opacity(0.86), lineWidth: 1.4) }
                }
                .overlay(alignment: presentation == .list ? .trailing : .topTrailing) {
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(LauncherColors.gold)
                            .padding(7)
                            .accessibilityHidden(true)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(reduceMotion: model.reduceMotion))
        .onHover { isHovering in
            withAnimation(model.reduceMotion ? nil : .easeOut(duration: 0.13)) { hovering = isHovering }
        }
        .accessibilityLabel(app.name)
        .accessibilityHint(model.editing ? "按住 Command 点按以多选，或拖动以整理" : "点击打开，长按整理")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("launcher.app." + app.id)
        .help(model.editing ? app.name : "\(app.name) · 长按整理")
        .contextMenu {
            if model.editing {
                let moveSelection = selected && model.selectedApps.count > 1
                let folders = model.projected.tiles.filter { $0.folder != nil && $0.id != folderID }
                if !folders.isEmpty {
                    Menu("移到文件夹") {
                        ForEach(folders) { target in
                            Button(target.folder?.title ?? "文件夹") {
                                if moveSelection { model.moveSelection(to: target.id) }
                                else if let result = model.projected.movingApp(app.id, into: target.id) { model.apply(result) }
                            }
                        }
                    }
                }
                if moveSelection {
                    Button("从所选应用新建文件夹") { model.groupSelection() }
                }
                if folderID != nil {
                    Button("移出文件夹") {
                        let ids = moveSelection ? model.orderedSelectedApps : [app.id]
                        if let cell = model.firstAvailableCell(),
                           let result = model.projected.movingApps(ids, to: cell, in: model.canvas.grid) {
                            model.closeFolder()
                            model.apply(result)
                            if moveSelection { model.clearAppSelection() }
                            model.changePage(to: cell.page)
                        }
                    }
                }
            }
            Button("在访达中显示") {
                NSWorkspace.shared.activateFileViewerSelecting([app.url])
                model.didLaunchApp?()
            }
        }
    }

}

struct AppLabel: View {
    let app: InstalledApp
    let image: NSImage
    let size: CGSize
    let insideFolder: Bool
    var presentation: FolderPresentation = .icons
    var inlineFolderSize: FolderSize?

    @ViewBuilder
    var body: some View {
        let metrics = AppLabelMetrics(size: size, insideFolder: insideFolder, presentation: presentation,
                                      inlineFolderSize: inlineFolderSize)
        let glyph = AppGlyph(image: image, size: metrics.iconSize)
        if presentation == .list {
            HStack(spacing: metrics.spacing) {
                glyph
                if metrics.showsTitle { title(metrics.fontSize) }
                Spacer(minLength: 0)
            }
            .padding(.leading, size.width < 108 ? 3 : 8)
            .padding(.trailing, size.width < 108 ? 17 : 25)
            .frame(width: size.width, height: size.height, alignment: .leading)
        } else {
            VStack(spacing: metrics.spacing) {
                glyph
                if metrics.showsTitle {
                    title(metrics.fontSize)
                        .frame(maxWidth: max(1, size.width - 7))
                }
            }
            .frame(width: size.width, height: size.height)
        }
    }

    private func title(_ fontSize: CGFloat) -> some View {
        Text(app.name)
            .font(.system(size: fontSize, weight: .medium))
            .lineLimit(1)
            .truncationMode(.tail)
            .foregroundStyle(LauncherColors.label)
    }
}

private struct AppGlyph: View, Animatable {
    let image: NSImage
    nonisolated var size: CGFloat

    nonisolated var animatableData: CGFloat {
        get { size }
        set { size = newValue }
    }

    var body: some View {
        Image(nsImage: image)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: max(1, size), height: max(1, size))
            .accessibilityHidden(true)
    }
}

@MainActor
struct FolderCard: View {
    let model: LauncherModel
    let id: String
    let folder: AppFolder
    let size: CGSize
    var expanded = false
    var lifted = false

    var body: some View {
        let members = model.members(of: folder)
        let frame = CGRect(origin: .zero, size: size)
        let metrics = expanded
            ? FolderMetrics.expanded(in: model.canvas, count: members.count, presentation: folder.presentation).atOrigin()
            : FolderMetrics.inline(in: frame, folder: folder)
        let pages = max(1, (members.count + metrics.capacity - 1) / metrics.capacity)
        let current = expanded ? min(model.expandedPage, pages - 1) :
            model.folderPage(for: id, capacity: metrics.capacity, count: members.count)
        let selected = model.editing && model.selectedFolder == id && !expanded && !lifted
        let keyFocus = model.keySelection == .folder(id)
        let shape = RoundedRectangle(cornerRadius: expanded ? 25 : min(24, max(14, size.width * 0.12)), style: .continuous)

        ZStack {
            shape
                .fill(LauncherColors.panel.opacity(model.reduceTransparency || expanded ? 1 : 0.87))
                .overlay {
                    shape.strokeBorder(selected || keyFocus ? LauncherColors.gold.opacity(0.83) : LauncherColors.line,
                                       lineWidth: selected || keyFocus ? 1.6 : 1)
                }
            if folder.size == .compact && !expanded {
                Button {
                    if model.editing { model.selectFolder(id) } else { model.openFolder(id) }
                } label: {
                    VStack(spacing: 7) {
                        Image(systemName: "folder.fill")
                            .font(.system(size: min(38, size.width * 0.30), weight: .medium))
                            .foregroundStyle(LauncherColors.gold.opacity(0.87))
                        Text(folder.title)
                            .font(.system(size: 13, weight: .medium))
                            .lineLimit(1)
                    }
                    .frame(width: size.width, height: size.height)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle(reduceMotion: model.reduceMotion))
                .accessibilityLabel("展开「\(folder.title)」")
            } else {
                folderHeader(metrics: metrics, current: current, pages: pages, count: members.count)
                    .placed(in: metrics.header)
                folderMembers(members, metrics: metrics, current: current, pages: pages)
                    .id(folder.presentation)
                    .transition(.opacity)
                    .placed(in: metrics.body)
                if expanded, pages > 1 {
                    folderPager(current: current, pages: pages, metrics: metrics, count: members.count)
                        .position(x: frame.midX, y: frame.maxY - 21)
                }
            }
            if selected, !(model.drag.active && model.drag.resizeGuide != nil) {
                ForEach(FolderResizeGrip.allCases, id: \.self) { grip in
                    FolderResizeHandle(grip: grip, frame: frame, color: LauncherColors.gold)
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(folder.title)文件夹")
        .accessibilityIdentifier("launcher.folder." + id)
        .contextMenu {
            Button("展开文件夹") { model.openFolder(id) }
            Menu("显示方式") {
                ForEach(FolderPresentation.allCases, id: \.self) { mode in
                    Button {
                        model.setFolderPresentation(mode, id: id)
                    } label: {
                        if folder.presentation == mode { Label(mode.title, systemImage: "checkmark") }
                        else { Text(mode.title) }
                    }
                }
            }
            if model.editing {
                Button("重命名…") { model.beginRename(id) }
                Menu("调整尺寸") {
                    ForEach(FolderSize.allCases, id: \.self) { size in
                        Button(size.title) { model.setFolderSize(size, id: id) }
                    }
                }
            }
        }
        .allowsHitTesting(!lifted)
    }

    @ViewBuilder private func folderHeader(metrics: FolderMetrics, current: Int, pages: Int, count: Int) -> some View {
        HStack(spacing: 5) {
            if expanded {
                Text(folder.title)
                    .font(.system(size: 21, weight: .semibold))
                    .lineLimit(1)
                Spacer()
                Button { model.closeFolder() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 32, height: 32)
                        .background(Color.white.opacity(0.10), in: Circle())
                }
                .buttonStyle(PressStyle(reduceMotion: model.reduceMotion))
                .accessibilityLabel("关闭文件夹")
            } else {
                Button {
                    if model.editing { model.selectFolder(id) } else { model.openFolder(id) }
                } label: {
                    HStack(spacing: 4) {
                        Text(folder.title).font(.system(size: size.width < 108 ? 12 : 14, weight: .semibold))
                            .lineLimit(1)
                        if !model.editing, size.width > 109 {
                            Image(systemName: "arrow.up.right").font(.system(size: 9, weight: .semibold))
                        }
                    }
                    .padding(.horizontal, size.width < 108 ? 5 : 9)
                    .frame(height: 25)
                    .background(Color.white.opacity(0.085), in: Capsule())
                }
                .buttonStyle(PressStyle(reduceMotion: model.reduceMotion))
                .accessibilityLabel(model.editing ? "选中「\(folder.title)」" : "展开「\(folder.title)」")
                .help(model.editing ? "拖动标题以移动文件夹，连按以展开" : "展开文件夹")
                Spacer(minLength: 0)
                if pages > 1 {
                    folderPager(current: current, pages: pages, metrics: metrics, count: count)
                        .fixedSize()
                }
            }
        }
    }

    private func folderPager(current: Int, pages: Int, metrics: FolderMetrics, count: Int) -> some View {
        HStack(spacing: 2) {
            folderArrow(metrics.vertical ? "chevron.up" : "chevron.left", step: -1, enabled: current > 0,
                        capacity: metrics.capacity, count: count)
            Text("\(current + 1)/\(pages)")
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(LauncherColors.secondary)
                .accessibilityLabel("第 \(current + 1) 页，共 \(pages) 页")
            folderArrow(metrics.vertical ? "chevron.down" : "chevron.right", step: 1, enabled: current + 1 < pages,
                        capacity: metrics.capacity, count: count)
        }
    }

    private func folderArrow(_ symbol: String, step: Int, enabled: Bool, capacity: Int, count: Int) -> some View {
        Button {
            model.changeFolderPage(id, by: step, capacity: capacity, count: count, expanded: expanded)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .semibold))
                .frame(width: 16, height: 27)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(reduceMotion: model.reduceMotion))
        .disabled(!enabled)
        .opacity(enabled ? 0.95 : 0.30)
        .accessibilityLabel(step < 0 ? "文件夹上一页" : "文件夹下一页")
        .help(step < 0 ? "文件夹上一页" : "文件夹下一页")
    }

    private func folderMembers(_ members: [InstalledApp], metrics: FolderMetrics, current: Int, pages: Int) -> some View {
        let shown = model.reduceMotion ? [current] : [current - 1, current, current + 1].filter { (0..<pages).contains($0) }
        let inlineFolderSize = expanded ? nil : folder.size
        return ZStack {
            ForEach(shown, id: \.self) { page in
                ZStack {
                    let group = Array(members.dropFirst(page * metrics.capacity).prefix(metrics.capacity))
                    ForEach(Array(group.enumerated()), id: \.element.id) { index, app in
                        let item = metrics.member(index).offsetBy(dx: -metrics.body.minX, dy: -metrics.body.minY)
                        if lifted {
                            AppLabel(app: app, image: model.icon(for: app), size: item.size, insideFolder: true,
                                     presentation: folder.presentation, inlineFolderSize: inlineFolderSize)
                                .placed(in: item)
                        } else {
                            let hidden = model.drag.hiddenSubject?.appIDs.contains(app.id) == true
                            AppButton(model: model, app: app, size: item.size, folderID: id,
                                      presentation: folder.presentation, inlineFolderSize: inlineFolderSize)
                                .placed(in: item)
                                .opacity(hidden ? 0 : 1)
                        }
                    }
                }
                .frame(width: metrics.body.width, height: metrics.body.height)
                .modifier(FolderPageOffset(distance: model.reduceMotion ? 0 : CGFloat(page - current) * metrics.pageExtent,
                                           vertical: metrics.vertical))
                .allowsHitTesting(page == current)
                .accessibilityHidden(page != current)
                .transition(.opacity)
            }
        }
        .modifier(FolderGestureOffset(pose: model.paging.folderPose, key: FolderPageKey(id: id, expanded: expanded),
                                      vertical: metrics.vertical))
        .frame(width: metrics.body.width, height: metrics.body.height)
        .clipped()
    }
}

private struct FolderPageOffset: ViewModifier {
    let distance: CGFloat
    let vertical: Bool

    func body(content: Content) -> some View {
        content.offset(x: vertical ? 0 : distance, y: vertical ? distance : 0)
    }
}

@MainActor
private struct FolderGestureOffset: ViewModifier {
    let pose: FolderPagePose
    let key: FolderPageKey
    let vertical: Bool

    func body(content: Content) -> some View {
        content.modifier(FolderPageOffset(distance: pose.key == key ? pose.offset : 0, vertical: vertical))
    }
}

@MainActor
private struct LiftedTile: View {
    let model: LauncherModel
    let visual: DragVisual

    var body: some View {
        let rect = visual.frame
        let source = visual.sourceSize
        let lift = visual.lifted && !model.reduceMotion ? 1.035 : 1
        Group {
            switch visual.subject {
            case let .folder(id):
                if let folder = model.projected.tile(id)?.folder {
                    FolderCard(model: model, id: id, folder: folder, size: source, lifted: true)
                }
            case let .app(id, folder), let .batch(_, id, folder):
                if let app = model.apps[id] {
                    let sourceFolder = folder.flatMap { model.projected.tile($0)?.folder }
                    AppLabel(app: app, image: model.icon(for: app), size: source, insideFolder: folder != nil,
                             presentation: sourceFolder?.presentation ?? .icons,
                             inlineFolderSize: visual.fromExpandedFolder ? nil : sourceFolder?.size)
                        .overlay(alignment: .topTrailing) {
                            let count = visual.subject.appIDs.count
                            if count > 1 {
                                Text("\(count)")
                                    .font(.system(size: 13, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(LauncherColors.navy)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(LauncherColors.gold, in: Capsule())
                                    .padding(6)
                            }
                        }
                }
            case .resize:
                EmptyView()
            }
        }
        .scaleEffect(x: rect.width / source.width * lift, y: rect.height / source.height * lift)
        .shadow(color: .black.opacity(0.28), radius: 15, x: 0, y: 7)
        .opacity(visual.opacity)
        .frame(width: source.width, height: source.height)
        .position(rect.center)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct FolderResizeHandle: View {
    let grip: FolderResizeGrip
    let frame: CGRect
    let color: Color

    var body: some View {
        let width: CGFloat = grip.horizontal == 0 ? 16 : (grip.vertical == 0 ? 4 : 8)
        let height: CGFloat = grip.vertical == 0 ? 16 : (grip.horizontal == 0 ? 4 : 8)
        Capsule()
            .fill(color)
            .frame(width: width, height: height)
            .position(grip.handle(in: frame).center)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

@MainActor
private struct ResizeOutline: View {
    let guide: ResizeGuide

    var body: some View {
        let frame = guide.frame
        let color = guide.blocked ? LauncherColors.blocked : LauncherColors.gold
        ZStack {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(color.opacity(0.96), style: StrokeStyle(lineWidth: 1.7, dash: [5, 4]))
                .placed(in: frame)
            FolderResizeHandle(grip: guide.grip, frame: frame, color: color)
        }
        .opacity(guide.opacity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct DropOutline: View {
    let marker: DropMarker

    var body: some View {
        let color = marker.kind == .blocked ? LauncherColors.blocked : LauncherColors.gold
        RoundedRectangle(cornerRadius: marker.kind == .insertion ? 2 : 13)
            .fill(color.opacity(marker.kind == .insertion ? 0.96 : 0.11))
            .overlay {
                RoundedRectangle(cornerRadius: marker.kind == .insertion ? 2 : 13)
                    .strokeBorder(color.opacity(0.87), lineWidth: 1.5)
            }
            .placed(in: marker.rect)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

@MainActor
private struct RenamePanel: View {
    @Bindable var model: LauncherModel
    @FocusState private var nameFocused: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(0.55)
                .contentShape(Rectangle())
                .onTapGesture { model.renameID = nil }
            VStack(alignment: .leading, spacing: 15) {
                Text("重命名文件夹").font(.system(size: 20, weight: .semibold))
                TextField("名称", text: $model.renameText)
                    .textFieldStyle(.roundedBorder)
                    .focused($nameFocused)
                    .onSubmit { model.confirmRename() }
                HStack {
                    Spacer()
                    Button("取消") { model.renameID = nil }.buttonStyle(ChromeButtonStyle())
                    Button("完成") { model.confirmRename() }.buttonStyle(ChromeButtonStyle(selected: true))
                        .disabled(model.renameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(22)
            .frame(width: 360)
            .background(LauncherColors.panel, in: RoundedRectangle(cornerRadius: 20))
            .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(LauncherColors.line) }
        }
        .task { nameFocused = true }
    }
}

struct ChromeButtonStyle: ButtonStyle {
    var selected = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: selected ? .semibold : .medium))
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(selected ? LauncherColors.gold : Color.white.opacity(configuration.isPressed ? 0.19 : 0.085),
                        in: RoundedRectangle(cornerRadius: 9))
            .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(selected ? .clear : LauncherColors.line) }
            .foregroundStyle(selected ? LauncherColors.navy : LauncherColors.label)
            .opacity(configuration.isPressed && selected ? 0.84 : 1)
            .contentShape(Rectangle())
    }
}

struct PressStyle: ButtonStyle {
    var reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

private struct DeskMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.material = .hudWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

private extension View {
    func placed(in rect: CGRect) -> some View {
        frame(width: max(1, rect.width), height: max(1, rect.height)).position(rect.center)
    }
}
