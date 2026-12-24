import Foundation

/// 앱과 위젯이 함께 쓰는 App Group 폴더의 JSON 파일.
public enum SnapshotStore {
    static var url: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "DBAppGroup") as? String else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("snapshot.json")
    }

    public static func load() -> Snapshot? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: data)
    }

    public static func save(_ snapshot: Snapshot) throws {
        guard let url else { return }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(snapshot).write(to: url, options: .atomic)
    }
}
