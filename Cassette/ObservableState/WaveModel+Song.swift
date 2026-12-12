import Foundation

extension WaveModel {
    /// Песня из поиска: играет она одна, дальше волна от неё. Тот же путь, что тап в «Что включить?».
    func play(song: DisplayableSong) async {
        await play(pick: WavePick(track: WaveTrack(song: song), reason: "", loved: false))
    }
}
