import Foundation
import Testing
@testable import Cassette

@Suite("Same song under different ids")
struct SameSongTests {
    private func song(_ id: String, _ artist: String, _ title: String, _ duration: TimeInterval = 200) -> SameSong.Song {
        SameSong.Song(id: id, artist: artist, title: title, duration: duration)
    }

    @Test("одна запись из Apple и Яндекса: исполнитель в другом алфавите, название без пометок версии")
    func sameAcrossSources() {
        #expect(SameSong.isSame(song("a", "Car-Man", "Чио-Чио-сан", 298), song("b", "Кар-Мэн", "Чио-Чио-сан", 298)))
        #expect(SameSong.isSame(song("a", "Arthur Pirozhkov", "Пэрэдайс"), song("b", "Артур Пирожков", "Пэрэдайс")))
        #expect(SameSong.isSame(song("a", "KnyaZz", "Адель"), song("b", "КняZz", "Адель")))
        #expect(SameSong.isSame(song("a", "Dajte Tank (!)", "Утро"), song("b", "Дайте танк (!)", "Утро")))
        #expect(SameSong.isSame(song("a", "Korol I Shut", "Ведьма и Осёл"), song("b", "Король и Шут", "Ведьма и осёл")))
        #expect(SameSong.isSame(song("a", "Mikhail Shufutinskiy", "3-е сентября"), song("b", "Михаил Шуфутинский", "3-е сентября")))
        #expect(SameSong.isSame(song("a", "Brownsville Station", "Smokin' In the Boys Room"),
                                song("b", "Brownsville Station", "Smokin' in the Boy's Room")))
        #expect(SameSong.isSame(song("a", "Kino", "Лето", 354), song("b", "КИНО", "Кончится лето", 354)))
        #expect(SameSong.isSame(song("a", "Eagles", "Hotel California (2013 Remaster)"), song("b", "Eagles; Someone", "Hotel California")))
    }

    @Test("разные песни не склеиваются")
    func differentSongs() {
        #expect(!SameSong.isSame(song("a", "Kino", "Лето", 300), song("b", "КИНО", "Кончится лето", 354)))
        #expect(!SameSong.isSame(song("a", "Kino", "Лето"), song("b", "КИНО", "Кукушка")))
        #expect(!SameSong.isSame(song("a", "Artist", "Title t1"), song("b", "Artist", "Title t10")))
        #expect(!SameSong.isSame(song("a", "Car-Man", "Чио-Чио-сан"), song("b", "Pet Shop Boys", "Чио-Чио-сан")))
        #expect(!SameSong.isSame(song("a", "Artist", "?"), song("b", "Artist", "!")))
    }

    @Test("повтор = песня, уже звучавшая или стоящая выше; тот же id и звучавшее повтором не считаются")
    func repeatedIds() {
        let heard = [song("h1", "Car-Man", "Чио-Чио-сан"), song("now", "Kino", "Лето")]
        let queue = [song("now", "Kino", "Лето"), song("q1", "Кар-Мэн", "Чио-Чио-сан"), song("q2", "A", "X"),
                     song("q3", "a", "x"), song("q4", "B", "Y")]
        #expect(SameSong.repeatedIds(in: queue, after: heard) == ["q1", "q3"])
    }

    @Test("перемешанный список без одной песни дважды подряд")
    func spreading() {
        let items = [song("1", "Car-Man", "Чио-Чио-сан"), song("2", "Кар-Мэн", "Чио-Чио-сан"), song("3", "A", "X"), song("4", "B", "Y")]
        let spread = SameSong.spreadingAdjacent(items) { $0 }
        #expect(spread.map(\.id) == ["1", "3", "2", "4"])
        #expect(Set(spread.map(\.id)) == Set(items.map(\.id)))
    }
}
