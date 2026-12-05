# Карта кода: Cassette

Код 59703 строк, тесты 16375. Лимит среза 6000. Тесты Rust внутри файлов (`tests_from` в map.json) в код не входят.

## Срезы
- FAT01 .github, Cassette/App, Cassette/CarPlay, и ещё 1: 2367 строк, 17 файлов
- FAT02 Cassette/DesignSystem/Components/AddMusicSheet.swift…TrackSkipSwipeModifier.swift: 5557 строк, 51 файлов
- FAT03 Cassette: DesignSystem/Components/TrackSwipe.swift, и ещё 4: 2301 строк, 26 файлов
- FAT04 Cassette: Models, ObservableState, Services/Cache: 4965 строк, 57 файлов
- FAT05 Cassette/Services/Implementations/ArtworkImageCache.swift…PlaybackSessionService.swift: 4954 строк, 19 файлов
- FAT06 Cassette/Services: и ещё 2: 5824 строк, 20 файлов
- FAT07 Cassette: Services/ListenBrainz, Services/Networking, и ещё 6: 3727 строк, 47 файлов
- FAT08 Cassette/ViewModels: 2730 строк, 23 файлов
- FAT09 Cassette/Views/Browse/AddToPlaylistSheet.swift…RadioListView.swift: 5922 строк, 16 файлов
- FAT10 Cassette/Views: Browse/SongsListView.swift, Discover, Main: 5514 строк, 14 файлов
- FAT11 Cassette/Views/Onboarding: 1457 строк, 9 файлов
- FAT12 Cassette/Views/Platform: 4613 строк, 17 файлов
- FAT13 Cassette/Views/Settings: 1895 строк, 10 файлов
- FAT14 Cassette/Views/Wave: 4628 строк, 13 файлов
- FAT15 Cassette/Views/Wrapped, fr.mathieu-dubart.CassetteWidgets, и ещё 1: 3249 строк, 39 файлов

## Самые большие файлы
- Cassette/Services/Implementations/PlayerService.swift: 2925
- Cassette/Views/Main/FullPlayerView.swift: 1497
- Cassette/Views/Browse/PlaylistDetailView.swift: 1142
- Cassette/ObservableState/WaveModel.swift: 1000
- Cassette/Views/Browse/ArtistDetailView.swift: 950
- Cassette/Services/Implementations/DownloadService.swift: 917
- Cassette/Views/Platform/macOS/FullPlayerExpandedView.swift: 817
- Cassette/Views/Main/HomeView.swift: 797
- Cassette/Views/Browse/AlbumDetailView.swift: 713
- Cassette/DesignSystem/Components/AddMusicSheet.swift: 706
- Cassette/Services/Implementations/LibraryService.swift: 633
- Cassette/Views/Wave/WaveScreen.swift: 633
- Cassette/DesignSystem/Components/ItemContextMenus.swift: 629
- Cassette/Services/Implementations/ArtworkImageCache.swift: 625
- Cassette/Views/Main/SearchView.swift: 621

## Чаще всего меняются (6 мес.)
- Cassette/Views/Main/FullPlayerView.swift: 91 коммитов, 1497 строк
- Cassette/Views/Browse/PlaylistDetailView.swift: 63 коммитов, 1142 строк
- Cassette/Services/Implementations/PlayerService.swift: 48 коммитов, 2925 строк
- Cassette/Views/Browse/AlbumDetailView.swift: 39 коммитов, 713 строк
- Cassette/Views/Browse/ArtistDetailView.swift: 38 коммитов, 950 строк
- Cassette/Views/Wave/WaveScreen.swift: 23 коммитов, 633 строк
- Cassette/App/CassetteApp.swift: 23 коммитов, 231 строк
- Cassette/App/AppContainer.swift: 21 коммитов, 429 строк
- Cassette/Views/Main/HomeView.swift: 21 коммитов, 797 строк
- Cassette/Services/Implementations/DownloadService.swift: 21 коммитов, 917 строк
- Cassette/Views/Main/MainTabView.swift: 19 коммитов, 324 строк
- Cassette/ObservableState/WaveModel.swift: 18 коммитов, 1000 строк
- Cassette/Views/Browse/SongsListView.swift: 18 коммитов, 347 строк
- Cassette/DesignSystem/Theming/PlaylistThemedBackground.swift: 18 коммитов, 114 строк
- Cassette/Services/Implementations/LibraryService.swift: 17 коммитов, 633 строк

## Повторы (блоки от 12 строк в зоне, всего 52; по срезу: slices[].dups в map.json)
- Cassette/Views/Browse/EditPlaylistSheet.swift:239-292 (54) = Cassette/Views/Browse/PlaylistDetailView.swift:633, Cassette/Views/Browse/CreatePlaylistSheet.swift:158
- Cassette/Views/Browse/DownloadedView.swift:73-126 (54) = Cassette/Views/Browse/DownloadedView.swift:132
- Cassette/DesignSystem/Components/ItemContextMenus.swift:123-171 (49) = Cassette/DesignSystem/Components/SongRow.swift:167, Cassette/Views/Main/QueueView.swift:285
- Cassette/Views/Onboarding/ServerFormView.swift:63-107 (45) = Cassette/Views/Settings/EditServerView.swift:165
- Cassette/Views/Browse/AlbumDetailView.swift:563-601 (39) = Cassette/Views/Browse/PlaylistDetailView.swift:942
- Cassette/DesignSystem/Components/ItemContextMenus.swift:250-286 (37) = Cassette/DesignSystem/Components/ItemContextMenus.swift:385
- Cassette/Views/Browse/EditPlaylistSheet.swift:122-151 (30) = Cassette/Views/Browse/PlaylistDetailView.swift:301, Cassette/Views/Browse/CreatePlaylistSheet.swift:89
- Cassette/Views/Browse/PlaylistListView.swift:307-336 (30) = Cassette/DesignSystem/Components/PlaylistGridCell.swift:60
- Cassette/Views/Wrapped/Components/WrappedTopAlbumsSection.swift:72-101 (30) = Cassette/Views/Wrapped/Components/WrappedTopArtistsSection.swift:84
- Cassette/ViewModels/AlbumDetailViewModel.swift:88-112 (25) = Cassette/ViewModels/ArtistDetailViewModel.swift:98, Cassette/ViewModels/PlaylistDetailViewModel.swift:160
- Cassette/Views/Browse/ArtistDetailView.swift:746-769 (24) = Cassette/Views/Platform/macOS/ArtistDetailMacOS.swift:185
- Cassette/Views/Browse/PlaylistDetailView.swift:374-394 (21) = Cassette/Views/Browse/AlbumDetailView.swift:251
- Cassette/Views/Main/FullPlayerView.swift:266-285 (20) = Cassette/Views/Main/FullPlayerView.swift:563
- Cassette/Views/Main/MiniPlayerAccessoryView.swift:115-134 (20) = Cassette/Views/Main/MiniPlayerAccessoryView.swift:73
- Cassette/DesignSystem/Components/ItemContextMenus.swift:198-216 (19) = Cassette/DesignSystem/Components/ItemContextMenus.swift:326
- Cassette/DesignSystem/Components/SongRow.swift:229-246 (18) = Cassette/DesignSystem/Components/ItemContextMenus.swift:157, Cassette/Views/Main/QueueView.swift:322
- Cassette/Views/Onboarding/OnboardingCacheStepView.swift:62-79 (18) = Cassette/Views/Onboarding/OnboardingExternalProvidersStepView.swift:94, Cassette/Views/Onboarding/OnboardingListenBrainzStepView.swift:92
- Cassette/ViewModels/EditServerViewModel.swift:80-96 (17) = Cassette/ViewModels/OnboardingViewModel.swift:69
- Cassette/Views/Platform/macOS/PlaylistDetailMacOS.swift:257-273 (17) = Cassette/Views/Platform/macOS/AlbumDetailMacOS.swift:142, Cassette/Views/Platform/macOS/ArtistDetailMacOS.swift:328
- Cassette/Views/Main/FullPlayerView.swift:326-342 (17) = Cassette/Views/Main/FullPlayerView.swift:766
- Cassette/Views/Settings/EditServerView.swift:200-216 (17) = Cassette/Views/Onboarding/ServerFormView.swift:91
- Cassette/Views/Wrapped/Components/WrappedStatHero.swift:87-103 (17) = Cassette/Views/Wrapped/Story/Slides/WrappedMinutesSlide.swift:67
- Cassette/Views/Platform/macOS/PlaylistDetailMacOS.swift:164-179 (16) = Cassette/Views/Platform/macOS/AlbumDetailMacOS.swift:111
- Cassette/Views/Main/MiniPlayerAccessoryView.swift:190-205 (16) = Cassette/Views/Wave/WavePlayingElsewhereRow.swift:87
- Cassette/DesignSystem/Components/ItemContextMenus.swift:17-31 (15) = Cassette/DesignSystem/Components/ItemContextMenus.swift:61
