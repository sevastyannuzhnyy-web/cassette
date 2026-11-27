// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

#if os(macOS)
import Foundation

/// Разделы рейки в порядке показа.
nonisolated enum SidebarSection: String, Hashable, Identifiable, CaseIterable {
    case wave
    case home
    case radio
    case freshReleases
    case wrapped
    case albums
    case artists
    case songs
    case playlists
    case favorites
    case downloads

    var id: String { rawValue }

    var displayLabel: String {
        switch self {
        case .wave:          return "Волна"
        case .home:          return "Главная"
        case .radio:         return "Радио"
        case .freshReleases: return "Новинки"
        case .wrapped:       return "Итоги"
        case .albums:        return "Альбомы"
        case .artists:       return "Исполнители"
        case .songs:         return "Треки"
        case .playlists:     return "Плейлисты"
        case .favorites:     return "Избранное"
        case .downloads:     return "Загрузки"
        }
    }

    var systemImage: String {
        switch self {
        case .wave:          return "waveform"
        case .home:          return "house"
        case .radio:         return "antenna.radiowaves.left.and.right"
        case .freshReleases: return "sparkles"
        case .wrapped:       return "play.square.stack"
        case .albums:        return "square.stack"
        case .artists:       return "music.mic"
        case .songs:         return "music.note"
        case .playlists:     return "music.note.list"
        case .favorites:     return "star"
        case .downloads:     return "arrow.down.circle"
        }
    }

    /// Группы рейки: между ними отступ. Волна отдельно, потом слушать, потом медиатека.
    var group: Int {
        switch self {
        case .wave: return 0
        case .home, .radio, .freshReleases, .wrapped: return 1
        case .albums, .artists, .songs, .playlists, .favorites, .downloads: return 2
        }
    }

    /// Цифра ⌘1…⌘0. Итоги без неё: разделов одиннадцать, а цифр десять.
    var shortcutDigit: Character? {
        switch self {
        case .wave:          return "1"
        case .home:          return "2"
        case .radio:         return "3"
        case .freshReleases: return "4"
        case .wrapped:       return nil
        case .albums:        return "5"
        case .artists:       return "6"
        case .songs:         return "7"
        case .playlists:     return "8"
        case .favorites:     return "9"
        case .downloads:     return "0"
        }
    }
}

nonisolated enum SidebarDestination: Hashable {
    case section(SidebarSection)
    case pinned(String) // PinnedItem.id — "{type}:{itemId}"
}
#endif
