import AppKit
import Foundation
import LauncherCore

struct InstalledApp: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    let path: String
    let modified: Date?
    let search: SearchTerms

    var url: URL { URL(fileURLWithPath: path, isDirectory: true) }
}

enum AppCatalog {
    static var roots: [URL] {
        let manager = FileManager.default
        return [
            manager.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true),
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications", isDirectory: true)
        ]
    }

    @MainActor
    static func registeredSystemApps() -> [URL] {
        ["com.apple.Safari", "com.apple.finder"].compactMap {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)
        }
    }

    static func scan(excluding bundleID: String?, registeredSystemApps: [URL]) -> [InstalledApp] {
        let manager = FileManager.default
        var apps: [String: InstalledApp] = [:]
        for root in roots {
            guard let enumerator = manager.enumerator(
                at: root, includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }
            for case let url as URL in enumerator where url.pathExtension.lowercased() == "app" {
                enumerator.skipDescendants()
                if let app = record(at: url), app.id != bundleID, apps[app.id] == nil {
                    apps[app.id] = app
                }
            }
        }
        for url in registeredSystemApps {
            if let app = record(at: url), app.id != bundleID, apps[app.id] == nil {
                apps[app.id] = app
            }
        }
        return apps.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func record(at path: URL) -> InstalledApp? {
        let url = path.resolvingSymlinksInPath().standardizedFileURL
        guard let bundle = Bundle(url: url), let info = bundle.infoDictionary,
              let executable = bundle.executableURL, FileManager.default.isExecutableFile(atPath: executable.path),
              (info["LSBackgroundOnly"] as? Bool) != true else { return nil }

        let id = bundle.bundleIdentifier?.lowercased() ?? url.path
        let fileName = path.deletingPathExtension().lastPathComponent
        let localized = bundle.localizedInfoDictionary
        let chineseName = chineseNames[id]
        let prefersChinese = Locale.preferredLanguages.first?.hasPrefix("zh") == true
        let name = (prefersChinese ? chineseName : nil) ??
            localized?["CFBundleDisplayName"] as? String ??
            localized?["CFBundleName"] as? String ??
            info["CFBundleDisplayName"] as? String ?? fileName
        let aliases = [
            name, fileName, info["CFBundleName"] as? String, info["CFBundleDisplayName"] as? String, chineseName
        ].compactMap { $0 }
        return InstalledApp(
            id: id, name: name, path: url.path,
            modified: try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
            search: SearchTerms(names: aliases)
        )
    }

    static func firstLayout(for apps: [InstalledApp]) -> LauncherLayout {
        var available = Set(apps.map(\.id))
        var tiles: [PlacedTile] = []

        func add(_ bundleID: String, _ column: Int, _ row: Int) {
            guard available.remove(bundleID) != nil else { return }
            tiles.append(PlacedTile(id: bundleID, location: GridLocation(page: 0, column: column, row: row)))
        }

        func folder(_ id: String, _ title: String, _ size: FolderSize, _ column: Int, _ ids: [String]) {
            let members = ids.filter { available.contains($0) }
            guard members.count >= 2 else { return }
            available.subtract(members)
            tiles.append(PlacedTile(
                id: id, location: GridLocation(page: 0, column: column, row: 1),
                folder: AppFolder(title: title, size: size, members: members)
            ))
        }

        let favorites = [
            "com.apple.safari", "com.apple.mail", "com.apple.ical", "com.apple.reminders",
            "com.apple.mobilesms", "com.apple.photos", "com.apple.music"
        ]
        for (column, id) in favorites.enumerated() { add(id, column, 0) }
        folder("folder.work", "工作", .large, 0, [
            "com.apple.iwork.keynote", "com.apple.iwork.numbers", "com.apple.iwork.pages",
            "com.apple.notes", "com.apple.freeform", "com.apple.textedit", "com.apple.dictionary",
            "com.apple.addressbook", "com.apple.voicememos", "com.apple.automator", "com.apple.passwords",
            "com.apple.ibooksx", "com.apple.clock", "com.apple.stocks"
        ])
        folder("folder.studio", "创作", .square, 3, [
            "com.apple.preview", "com.apple.screenshot.launcher", "com.apple.image_capture", "com.apple.fontbook"
        ])
        folder("folder.tools", "工具", .vertical, 5, [
            "com.apple.terminal", "com.apple.activitymonitor"
        ])
        add("com.apple.systempreferences", 6, 1)
        add("com.apple.appstore", 6, 2)
        add("com.apple.calculator", 3, 3)
        add("com.apple.maps", 4, 3)
        add("com.apple.shortcuts", 5, 3)
        add("com.apple.finder", 6, 3)
        guard !tiles.isEmpty else {
            var layout = LauncherLayout()
            layout.appendApplications(apps.map(\.id))
            return layout
        }
        let remainder = apps.lazy.map(\.id).filter { available.contains($0) }
        var pending = remainder.makeIterator()
        for row in 0 ..< GridSize.standard.rows {
            for column in 0 ..< GridSize.standard.columns {
                let cell = GridLocation(page: 0, column: column, row: row)
                if !tiles.contains(where: { $0.contains(cell) }), let app = pending.next() {
                    tiles.append(PlacedTile(id: app, location: cell))
                }
            }
        }
        var layout = LauncherLayout(tiles: tiles)
        layout.appendApplications(Array(IteratorSequence(pending)))
        return layout
    }

    private static let chineseNames: [String: String] = [
        "com.apple.safari": "Safari 浏览器", "com.apple.mail": "邮件", "com.apple.ical": "日历",
        "com.apple.reminders": "提醒事项", "com.apple.mobilesms": "信息", "com.apple.photos": "照片",
        "com.apple.music": "音乐", "com.apple.systempreferences": "系统设置", "com.apple.appstore": "App Store",
        "com.apple.calculator": "计算器", "com.apple.maps": "地图", "com.apple.shortcuts": "快捷指令",
        "com.apple.finder": "访达", "com.apple.notes": "备忘录", "com.apple.freeform": "无边记",
        "com.apple.textedit": "文本编辑", "com.apple.dictionary": "词典", "com.apple.addressbook": "通讯录",
        "com.apple.voicememos": "语音备忘录", "com.apple.automator": "自动操作", "com.apple.passwords": "密码",
        "com.apple.ibooksx": "图书", "com.apple.clock": "时钟", "com.apple.stocks": "股市",
        "com.apple.preview": "预览", "com.apple.screenshot.launcher": "截屏", "com.apple.image_capture": "图像捕捉",
        "com.apple.fontbook": "字体册", "com.apple.terminal": "终端", "com.apple.activitymonitor": "活动监视器",
        "com.apple.diskutility": "磁盘工具", "com.apple.console": "控制台", "com.apple.weather": "天气",
        "com.apple.iwork.keynote": "Keynote 讲演", "com.apple.iwork.numbers": "Numbers 表格",
        "com.apple.iwork.pages": "Pages 文稿"
    ]
}

@MainActor
final class CatalogWatcher {
    private var sources: [any DispatchSourceFileSystemObject] = []

    init(onChange: @escaping @MainActor @Sendable () -> Void) {
        for root in AppCatalog.roots.prefix(2) {
            let descriptor = open(root.path, O_EVTONLY)
            guard descriptor >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: descriptor, eventMask: [.write, .rename, .delete], queue: .main
            )
            source.setCancelHandler { close(descriptor) }
            source.setEventHandler { Task { @MainActor in onChange() } }
            sources.append(source)
            source.resume()
        }
    }

    func stop() {
        for source in sources { source.cancel() }
        sources.removeAll()
    }
}
