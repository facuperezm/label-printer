import Foundation

public enum LibraryError: LocalizedError {
    case invalid
    case unreadable(String)
    public var errorDescription: String? {
        switch self {
        case .invalid: "El archivo tiene datos inválidos o pertenece a otra versión."
        case .unreadable(let file): "No se pudo leer \(file). El archivo original se conservó."
        }
    }
}

/// History is stored separately so editing a design never rewrites the Bluetooth log.
public struct LibraryStore: Sendable {
    public let folder: URL
    private var designsURL: URL { folder.appendingPathComponent("library.json") }
    private var historyURL: URL { folder.appendingPathComponent("history.json") }

    public init(folder: URL = URL.applicationSupportDirectory.appendingPathComponent("Label Studio", isDirectory: true)) {
        self.folder = folder
    }

    public func loadLibrary() throws -> StudioLibrary {
        let library = try read(StudioLibrary.self, from: designsURL) ?? StudioLibrary()
        guard library.isValid else { throw LibraryError.invalid }
        return library
    }

    public func saveLibrary(_ library: StudioLibrary) throws {
        guard library.isValid else { throw LibraryError.invalid }
        try write(library, to: designsURL)
    }

    public func loadHistory() throws -> [PrintRecord] {
        try read([PrintRecord].self, from: historyURL) ?? []
    }

    public func saveHistory(_ records: [PrintRecord]) throws {
        try write(records, to: historyURL)
    }

    private func read<T: Decodable>(_ type: T.Type, from url: URL) throws -> T? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do { return try JSONDecoder().decode(type, from: Data(contentsOf: url)) }
        catch { throw LibraryError.unreadable(url.lastPathComponent) }
    }

    private func write(_ value: some Encodable, to url: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(value).write(to: url, options: .atomic)
    }
}
