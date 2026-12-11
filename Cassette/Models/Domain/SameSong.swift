import Foundation

/// Одна песня под разными id. В библиотеке одна запись лежит дважды: из Apple («Car-Man — Чио-Чио-сан»)
/// и из Яндекса («Кар-Мэн — Чио-Чио-сан»), так что сравнение по id пропускает повтор.
/// То же правило у сервера волны (same_song в waveapi.py).
nonisolated enum SameSong {
    struct Song: Sendable, Equatable {
        let id: String
        let artist: String
        let title: String
        let duration: TimeInterval
    }

    /// Тот же исполнитель (в любом алфавите) и то же название без пометок версии в скобках или после « - »;
    /// или все слова одного названия есть в другом при той же длительности («Лето» у Kino и «Кончится лето» у КИНО).
    static func isSame(_ a: Song, _ b: Song) -> Bool { Key(a).matches(Key(b)) }

    /// Id тех из `songs`, что повторяют песню, звучавшую раньше: в `heard` или выше в `songs`.
    /// Звучавшее (id из `heard`, в том числе играющее) повтором не считается.
    static func repeatedIds(in songs: [Song], after heard: [Song] = []) -> Set<String> {
        let heardIds = Set(heard.map(\.id))
        var seen: [String: [Key]] = [:]
        for song in heard {
            let key = Key(song)
            seen[key.artist, default: []].append(key)
        }
        var repeated: Set<String> = []
        for song in songs {
            let key = Key(song)
            if !heardIds.contains(song.id), seen[key.artist, default: []].contains(where: { $0.id != key.id && $0.matches(key) }) {
                repeated.insert(song.id)
            } else {
                seen[key.artist, default: []].append(key)
            }
        }
        return repeated
    }

    /// Порядок без одной песни дважды подряд: повтор меняется местами с ближайшей дальше другой песней.
    static func spreadingAdjacent<T>(_ items: [T], song: (T) -> Song) -> [T] {
        var items = items
        var keys = items.map { Key(song($0)) }
        for index in keys.indices.dropFirst() where keys[index - 1].matches(keys[index]) {
            if let other = keys[(index + 1)...].firstIndex(where: { !keys[index - 1].matches($0) }) {
                items.swapAt(index, other)
                keys.swapAt(index, other)
            }
        }
        return items
    }

    /// Ключи песни считаются один раз: транслитерация ICU не бесплатна, а очередь бывает в тысячи песен.
    private struct Key {
        let id: String
        let artist: String
        let words: [String]
        let duration: TimeInterval

        init(_ song: Song) {
            id = song.id
            artist = SameSong.artistKey(song.artist)
            words = SameSong.titleWords(song.title)
            duration = song.duration
        }

        func matches(_ other: Key) -> Bool {
            if id == other.id { return true }
            guard artist == other.artist, !words.isEmpty, !other.words.isEmpty else { return false }
            if words.joined() == other.words.joined() { return true }
            let (short, long) = words.count <= other.words.count ? (words, other.words) : (other.words, words)
            return Set(short).isSubset(of: long) && duration > 0 && other.duration > 0 && abs(duration - other.duration) <= 2
        }
    }

    /// Исполнитель латиницей без гласных: «Car-Man» и «Кар-Мэн», «KnyaZz» и «КняZz» сходятся.
    static func artistKey(_ artist: String) -> String {
        let lower = artist.lowercased()
        let first = lower.range(of: #",|&| feat\.? | ft\.? | x |;|/"#, options: .regularExpression)
            .map { String(lower[..<$0.lowerBound]) } ?? lower
        let latin = self.latin(first)
        var key = ""
        for c in latin where !"aeiou".contains(c) && key.last != c { key.append(c) }
        return key.isEmpty ? latin : key
    }

    static func titleWords(_ title: String) -> [String] {
        let base = title.replacingOccurrences(of: #"\s*[(\[].*$|\s+-\s+.*$"#, with: "", options: .regularExpression)
        return (base.isEmpty ? title : base)
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map { latin(String($0)) }
            .filter { !$0.isEmpty }
    }

    private static func latin(_ text: String) -> String {
        var s = (text.applyingTransform(.toLatin, reverse: false) ?? text)
            .folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
            .lowercased()
        // Латинская запись русских имён («Pirozhkov») против транслитерации ICU («Pirožkov» → «pirozkov»)
        let spellings = [("shch", "s"), ("sch", "s"), ("zh", "z"), ("ch", "c"), ("sh", "s"), ("kh", "h"), ("ts", "c"),
                         ("ph", "f"), ("th", "t"), ("w", "v"), ("c", "k"), ("q", "k"), ("x", "ks"), ("y", "i"), ("j", "i")]
        for (from, to) in spellings {
            s = s.replacingOccurrences(of: from, with: to)
        }
        return String(s.unicodeScalars.filter { $0.isASCII && CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }
}

extension DisplayableSong {
    nonisolated var sameSong: SameSong.Song { SameSong.Song(id: id, artist: artist ?? "", title: title, duration: duration) }
}

extension WaveTrack {
    nonisolated var sameSong: SameSong.Song { SameSong.Song(id: id, artist: artist, title: title, duration: TimeInterval(duration)) }
}
