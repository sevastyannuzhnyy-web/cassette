// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import CoreTransferable
import OSLog
import SwiftUI
import UniformTypeIdentifiers

/// Готовая карточка для листа «Поделиться»: всегда PNG 1080×1920.
nonisolated struct WrappedShareImage: Transferable, Sendable {
    let year: Int
    let png: Data

    var title: String { "Мой \(String(year)) в Moozig" }
    var fileName: String { "\(title).png" }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { $0.png }
            .suggestedFileName { $0.fileName }
    }
}

/// Карточка последнего экрана истории: догружает обложку альбома года и собирает картинку заранее,
/// чтобы «Поделиться» открывалось сразу.
@Observable
final class WrappedShareCardModel {
    enum Phase {
        case preparing
        case ready(WrappedShareImage)
        case failed
    }

    private(set) var card: WrappedShareCardView
    private(set) var phase = Phase.preparing

    @ObservationIgnored private var isPreparing = false
    @ObservationIgnored private let loadCover: () async -> PlatformImage?
    /// `@MainActor` spelled out: Swift 6.2 passes a broken argument to a stored async closure that only infers it,
    /// and the card crashed the app.
    @ObservationIgnored private let render: @MainActor (WrappedShareCardView) async -> Data?

    init(
        year: Int,
        data: WrappedData,
        loadCover: @escaping () async -> PlatformImage?,
        render: @escaping @MainActor (WrappedShareCardView) async -> Data?
    ) {
        card = WrappedShareCardView(year: year, data: data)
        self.loadCover = loadCover
        self.render = render
    }

    /// Вызов во время сборки ничего не делает: картинка собирается одна.
    func prepare() async {
        guard !isPreparing else { return }
        isPreparing = true
        defer { isPreparing = false }
        phase = .preparing

        if card.cover == nil { card.cover = await loadCover() }
        guard !Task.isCancelled else { return }
        guard let png = await render(card) else {
            Logger.wrappedStory.error("[STORY] share card render failed")
            phase = .failed
            return
        }
        phase = .ready(WrappedShareImage(year: card.year, png: png))
    }
}
