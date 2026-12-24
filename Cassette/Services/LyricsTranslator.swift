// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import CryptoKit
import Foundation
import Translation

/// Чем переводить строки текста на русский; подменяется в тестах.
struct LyricsTranslator {
    static let target = Locale.Language(identifier: "ru")

    var status: @MainActor (_ source: Locale.Language) async -> LanguageAvailability.Status
    /// nil — системный `TranslationSession`: его выдаёт только вью через `.translationTask`.
    var translate: (@MainActor ([String]) async throws -> [String])?

    static let system = LyricsTranslator(status: { source in
        #if targetEnvironment(simulator)
        return .unsupported // Translation в симуляторе не работает
        #else
        return await LanguageAvailability().status(from: source, to: target)
        #endif
    })

    static var current: LyricsTranslator {
        #if DEBUG
        if let fake { return fake }
        #endif
        return system
    }

    #if DEBUG
    /// MOOZIG_FAKE_TRANSLATION=1 — перевод-заглушка, =fail — ошибка вместо перевода.
    static var fake: LyricsTranslator? {
        guard let mode = ProcessInfo.processInfo.environment["MOOZIG_FAKE_TRANSLATION"] else { return nil }
        return LyricsTranslator(status: { _ in .supported }, translate: { texts in
            try await Task.sleep(for: .seconds(1))
            guard mode != "fail" else { throw TranslationError.internalError }
            return texts.map { "[ru] " + $0 }
        })
    }
    #endif
}

/// Готовые переводы файлами в Caches: оригинал → перевод, файл на песню, язык и текст.
nonisolated struct LyricsTranslationCache: Sendable {
    /// nil — не хранить.
    let directory: URL?

    @MainActor static var current: LyricsTranslationCache {
        #if DEBUG
        // Заглушка не должна остаться в кэше вместо настоящего перевода.
        if LyricsTranslator.fake != nil { return LyricsTranslationCache(directory: nil) }
        #endif
        return LyricsTranslationCache(directory: URL.cachesDirectory.appending(path: "LyricsTranslations"))
    }

    static func key(serverId: UUID, songId: String, language: String, texts: [String]) -> String {
        let parts = [serverId.uuidString, songId, language] + texts
        return SHA256.hash(data: Data(parts.joined(separator: "\u{0}").utf8))
            .map { String(format: "%02x", $0) }.joined()
    }

    func read(_ key: String) -> [String: String]? {
        guard let directory, let data = try? Data(contentsOf: file(key, in: directory)) else { return nil }
        return try? JSONDecoder().decode([String: String].self, from: data)
    }

    func write(_ translations: [String: String], key: String) {
        guard let directory, let data = try? JSONEncoder().encode(translations) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: file(key, in: directory), options: .atomic)
    }

    private func file(_ key: String, in directory: URL) -> URL {
        directory.appending(path: key + ".json")
    }
}
