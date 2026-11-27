// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Testing
import Foundation
import SwiftData
@testable import Cassette

@MainActor
@Suite("PinService — закреплённые в рейке")
struct PinServiceTests {
    private let serverId = UUID()

    private func makeService() throws -> (PinService, ModelContext) {
        let container = try ModelContainer.cassette(inMemory: true)
        return (PinService(modelContainer: container), ModelContext(container))
    }

    private func pinAlbum(_ service: PinService, _ id: String, at index: Int? = nil) throws {
        try service.pin(
            itemType: .album, itemId: id, displayName: "Album \(id)", displaySubtitle: "Artist",
            coverArtId: "cover-\(id)", serverId: serverId, at: index
        )
    }

    /// Порядок в хранилище глазами другого контекста, как его видит @Query рейки.
    private func storedOrder(_ context: ModelContext) throws -> [String] {
        let descriptor = FetchDescriptor<PinnedItem>(sortBy: [SortDescriptor(\PinnedItem.sortOrder)])
        return try context.fetch(descriptor).map(\.itemId)
    }

    @Test("Больше шести: старого лимита нет, потолок — PinLimits.maxItems")
    func pinsPastOldLimitUpToCeiling() throws {
        let (service, _) = try makeService()
        for index in 0..<PinLimits.maxItems {
            try pinAlbum(service, "a\(index)")
        }
        #expect(service.currentPinnedCount() == PinLimits.maxItems)
        #expect(PinLimits.maxItems > 6)
        #expect(throws: PinError.limitReached) { try pinAlbum(service, "overflow") }
        #expect(service.currentPinnedCount() == PinLimits.maxItems)
    }

    @Test("Закрепление в нужное место сдвигает остальных")
    func pinAtIndex() throws {
        let (service, context) = try makeService()
        try pinAlbum(service, "a")
        try pinAlbum(service, "b")
        try pinAlbum(service, "c", at: 1)
        try pinAlbum(service, "d", at: 99)
        #expect(try storedOrder(context) == ["a", "c", "b", "d"])
    }

    @Test("Повторное закрепление ничего не меняет")
    func pinTwiceIsNoOp() throws {
        let (service, context) = try makeService()
        try pinAlbum(service, "a")
        try pinAlbum(service, "b")
        try pinAlbum(service, "a", at: 1)
        #expect(try storedOrder(context) == ["a", "b"])
    }

    @Test("Перестановка сохраняется, даже если элементы из чужого контекста")
    func reorderFromOtherContext() throws {
        let (service, context) = try makeService()
        for id in ["a", "b", "c"] { try pinAlbum(service, id) }
        // Рейка передаёт объекты своего @Query, а не контекста сервиса.
        var items = try context.fetch(FetchDescriptor<PinnedItem>(sortBy: [SortDescriptor(\PinnedItem.sortOrder)]))
        items.insert(items.removeLast(), at: 0)
        service.reorder(items: items)
        #expect(try storedOrder(ModelContext(context.container)) == ["c", "a", "b"])
        #expect(items.map(\.sortOrder) == [0, 1, 2])
    }

    @Test("«Вернуть» ставит ровно туда же, с той же датой")
    func unpinThenRestore() throws {
        let (service, context) = try makeService()
        for id in ["a", "b", "c", "d"] { try pinAlbum(service, id) }
        let originalDate = try context.fetch(FetchDescriptor<PinnedItem>()).first { $0.itemId == "b" }?.pinnedDate

        let snapshot = try #require(service.unpin(itemType: .album, itemId: "b"))
        #expect(snapshot.sortOrder == 1)
        #expect(!service.isPinned(itemType: .album, itemId: "b"))
        #expect(try storedOrder(ModelContext(context.container)) == ["a", "c", "d"])

        try service.restore(snapshot)
        let fresh = ModelContext(context.container)
        #expect(try storedOrder(fresh) == ["a", "b", "c", "d"])
        let restored = try fresh.fetch(FetchDescriptor<PinnedItem>()).first { $0.itemId == "b" }
        #expect(restored?.sortOrder == 1)
        #expect(restored?.pinnedDate == originalDate)
        #expect(restored?.coverArtId == "cover-b")
    }

    @Test("Открепить незакреплённое — пусто, без «Вернуть»")
    func unpinMissing() throws {
        let (service, _) = try makeService()
        #expect(service.unpin(itemType: .playlist, itemId: "nope") == nil)
    }
}
