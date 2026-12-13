import Foundation
import Observation

struct HistoryEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    let date: Date
    let freedBytes: UInt64
    let names: [String]
    var trashed: [TrashedItem]

    var trashedBytes: UInt64 {
        trashed.reduce(0) { $0 + $1.bytes }
    }

    var totalBytes: UInt64 {
        freedBytes + trashedBytes
    }
}

@MainActor
@Observable
final class CleanHistory {
    static let limit = 100

    private(set) var entries: [HistoryEntry]
    @ObservationIgnored private let fileURL: URL?

    init(fileURL: URL? = CleanHistory.defaultFileURL) {
        self.fileURL = fileURL
        entries = fileURL
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? Self.decoder.decode([HistoryEntry].self, from: $0) } ?? []
    }

    nonisolated static var defaultFileURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("SpaceBar/history.json")
    }

    var totalBytes: UInt64 {
        entries.reduce(0) { $0 + $1.totalBytes }
    }

    var firstDate: Date? {
        entries.last?.date
    }

    func record(_ entry: HistoryEntry) {
        guard entry.totalBytes > 0 || !entry.trashed.isEmpty else { return }
        entries.insert(entry, at: 0)
        entries = Array(entries.prefix(Self.limit))
        save()
    }

    func removeTrashed(_ restored: Set<TrashedItem>) {
        for index in entries.indices {
            entries[index].trashed.removeAll(where: restored.contains)
        }
        save()
    }

    private func save() {
        guard let fileURL, let data = try? Self.encoder.encode(entries) else { return }
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? data.write(to: fileURL, options: .atomic)
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
