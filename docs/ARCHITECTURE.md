# Устройство Moozig: части, потоки, данные и грабли

## Части и откуда читать

- `Cassette/App/AppContainer.swift`: собирает все сервисы и модели, начинать отсюда. Там же `waveModel` и `favoritesKeeper` («Держать Любимое в телефоне»). Модель загрузки песен создаёт сам `SearchView`.
- Вход: `CassetteApp.swift` и `CarPlaySceneDelegate.swift` зовут `AppContainer.launched()`; порядок шагов запуска в `AppLaunchSteps+Live.swift` и `AppLauncher.swift`.
- Слои: `Views` и `ViewModels` → `ObservableState` → `Services`. Состояние воспроизведения только у `PlayerService` и `PlayerState`, URL для игры только через `MediaResolver`.
- Subsonic идёт через SwiftSonic. Волна (`WaveClient`) и загрузка песен (`SongFetchClient`) ходят своим `URLSession`: это не Subsonic API.
- Сервера волны и загрузки песен (`waveapi.py`, `getsong.py`) в этом репо нет, они на хосте сервера в `~/music-tools/`. Контракты: `docs/wave-api.md`, `docs/song-fetch-api.md`.
- `fr.mathieu-dubart.CassetteWidgets/`: виджеты; обмен с приложением через app group `group.com.seva.cassette` (`SharedStorage`).

## Где лежат данные

- SwiftData: основной контейнер `ModelContainer.cassette(inMemory:)`, позиция воспроизведения в отдельном `ModelContainer.session(inMemory:)`.
- `PlaybackSession` остаётся в схеме основного контейнера, хотя туда не пишется: без него старые базы не откроются. В отдельный контейнер вынесен, чтобы сохранение каждые 5 с не перерисовывало `@Query` списков.
- Скачанное: `Documents/app.cassette/downloads`. Пароль и свои заголовки сервера: только Keychain.
- Кэш карты волны: `wave-map-<hash>.json` в Caches, обновляется по ETag.

## Экраны

- Корень на iPhone и iPad `MainTabView`, на macOS `RootViewMacOS` (рейка); выбирает `RootView`.
- `MainTabView`: вкладки `AppTab`, по умолчанию волна. На iPhone это `WavePicksScreen` («Что включить?»), на iPad и macOS `WaveScreen`.
- iPad определяется по idiom (`usesSidebarLayout`), не по size class.
- Полный плеер iPhone: `PhonePlayerView` (`Views/Wave/WavePlayerViews.swift`) для всего, кроме радио. Радио и iPad: `FullPlayerView`.
- `PhonePlayerView` выбирает вид блока по аргументу запуска `-waveBlockVariant A|B|C` (`WaveBlockVariants.swift`, по умолчанию A): это прототип с лишними вариантами.

## Волна

- `WaveModel`: единственный вход интерфейса в волну, экран, рейка и плеер зовут только его методы.
- Опоздавшие ответы сервера отбрасываются по `epoch` (вход и выход из волны), `actionSeq` (действие человека), `eventSeq` (синхронизация).
- События `/event` уходят строго по очереди (`eventTask`), правки очереди плеера тоже (`tailTask`).
- Волна следит за `PlayerState` и завершается (`leaveWave`), если сменилась голова очереди (`anchorId`), включили радио или чужой трек. Любой код, заменяющий начало очереди, выключает волну.
- Добавленное человеком остаётся сразу после текущей песни, событий о нём нет. То, что человек убрал из очереди волны, ответы сервера обратно не добавляют (`removedIds`).
- Экран показывает `queue[currentIndex]`, а не `currentTrack`: тот отстаёт, пока грузится звук.
- «Не нравится» уходит на сервер, когда закрылось окно «Вернуть» (5 с; VoiceOver на тосте его держит): отмены на сервере нет.
- Раньше срока его отправляет `commitPendingDislike`: второе «Не нравится», уход с экрана или из волны, уход в фон. На свою песню в волне событие не шлётся.
- Сервер не отдал `/picks`: подборку собирает телефон (`WaveDevicePicks`), играет без `/seed` и без событий (в `/event` нет времени события).
- `recover()` зовётся после возврата сети и приложения на экран, не чаще раза в 10 с, и сам музыку не включает. После нового пароля волна встаёт без этой паузы (`credentialsChanged`).

## Грабли

### Вход на сервер (`AuthGate`)

- Navidrome после нескольких неудач за ~20 с блокирует вход и отвечает тем же кодом 40 даже на верный пароль.
- Поэтому первый отказ 40/41 закрывает ворота, и запросы к Navidrome стоят, пока не введён новый пароль (в сеть идёт только его проверка). Отказ помнится между запусками.
- Новый сетевой путь к Navidrome обязан проверять `AuthGate.shared.isClosed` и на отказ звать `reject`, иначе добьёт блокировку.
- Всё, что построено до нового пароля (клиенты, URL обложек и стрима), сверяет `revision` и пересобирается.

### Секреты в логах

- Адреса Navidrome и волны несут токен входа, а описания `URLError` содержат адрес. Любую ошибку в журнал писать через `error.logText` (отрезает параметры), ошибки волны через `WaveLog.describe`; сам адрес не писать.
- Адрес волны и авторизация выводятся из адреса сервера Navidrome (`WaveEndpoint.live`), отдельной настройки нет.

### Плеер и жесты

- Мини-плеер узнаёт, есть ли трек, по `playerState.hasNowPlaying`. Чтение `currentTrack` пересоздаёт аксессуар на каждой песне и рвёт переход (`PlayerStateNowPlayingTests`).
- Не мерить геометрию bottom accessory в `@State` у `MainTabView`: UIKit держит копии в разных хостах, раскладка идёт по кругу до падения AttributeGraph (`WaveAccessoryLoopTests`).
- SwiftUI `DragGesture` держит палец в любом направлении и не даёт свайпу вниз закрыть полный плеер. Поэтому в `PhonePlayerView` и на ползунках iOS жесты делает `HorizontalPan` (UIKit). На `DragGesture` остались мини-плеер, обложка `FullPlayerView` (`TrackSkipSwipeModifier`) и macOS.
- Первый `.began` у UIKit-пана приходит с нулевым смещением: `WaveSwipe.direction` ждёт ненулевого, иначе жест целиком уходит в «не горизонталь».
- `symbolEffect(.replace)` на кнопке play/pause даёт морф ~370 мс и заметную задержку паузы.

### Обложки

- Обложка экрана не ждёт свой цвет: у прозрачной обложки и без сети он может не посчитаться никогда (`PlaylistThemedBackground`).
- Скачанный альбом хранит обложку файлом с голым id, `ArtworkImageCache.load` его не читает: без сети звать `loadOrLocal`.

### Имена, которые нельзя переименовать «заодно»

- Subsonic `c=` остаётся `Cassette`: по паре пользователь+клиент Navidrome держит запись плеера и профиль транскодинга.
- Служебные плейлисты на сервере называются по-английски (`Mood.playlistPrefix`, `wrappedPlaylistNamePrefix`): по имени их находит синхронизация. Русское имя даёт `PlaylistDisplayName`.
- Старые префиксы `Cassette ·` и `Cassette Wrapped` переименовываются на месте, поддержку не убирать.

### Двойники песен

- Одна запись из разных каталогов приходит под разными id. Правило сравнения в `SameSong.swift` повторяет `same_song` в `waveapi.py`: менять оба.

### macOS

- Окно SwiftUI не сохраняет рамку по autosave-имени и центрируется перед показом, поэтому рамка хранится вручную под `NSWindow Frame CassetteMainWindow`.
- Минимум окна ставится с корня сцены, иначе SwiftUI берёт размер экрана загрузки.
