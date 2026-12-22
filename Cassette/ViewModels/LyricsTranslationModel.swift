// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation
import NaturalLanguage
import Observation
import OSLog
import SwiftSonic
import Translation

/// Русский перевод текста одной песни. Сам перевод идёт в задаче вью (`run`), пока есть `request`:
/// ушла вью или сменился `request` — задача отменена, её ответ не применяется.
@Observable
@MainActor
final class LyricsTranslationModel {
    nonisolated enum Phase: Equatable {
        case off, downloading, translating, shown, failed(String)
    }

    nonisolated struct Request: Equatable {
        let id = UUID()
        let source: Locale.Language
        let texts: [String]
    }

    /// Кусок, который переводится целиком; перевод встаёт под строкой `lineIndex`.
    nonisolated struct Unit: Equatable {
        let lineIndex: Int
        let text: String
    }

    /// Есть что переводить и система умеет эту пару языков: иначе кнопки нет.
    private(set) var isAvailable = false
    private(set) var phase: Phase = .off
    private(set) var request: Request?
    /// Перевод по номеру строки оригинала; nil, пока не получен. Выключенный остаётся: включится сразу.
    private(set) var translations: [Int: String]?
    /// Проверка пары языков после `setLyrics`; открыта, чтобы тест дождался её, а не часов.
    private(set) var prepareTask: Task<Void, Never>?

    var isWorking: Bool { request != nil }
    var isShown: Bool { phase == .shown }
    var isOn: Bool { isWorking || isShown }

    let translator: LyricsTranslator
    private let songId: String
    private let serverId: UUID
    private let cache: LyricsTranslationCache
    private let defaults: UserDefaults

    private var units: [Unit] = []
    private var source = ""
    private var cacheKey = ""
    private var isInstalled = false

    private static let enabledKey = "cassette.lyricsTranslation"
    private static let declinedKey = "cassette.lyricsTranslationDeclined"

    init(
        songId: String,
        serverId: UUID,
        translator: LyricsTranslator? = nil,
        cache: LyricsTranslationCache? = nil,
        defaults: UserDefaults = .standard
    ) {
        self.songId = songId
        self.serverId = serverId
        self.translator = translator ?? .current
        self.cache = cache ?? .current
        self.defaults = defaults
    }

    // MARK: - Lyrics

    func setLyrics(_ lyrics: StructuredLyrics?) {
        prepareTask?.cancel()
        prepareTask = nil
        hide()
        isAvailable = false
        translations = nil
        units = lyrics.map(Self.units) ?? []

        let texts = uniqueTexts
        guard let language = Self.language(of: texts), language != "ru" else { return }
        source = language
        cacheKey = LyricsTranslationCache.key(serverId: serverId, songId: songId, language: language, texts: texts)
        if let cached = cache.read(cacheKey) {
            translations = lines(from: cached)
            isAvailable = true
            if isWanted { start() }
            return
        }
        prepareTask = Task { [weak self, translator] in
            let status = await translator.status(Locale.Language(identifier: language))
            guard let self, !Task.isCancelled, status != .unsupported else { return }
            isInstalled = status == .installed
            isAvailable = true
            // От скачивания этого языка уже отказались: само оно больше не предлагается, только по кнопке.
            if isWanted, isInstalled || !declined.contains(language) { start() }
        }
    }

    // MARK: - Button

    func toggle() {
        if isOn {
            isWanted = false
            hide()
        } else {
            isWanted = true
            declined.removeAll { $0 == source }
            start()
        }
    }

    func dismissFailure() {
        if case .failed = phase { phase = .off }
    }

    // MARK: - Work

    func run(_ request: Request, with translate: ([String]) async throws -> [String]) async {
        guard !Task.isCancelled, request == self.request else { return }
        do {
            let translated = try await translate(request.texts)
            guard !Task.isCancelled, request == self.request else { return }
            guard translated.count == request.texts.count else { throw TranslationError.internalError }
            let result = Dictionary(uniqueKeysWithValues: zip(request.texts, translated))
            cache.write(result, key: cacheKey)
            translations = lines(from: result)
            self.request = nil
            phase = .shown
        } catch {
            guard !Task.isCancelled, request == self.request else { return }
            Logger.lyrics.error("Translation failed — songId=\(self.songId, privacy: .public): \(error.logText, privacy: .public)")
            self.request = nil
            if phase == .downloading {
                declined.append(source)
                phase = .failed("Перевод не скачан. Нажми «Перевод», чтобы попробовать ещё раз")
            } else {
                phase = .failed("Не удалось перевести. Нажми «Перевод», чтобы попробовать ещё раз")
            }
        }
    }

    private func start() {
        guard translations == nil else { phase = .shown; return }
        phase = isInstalled ? .translating : .downloading
        request = Request(source: Locale.Language(identifier: source), texts: uniqueTexts)
    }

    private func lines(from result: [String: String]) -> [Int: String] {
        units.reduce(into: [:]) { shown, unit in
            // «La la la» и имена возвращаются как есть: дубль под строкой не нужен.
            guard let text = result[unit.text], text.caseInsensitiveCompare(unit.text) != .orderedSame else { return }
            shown[unit.lineIndex] = text
        }
    }

    private func hide() {
        request = nil
        phase = .off
    }

    /// Выбор общий для всех песен: модель живёт один трек.
    private var isWanted: Bool {
        get { defaults.bool(forKey: Self.enabledKey) }
        set { defaults.set(newValue, forKey: Self.enabledKey) }
    }

    private var declined: [String] {
        get { defaults.stringArray(forKey: Self.declinedKey) ?? [] }
        set { defaults.set(newValue, forKey: Self.declinedKey) }
    }

    // MARK: - Text

    private var uniqueTexts: [String] {
        var seen = Set<String>()
        return units.map(\.text).filter { seen.insert($0).inserted }
    }

    /// Синхронный текст построчно, несинхронный абзацами (без пустых строк тоже построчно).
    /// Куски без букв («♪», пустые) не переводятся.
    nonisolated static func units(of lyrics: StructuredLyrics) -> [Unit] {
        let lines = lyrics.line.map { $0.value.trimmingCharacters(in: .whitespacesAndNewlines) }
        var units = lines.enumerated().map { Unit(lineIndex: $0.offset, text: $0.element) }
        if !lyrics.synced {
            let paragraphs = units.split { $0.text.isEmpty }
            if paragraphs.count > 1 {
                units = paragraphs.compactMap { lines in
                    lines.last.map { Unit(lineIndex: $0.lineIndex, text: lines.map(\.text).joined(separator: "\n")) }
                }
            }
        }
        return units.filter { $0.text.contains(where: \.isLetter) }
    }

    /// По самому тексту: тег языка с сервера бывает неверным или пустым.
    nonisolated static func language(of texts: [String]) -> String? {
        NLLanguageRecognizer.dominantLanguage(for: texts.joined(separator: "\n"))?.rawValue
    }
}
