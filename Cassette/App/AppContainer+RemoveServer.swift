// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation
import OSLog
import SwiftData

extension AppContainer {
    /// Стирает с устройства сервер и всё, что с него пришло: пароль, музыку, закреплённое, историю.
    /// Сервер уходит первым: не удалился он, остальное на месте и можно повторить.
    func removeServer(id: UUID) async throws {
        await playerService.stop()
        try await serverService.removeServer(id: id)
        await sessionService.clear()

        await DownloadsViewModel(modelContainer: modelContainer, downloadService: downloadService,
                                 serverState: serverState).clearAll()
        await audioStreamCache.clearAllForServer(id)
        await widgetSyncService.forgetHistory()
        waveModel.forgetAsks()

        let context = ModelContext(modelContainer)
        for item in (try? context.fetch(FetchDescriptor<PinnedItem>())) ?? [] where item.serverId == id {
            guard let type = PinnedItemType(rawValue: item.itemType) else { continue }
            _ = pinService.unpin(itemType: type, itemId: item.itemId)
        }
        let key = id.uuidString
        do {
            try context.delete(model: FavoriteRecord.self, where: #Predicate { $0.serverId == id })
            try context.delete(model: PlaylistCoverChoice.self, where: #Predicate { $0.serverId == id })
            try context.delete(model: SearchHistoryEntry.self, where: #Predicate { $0.serverId == key })
            try context.delete(model: PlaybackEvent.self, where: #Predicate { $0.serverId == key })
            try context.save()
        } catch {
            Logger.server.error("Server data cleanup failed: \(error.logText, privacy: .public)")
        }
    }
}
