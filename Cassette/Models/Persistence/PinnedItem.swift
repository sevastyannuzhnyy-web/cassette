// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation
import SwiftData
import CoreTransferable
import UniformTypeIdentifiers

nonisolated enum PinnedItemType: String, CaseIterable, Codable, Sendable {
    case album
    case playlist
}

extension UTType {
    /// Альбом или плейлист, который тянут в рейку. Живёт только внутри приложения.
    nonisolated static let cassettePinRef = UTType(exportedAs: "com.seva.cassette.pin-ref")
    /// То же, но вытащенное из самой рейки: только его принимает контент, чтобы открепить.
    nonisolated static let cassetteRailPin = UTType(exportedAs: "com.seva.cassette.rail-pin")
}

/// Что тянут в рейку: достаточно, чтобы закрепить без запроса к серверу.
nonisolated struct PinRef: Codable, Hashable, Sendable, Transferable {
    let itemType: PinnedItemType
    let itemId: String
    let displayName: String
    let displaySubtitle: String
    let coverArtId: String?
    /// Тянут из самой рейки: бросок в рейку меняет порядок, бросок на контент открепляет.
    var fromRail: Bool = false

    /// Тот же ключ, что `PinnedItem.id`.
    var pinId: String { "\(itemType.rawValue):\(itemId)" }

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .cassetteRailPin).exportingCondition { $0.fromRail }
        CodableRepresentation(contentType: .cassettePinRef)
    }
}

/// Persists an item pinned to HomeView. Stores a metadata snapshot so the
/// pinned grid renders immediately at launch without a network round-trip.
@Model
final class PinnedItem {
    @Attribute(.unique) var id: String  // "{type}:{itemId}", e.g. "album:abc123"
    var itemType: String
    var itemId: String
    var pinnedDate: Date
    var sortOrder: Int
    var serverId: UUID
    var displayName: String
    var displaySubtitle: String
    var coverArtId: String?

    init(
        itemType: PinnedItemType,
        itemId: String,
        displayName: String,
        displaySubtitle: String,
        coverArtId: String?,
        serverId: UUID,
        sortOrder: Int
    ) {
        self.itemType = itemType.rawValue
        self.itemId = itemId
        self.id = "\(itemType.rawValue):\(itemId)"
        self.displayName = displayName
        self.displaySubtitle = displaySubtitle
        self.coverArtId = coverArtId
        self.serverId = serverId
        self.sortOrder = sortOrder
        self.pinnedDate = Date()
    }
}
