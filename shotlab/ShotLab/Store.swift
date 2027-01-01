import Foundation

/// The kept recordings: a folder each, in the app's Documents, so they show in
/// Files and Finder too. Nothing leaves the phone unless it's shared.
final class Store: ObservableObject {
    @Published private(set) var all: [Recording] = []
    static let folder = URL.documentsDirectory.appending(path: "Recordings")

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()
    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    init() { load() }

    func load() {
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        let dirs = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? []
        all = dirs
            .compactMap { try? Self.decoder.decode(Recording.self, from: Data(contentsOf: $0.appending(path: "about.json"))) }
            .sorted { $0.date > $1.date }
    }

    func url(_ r: Recording) -> URL { Self.folder.appending(path: r.id) }

    /// Moves a finished recording in from the temporary folder.
    func keep(_ r: Recording, from temp: URL) throws {
        try Self.encoder.encode(r).write(to: temp.appending(path: "about.json"))
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: temp, to: url(r))
        load()
    }

    func delete(_ r: Recording) {
        try? FileManager.default.removeItem(at: url(r))
        load()
    }

    /// One zip of every recording, to AirDrop to the Mac.
    func zipAll() throws -> URL {
        var failure: NSError?
        var result: Result<URL, Error> = .failure(CocoaError(.fileWriteUnknown))
        NSFileCoordinator().coordinate(readingItemAt: Self.folder, options: .forUploading, error: &failure) { made in
            let day = Date.now.formatted(.iso8601.year().month().day())
            let out = FileManager.default.temporaryDirectory.appending(path: "ShotLab recordings \(day).zip")
            result = Result {
                try? FileManager.default.removeItem(at: out)
                try FileManager.default.copyItem(at: made, to: out)
                return out
            }
        }
        if let failure { throw failure }
        return try result.get()
    }
}
