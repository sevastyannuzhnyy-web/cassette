// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation
import SwiftSonic
import Testing
import Translation
@testable import Cassette

private struct Offline: Error {}

/// Отдельные настройки и папка кэша на каждый тест: тесты идут параллельно.
@MainActor
private final class Sandbox {
    let suite = "LyricsTranslationTests.\(UUID().uuidString)"
    let defaults: UserDefaults
    let cache: LyricsTranslationCache
    let serverId = UUID()

    init() {
        defaults = UserDefaults(suiteName: suite)!
        cache = LyricsTranslationCache(directory: URL.temporaryDirectory.appending(path: suite))
    }

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: URL.temporaryDirectory.appending(path: suite))
    }

    func model(
        song: String = "song-1",
        lyrics: StructuredLyrics = english,
        status: LanguageAvailability.Status = .installed
    ) async -> LyricsTranslationModel {
        let model = LyricsTranslationModel(
            songId: song, serverId: serverId,
            translator: LyricsTranslator(status: { _ in status }, translate: nil),
            cache: cache, defaults: defaults
        )
        model.setLyrics(lyrics)
        await model.prepareTask?.value
        return model
    }
}

nonisolated private func lyrics(_ lines: [String], lang: String? = "en", synced: Bool = true) -> StructuredLyrics {
    StructuredLyrics(
        lang: lang, synced: synced,
        line: lines.enumerated().map { Line(value: $0.element, start: synced ? $0.offset * 1000 : nil) }
    )
}

nonisolated private let english = lyrics([
    "I walk the empty street tonight", "", "♪",
    "And no one knows my name", "I walk the empty street tonight",
])

nonisolated private func fake(_ texts: [String]) async throws -> [String] { texts.map { "ru " + $0 } }

@Suite("Перевод текста песни")
@MainActor
struct LyricsTranslationTests {

    @Test func russianSongHasNoButtonWhateverTheServerTagSays() async {
        let box = Sandbox()
        let model = await box.model(lyrics: lyrics(["Белый снег, серый лёд", "На растрескавшейся земле"], lang: "en"))
        #expect(!model.isAvailable)
    }

    @Test func unknownServerTagStillGetsButton() async {
        let box = Sandbox()
        #expect(await box.model(lyrics: lyrics(english.line.map(\.value), lang: "xxx")).isAvailable)
    }

    @Test func unsupportedPairHasNoButton() async {
        let box = Sandbox()
        #expect(await !box.model(status: .unsupported).isAvailable)
    }

    @Test func repeatsAreSentOnceAndBlanksNever() async throws {
        let box = Sandbox()
        let model = await box.model()
        model.toggle()
        let request = try #require(model.request)
        #expect(request.texts == ["I walk the empty street tonight", "And no one knows my name"])

        await model.run(request, with: fake)
        #expect(model.phase == .shown)
        #expect(model.translations == [
            0: "ru I walk the empty street tonight",
            3: "ru And no one knows my name",
            4: "ru I walk the empty street tonight",
        ])
    }

    @Test func choiceSurvivesTheNextSong() async {
        let box = Sandbox()
        let first = await box.model()
        #expect(!first.isOn)
        first.toggle()

        let second = await box.model(song: "song-2")
        #expect(second.isOn)
        second.toggle()

        #expect(await !box.model(song: "song-3").isOn)
    }

    @Test func cacheAnswersWithoutTranslator() async throws {
        let box = Sandbox()
        let first = await box.model()
        first.toggle()
        await first.run(try #require(first.request), with: fake)

        let again = await box.model(status: .unsupported)
        #expect(again.isAvailable)
        #expect(again.request == nil)
        #expect(again.isShown)
        #expect(again.translations == first.translations)

        // Тот же id, другой текст: старый перевод не подходит.
        let changed = await box.model(lyrics: lyrics(["Completely different words are here now"]))
        #expect(changed.translations == nil)
        #expect(changed.request != nil)
    }

    @Test func lateAnswerDoesNotStickToNewLyrics() async throws {
        let box = Sandbox()
        let model = await box.model()
        model.toggle()
        let request = try #require(model.request)

        // Текст сменился, пока переводчик работал.
        await model.run(request) { texts in
            model.setLyrics(lyrics(["Completely different words are here now"]))
            return texts.map { "ru " + $0 }
        }
        await model.prepareTask?.value
        #expect(model.translations == nil)
        #expect(model.request != request)
        #expect(model.isWorking)
    }

    @Test func cancelledTaskAppliesNothing() async throws {
        let box = Sandbox()
        let model = await box.model()
        model.toggle()
        let request = try #require(model.request)

        let task = Task {
            await model.run(request) { texts in
                withUnsafeCurrentTask { $0?.cancel() }
                return texts.map { "ru " + $0 }
            }
        }
        await task.value
        #expect(model.translations == nil)
        // Запрос цел: лист открыли снова, вью начнёт его заново.
        #expect(model.request == request)
    }

    @Test func errorKeepsTheOriginalAndNextTapRetries() async throws {
        let box = Sandbox()
        let model = await box.model()
        model.toggle()
        await model.run(try #require(model.request)) { _ in throw Offline() }

        guard case .failed = model.phase else { Issue.record("Ждали ошибку, фаза \(model.phase)"); return }
        #expect(!model.isOn)
        #expect(model.isAvailable)
        #expect(model.translations == nil)

        model.toggle()
        await model.run(try #require(model.request), with: fake)
        #expect(model.phase == .shown)
    }

    @Test func declinedDownloadIsNotOfferedAgainUntilTapped() async throws {
        let box = Sandbox()
        let model = await box.model(status: .supported)
        model.toggle()
        #expect(model.phase == .downloading)
        await model.run(try #require(model.request)) { _ in throw CocoaError(.userCancelled) }

        let next = await box.model(song: "song-2", status: .supported)
        #expect(next.isAvailable)
        #expect(next.request == nil)
        next.toggle()
        #expect(next.phase == .downloading)
    }

    @Test func unsyncedTextIsTranslatedByParagraph() {
        let text = lyrics(["One", "Two", "", "♪", "", "Three", "Four", ""], synced: false)
        #expect(LyricsTranslationModel.units(of: text) == [
            .init(lineIndex: 1, text: "One\nTwo"),
            .init(lineIndex: 6, text: "Three\nFour"),
        ])
    }

    @Test func unsyncedTextWithoutBlankLinesIsTranslatedByLine() {
        let text = lyrics(["One", "Two", ""], synced: false)
        #expect(LyricsTranslationModel.units(of: text) == [
            .init(lineIndex: 0, text: "One"),
            .init(lineIndex: 1, text: "Two"),
        ])
    }
}
