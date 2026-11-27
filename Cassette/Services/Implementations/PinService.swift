// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation
import SwiftData
import OSLog
import Observation

/// Наблюдаемый: меню «Закрепить / Открепить» читает `isPinned` и перерисовывается сразу после
/// закрепления где угодно. Пишет в закреплённые только этот сервис, поэтому `pinnedIds` после
/// каждой его записи совпадает с хранилищем, которое рейка читает через @Query.
@Observable
@MainActor
final class PinService: PinServiceProtocol {
    @ObservationIgnored private let modelContext: ModelContext
    @ObservationIgnored private var widgetSyncService: WidgetSyncService?
    /// Составные id закреплённых (`тип:id`), как `PinnedItem.id`.
    private(set) var pinnedIds: Set<String> = []

    init(modelContainer: ModelContainer) {
        // Isolated background context — NOT mainContext. Using mainContext here
        // caused every pin/unpin to call mainContext.save(), which triggered
        // @Query<SearchHistoryEntry> to re-evaluate and re-apply all @Model
        // property setters, producing a cascade of 40+ observation fires per
        // pin action. Background context saves notify the store coordinator
        // but do not directly flush the main context, decoupling pin writes
        // from the search history @Query.
        let ctx = ModelContext(modelContainer)
        ctx.autosaveEnabled = false
        self.modelContext = ctx
        refreshPinnedIds()
    }

    func setWidgetSyncService(_ service: WidgetSyncService) {
        widgetSyncService = service
    }

    // MARK: - Query

    func isPinned(itemType: PinnedItemType, itemId: String) -> Bool {
        pinnedIds.contains("\(itemType.rawValue):\(itemId)")
    }

    func currentPinnedCount() -> Int {
        let descriptor = FetchDescriptor<PinnedItem>()
        return (try? modelContext.fetchCount(descriptor)) ?? 0
    }

    // MARK: - Pin

    func pin(
        itemType: PinnedItemType,
        itemId: String,
        displayName: String,
        displaySubtitle: String,
        coverArtId: String?,
        serverId: UUID,
        at index: Int?
    ) throws {
        guard !isPinned(itemType: itemType, itemId: itemId) else { return }
        let item = PinnedItem(
            itemType: itemType,
            itemId: itemId,
            displayName: displayName,
            displaySubtitle: displaySubtitle,
            coverArtId: coverArtId,
            serverId: serverId,
            sortOrder: 0
        )
        try insert(item, at: index)
    }

    func restore(_ snapshot: PinSnapshot) throws {
        guard !isPinned(itemType: snapshot.itemType, itemId: snapshot.itemId) else { return }
        let item = PinnedItem(
            itemType: snapshot.itemType,
            itemId: snapshot.itemId,
            displayName: snapshot.displayName,
            displaySubtitle: snapshot.displaySubtitle,
            coverArtId: snapshot.coverArtId,
            serverId: snapshot.serverId,
            sortOrder: 0
        )
        item.pinnedDate = snapshot.pinnedDate
        try insert(item, at: snapshot.sortOrder)
    }

    /// Один путь вставки для закрепления и «Вернуть»: место зажато в пределы, остальные сдвигаются.
    private func insert(_ item: PinnedItem, at index: Int?) throws {
        var all = fetchAllSorted()
        guard all.count < PinLimits.maxItems else { throw PinError.limitReached }
        let position = min(max(index ?? all.count, 0), all.count)
        modelContext.insert(item)
        all.insert(item, at: position)
        renumber(all)
        try? modelContext.save()
        refreshPinnedIds()
        Logger.pin.info("Pinned \(item.itemType, privacy: .public) \(item.itemId, privacy: .public) at position \(position, privacy: .public)")
        syncWidget()
    }

    // MARK: - Unpin

    @discardableResult
    func unpin(itemType: PinnedItemType, itemId: String) -> PinSnapshot? {
        let compositeId = "\(itemType.rawValue):\(itemId)"
        var all = fetchAllSorted()
        guard let index = all.firstIndex(where: { $0.id == compositeId }) else { return nil }
        let item = all.remove(at: index)
        let snapshot = PinSnapshot(
            itemType: itemType,
            itemId: itemId,
            displayName: item.displayName,
            displaySubtitle: item.displaySubtitle,
            coverArtId: item.coverArtId,
            serverId: item.serverId,
            pinnedDate: item.pinnedDate,
            sortOrder: index
        )

        modelContext.delete(item)
        renumber(all)
        try? modelContext.save()
        refreshPinnedIds()
        Logger.pin.info("Unpinned \(itemType.rawValue, privacy: .public) \(itemId, privacy: .public)")
        syncWidget()
        return snapshot
    }

    // MARK: - Update

    func updateCoverArtId(itemType: PinnedItemType, itemId: String, newCoverArtId: String?) {
        guard let item = fetchItem(compositeId: "\(itemType.rawValue):\(itemId)") else { return }
        item.coverArtId = newCoverArtId
        try? modelContext.save()
        Logger.pin.debug("Updated coverArtId for \(itemType.rawValue, privacy: .public) \(itemId, privacy: .public) → \(newCoverArtId ?? "<nil>", privacy: .public)")
    }

    // MARK: - Reorder

    /// `items` may come from another context (a view's @Query): their order is written to this
    /// service's own context, and to the passed copies too so the caller's view stays in step.
    func reorder(items: [PinnedItem]) {
        let order = items.map(\.id)
        for (index, item) in items.enumerated() where item.sortOrder != index {
            item.sortOrder = index
        }
        let mine = fetchAllSorted()
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        // Anything the caller did not list keeps its relative order after the listed ones.
        let sorted = mine.enumerated().sorted { lhs, rhs in
            (rank[lhs.element.id] ?? order.count + lhs.offset) < (rank[rhs.element.id] ?? order.count + rhs.offset)
        }.map(\.element)
        renumber(sorted)
        try? modelContext.save()
        Logger.pin.info("Reordered \(items.count, privacy: .public) pinned items")
        syncWidget()
    }

    // MARK: - Helpers

    private func fetchItem(compositeId: String) -> PinnedItem? {
        var descriptor = FetchDescriptor<PinnedItem>(
            predicate: #Predicate<PinnedItem> { $0.id == compositeId }
        )
        descriptor.fetchLimit = 1
        return try? modelContext.fetch(descriptor).first
    }

    private func fetchAllSorted() -> [PinnedItem] {
        let descriptor = FetchDescriptor<PinnedItem>(sortBy: [SortDescriptor(\PinnedItem.sortOrder)])
        return (try? modelContext.fetch(descriptor)) ?? []
    }

    private func refreshPinnedIds() {
        let ids = Set(fetchAllSorted().map(\.id))
        if ids != pinnedIds { pinnedIds = ids }
    }

    private func renumber(_ items: [PinnedItem]) {
        for (index, item) in items.enumerated() where item.sortOrder != index {
            item.sortOrder = index
        }
    }

    private func syncWidget() {
        let ws = widgetSyncService
        Task { await ws?.syncPinned() }
    }
}
