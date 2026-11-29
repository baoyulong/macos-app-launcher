import Foundation
import LauncherCore

struct SavedArrangement: Codable, Sendable {
    var version = 1
    var layout: LauncherLayout
    var lastPage: Int
}

final class LauncherStorage: Sendable {
    private let directory: URL
    private let writer = DispatchQueue(label: "local.launcher.storage", qos: .utility)

    init(directory: URL? = nil) {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.directory = directory ?? support.appendingPathComponent("应用台", isDirectory: true)
    }

    func arrangement() -> SavedArrangement? {
        guard let record: SavedArrangement = load("layout.json"), record.version == 1,
              record.layout.validated(in: .standard) else { return nil }
        return record
    }

    func cachedApps() -> [InstalledApp] {
        load("catalog.json") ?? []
    }

    func save(_ arrangement: SavedArrangement, onFailure: @escaping @Sendable (String) -> Void) {
        write(arrangement, to: "layout.json", onFailure: onFailure)
    }

    func saveCache(_ apps: [InstalledApp]) {
        write(apps, to: "catalog.json")
    }

    func flush() {
        writer.sync {}
    }

    private func load<T: Decodable>(_ name: String) -> T? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent(name)) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private func write<T: Encodable & Sendable>(
        _ value: T, to name: String, onFailure: @escaping @Sendable (String) -> Void = { _ in }
    ) {
        let directory = directory
        writer.async {
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let data = try JSONEncoder().encode(value)
                try data.write(to: directory.appendingPathComponent(name), options: .atomic)
            } catch {
                onFailure(error.localizedDescription)
            }
        }
    }
}
