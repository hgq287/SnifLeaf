//
//  SessionArchiveService.swift
//  SnifLeaf-macOS
//
//  Saves and reopens SnifLeaf capture sessions (.snifleaf-session.json).
//

import Foundation
import SnifLeafDomain

struct SnifLeafSessionArchive: Codable, Equatable {
    let formatVersion: Int
    let exportedAt: Date
    let appVersion: String
    let entries: [SnifLeafDomain.LogEntry]

    init(
        formatVersion: Int = 1,
        exportedAt: Date = Date(),
        appVersion: String = "1.0",
        entries: [SnifLeafDomain.LogEntry]
    ) {
        self.formatVersion = formatVersion
        self.exportedAt = exportedAt
        self.appVersion = appVersion
        self.entries = entries
    }
}

enum SessionArchiveService {
    static let fileExtension = "snifleaf-session.json"

    static func encode(_ entries: [SnifLeafDomain.LogEntry], appVersion: String = "1.0") throws -> Data {
        let archive = SnifLeafSessionArchive(appVersion: appVersion, entries: entries)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(archive)
    }

    static func decode(from data: Data) throws -> SnifLeafSessionArchive {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let archive = try? decoder.decode(SnifLeafSessionArchive.self, from: data) {
            return archive
        }
        // Also accept a plain array of LogEntry exported from SnifLeaf JSON export.
        let plainEntries = try decoder.decode([SnifLeafDomain.LogEntry].self, from: data)
        return SnifLeafSessionArchive(entries: plainEntries)
    }

    /// Strips database row IDs so imported entries get fresh local IDs without colliding.
    static func preparedForImport(_ entries: [SnifLeafDomain.LogEntry]) -> [SnifLeafDomain.LogEntry] {
        entries.map { entry in
            var copy = entry
            copy.id = nil
            return copy
        }
    }
}
