// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation

nonisolated enum PinLimits {
    /// Потолок закреплённых. Рейка прокручивается, так что это защита от разрастания, а не дизайн;
    /// виджет берёт только первые из них.
    static let maxItems = 50
}

nonisolated enum PinError: Error, LocalizedError {
    case limitReached

    var errorDescription: String? {
        switch self {
        case .limitReached: "Закреплено уже \(PinLimits.maxItems). Открепи что-нибудь, чтобы закрепить новое."
        }
    }
}

/// Всё о закреплённом на момент открепления, чтобы «Вернуть» поставило его ровно как было.
nonisolated struct PinSnapshot: Equatable, Sendable {
    let itemType: PinnedItemType
    let itemId: String
    let displayName: String
    let displaySubtitle: String
    let coverArtId: String?
    let serverId: UUID
    let pinnedDate: Date
    /// Место в порядке на момент открепления.
    let sortOrder: Int
}

@MainActor
protocol PinServiceProtocol: AnyObject {
    /// Закрепляет на `index` (nil — в конец). Уже закреплённое не трогает.
    func pin(
        itemType: PinnedItemType,
        itemId: String,
        displayName: String,
        displaySubtitle: String,
        coverArtId: String?,
        serverId: UUID,
        at index: Int?
    ) throws
    /// Возвращает снимок снятого для «Вернуть»; nil, если не было закреплено.
    @discardableResult
    func unpin(itemType: PinnedItemType, itemId: String) -> PinSnapshot?
    /// Ставит снятое обратно на прежнее место с прежней датой.
    func restore(_ snapshot: PinSnapshot) throws
    func isPinned(itemType: PinnedItemType, itemId: String) -> Bool
    func reorder(items: [PinnedItem])
    func currentPinnedCount() -> Int
    /// Updates the stored cover art ID for a pinned item. No-op if not pinned.
    func updateCoverArtId(itemType: PinnedItemType, itemId: String, newCoverArtId: String?)
}

extension PinServiceProtocol {
    func pin(
        itemType: PinnedItemType,
        itemId: String,
        displayName: String,
        displaySubtitle: String,
        coverArtId: String?,
        serverId: UUID
    ) throws {
        try pin(
            itemType: itemType, itemId: itemId,
            displayName: displayName, displaySubtitle: displaySubtitle,
            coverArtId: coverArtId, serverId: serverId, at: nil
        )
    }
}
