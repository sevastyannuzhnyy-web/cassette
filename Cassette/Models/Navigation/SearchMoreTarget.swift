nonisolated enum SearchMoreKind: Hashable, Sendable {
    case songs, albums
}

/// «Все песни» и «Все альбомы» из результатов поиска: полный список того же запроса.
nonisolated struct SearchMoreTarget: Hashable {
    let query: String
    let kind: SearchMoreKind
}
