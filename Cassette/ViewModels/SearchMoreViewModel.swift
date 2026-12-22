import Foundation
import SwiftSonic

/// Полный список песен или альбомов одного запроса, страницами.
@Observable
@MainActor
final class SearchMoreViewModel {
    nonisolated static let pageSize = 50

    let target: SearchMoreTarget
    private(set) var songs: [DisplayableSong] = []
    private(set) var albums: [AlbumID3] = []
    private(set) var isLoading = false
    private(set) var isComplete = false
    private(set) var error: UserFacingError?

    private let libraryService: any LibraryServiceProtocol
    private var offset = 0
    private var seen: Set<String> = []

    init(target: SearchMoreTarget, libraryService: any LibraryServiceProtocol) {
        self.target = target
        self.libraryService = libraryService
    }

    func loadNext() async {
        guard !isLoading, !isComplete else { return }
        isLoading = true
        error = nil
        defer { isLoading = false }
        do {
            let page = try await libraryService.search(target.query, more: target.kind, offset: offset, count: Self.pageSize)
            let received: Int
            let fresh: Int
            switch target.kind {
            case .songs:
                let new = (page.song ?? []).filter { seen.insert($0.id).inserted }
                songs += new.map { DisplayableSong(from: $0) }
                (received, fresh) = (page.song?.count ?? 0, new.count)
            case .albums:
                let new = (page.album ?? []).filter { seen.insert($0.id).inserted }
                albums += new
                (received, fresh) = (page.album?.count ?? 0, new.count)
            }
            offset += received
            // Страница без новых id: сервер не понимает смещение, дальше был бы бесконечный круг.
            isComplete = received < Self.pageSize || fresh == 0
        } catch where Task.isCancelled {
            // Экран закрыли или строка ушла с экрана: это не ошибка.
        } catch {
            self.error = UserFacingError.from(error)
        }
    }
}
