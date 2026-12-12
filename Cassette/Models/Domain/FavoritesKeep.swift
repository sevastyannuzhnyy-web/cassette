// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation

/// «Держать Любимое в телефоне»: что скачать и что можно убрать. Чистые функции без сети и диска,
/// исполняет их `FavoritesKeeper`.
nonisolated enum FavoritesKeep {

    /// Список Любимого с сервера. `unavailable` = getStarred не удался или сети нет: тогда ничего не удаляется.
    enum Starred: Sendable {
        case loaded([SameSong.Song])
        case unavailable
    }

    struct Plan: Equatable, Sendable {
        /// Песни Любимого, которых нет в телефоне, в порядке списка.
        var download: [String] = []
        /// Файлы, скачанные ради Любимого, которые можно удалить сейчас.
        var remove: [String] = []
    }

    /// `owned` — песни, скачанные ради Любимого (с тем, по чему SameSong узнаёт одну песню под разными id);
    /// `protected` — песни скачанных альбомов и плейлистов, их файлы не трогаются никогда.
    /// Удаляется только своё, только по загруженному списку, только если песни нет в нём под этим id
    /// и под другим id она уже в телефоне или её там нет вовсе: сначала новый id, потом старый.
    static func plan(starred: Starred, onDisk: Set<String>, owned: [SameSong.Song], protected: Set<String>) -> Plan {
        guard case .loaded(let songs) = starred else { return Plan() }
        var queued = Set<String>()
        let download = songs.map(\.id).filter { !onDisk.contains($0) && queued.insert($0).inserted }
        let starredIds = Set(songs.map(\.id))
        let remove = owned.filter { song in
            guard onDisk.contains(song.id), !starredIds.contains(song.id), !protected.contains(song.id) else { return false }
            return songs.allSatisfy { !SameSong.isSame($0, song) || onDisk.contains($0.id) }
        }
        return Plan(download: download, remove: remove.map(\.id))
    }

    // MARK: - Место

    /// Свободным остаётся около 2 ГБ: телефон без места хуже, чем недокачанное Любимое.
    static let reserveBytes: Int64 = 2_000_000_000

    /// Сколько первых песен очереди влезает, оставив `reserve` свободным. Неизвестное свободное место не ограничивает.
    static func affordableCount(sizes: [Int64], freeBytes: Int64?, reserve: Int64 = reserveBytes) -> Int {
        guard let freeBytes else { return sizes.count }
        var budget = freeBytes - reserve
        var count = 0
        for size in sizes {
            guard size <= budget else { break }
            budget -= size
            count += 1
        }
        return count
    }

    /// Примерный размер файла в формате загрузки: оригинал по размеру с сервера, перекодировка по битрейту.
    static func estimatedBytes(duration: Int?, size: Int?, bitRate: Int?, format: DownloadFormat) -> Int64 {
        let seconds = Int64(max(duration ?? 0, 0))
        guard let target = format.subsonicMaxBitRate else {
            if let size, size > 0 { return Int64(size) }
            return Int64(bitRate ?? 320) * 125 * seconds
        }
        return Int64(min(target, bitRate ?? target)) * 125 * seconds
    }

    // MARK: - Подписи

    /// «412 песен, около 3,1 ГБ».
    static func caption(songs: Int, bytes: Int64) -> String {
        guard songs > 0 else { return "В Любимом пока нет песен" }
        return "\(songsText(songs)), около \(sizeText(bytes))"
    }

    /// «Удалить 412 песен из телефона?»
    static func removeQuestion(_ count: Int) -> String {
        "Удалить \(count) \(count.ruForm("песню", "песни", "песен")) из телефона?"
    }

    static func songsText(_ count: Int) -> String {
        "\(count) \(count.ruForm("песня", "песни", "песен"))"
    }

    /// Гигабайты с одним знаком после запятой, меньше гигабайта мегабайты; неразрывный пробел перед единицей.
    static func sizeText(_ bytes: Int64) -> String {
        let gigabytes = Double(bytes) / 1_000_000_000
        if gigabytes >= 1 {
            let rounded = (gigabytes * 10).rounded() / 10
            let text = rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded)
            return text.replacingOccurrences(of: ".", with: ",") + "\u{00A0}ГБ"
        }
        let megabytes = max(1, Int((Double(bytes) / 1_000_000).rounded()))
        return "\(megabytes)\u{00A0}МБ"
    }

    /// Состояние докачки для строки «Любимое · N из M».
    enum Status: Equatable, Sendable {
        case idle
        case syncing
        case waitingForWiFi
        case waitingForNetwork
        case waitingForPassword
        /// Место кончилось: в телефоне `fit` песен из Любимого.
        case outOfSpace(fit: Int)
        /// Часть песен не скачалась; повтор при следующем лайке, сети или открытии «Загрузок».
        case someFailed
    }

    static func progressLine(onDisk: Int, total: Int) -> String {
        "Любимое · \(onDisk) из \(total)"
    }

    /// Вторая строка: почему не всё скачано. `nil`, когда объяснять нечего.
    static func statusLine(_ status: Status, remaining: Int, total: Int) -> String? {
        switch status {
        case .outOfSpace(let fit):
            return "Хватило на \(fit) из \(total)"
        case .waitingForWiFi where remaining > 0:
            return "Ждёт Wi-Fi · \(songsText(remaining))"
        case .waitingForNetwork where remaining > 0:
            return "Ждёт сеть · \(songsText(remaining))"
        case .waitingForPassword where remaining > 0:
            return "Ждёт пароль · \(songsText(remaining))"
        case .someFailed where remaining > 0:
            return "Не скачалось · \(songsText(remaining))"
        case .syncing where remaining > 0:
            return "Скачивается · \(songsText(remaining))"
        default:
            return nil
        }
    }
}
