# Словарь интерфейса (en → ru)

Moozig говорит только по-русски, на «ты», коротко. На кнопке глагол, после действия итог («Сохранить» → «Сохранено»).
Ошибка говорит, что случилось и что делать, без извинений. Строки живут в `Cassette/Localizable.xcstrings`
(ключ английский, значение русское), проверка `scripts/check-ru.sh` и `RussianCatalogTests`.

| English | Русский |
|---|---|
| Wave | Волна |
| Home | Главная |
| Discover | Обзор |
| Search | Поиск |
| Library | Медиатека |
| Playlists / Playlist | Плейлисты / плейлист |
| Albums / Album | Альбомы / альбом |
| Artists / Artist | Исполнители / исполнитель |
| Songs, Tracks / Song, Track | Песни / песня (счётчик «1 песня, 2 песни, 5 песен») |
| Favorites, Starred | Любимое (не «Избранное», не «Нравится», не «лайк») |
| Like / Unlike (heart) | Добавить в любимое / Убрать из любимого |
| Liked (state, star on a row) | В любимом |
| Liked / Unliked (toast) | Добавлено в любимое / Убрано из любимого |
| Liked Songs | Любимые песни |
| Dislike | Не нравится (только волна, это не снятие из любимого) |
| Downloads / Download | Загрузки / Скачать |
| Recently Added | Недавно добавленные |
| Recently Played / Most Played | Недавно игравшие / Часто игравшие |
| Fresh Releases | Новинки |
| Radio / Live Radio | Радио / Радио в эфире |
| Wrapped | Итоги |
| Made For You | Для тебя |
| Course (wave) | Курс |
| Queue / Up Next | Очередь / Далее |
| Now Playing | Сейчас играет |
| Lyrics | Текст песни |
| Translation (lyrics) | Перевод |
| Continue with Wave (queue) | Потом волна |
| Recent (own phrases) / For example | Недавно / Например |
| Play / Pause | Слушать / Пауза |
| Shuffle / Smart Shuffle | Перемешать / Умное перемешивание |
| Repeat | Повтор |
| Instant Mix | Мгновенный микс |
| Play Next / Add to Queue | Включить следующим / Добавить в очередь |
| Mini Player | Мини-плеер |
| Settings | Настройки |
| Continue Across Devices | Общая очередь на устройствах |
| Custom Headers | HTTP-заголовки |
| Server / Username | Сервер / Логин |
| Provider | Сервис |
| Cache | Кэш |
| Crossfade | Плавный переход |
| ReplayGain (setting) | Выравнивание громкости (подпись мелко: ReplayGain) |
| Scrobbling | Скробблинг |
| Cancel / Done / Save | Отменить / Готово / Сохранить |
| Delete / Remove | Удалить (насовсем) / Убрать (из списка) |
| Edit / Retry | Изменить / Повторить |
| Share | Поделиться |
| by %@ | Автор: %@ |

Не переводятся: Moozig, Navidrome, Subsonic, AirPlay, CarPlay, Last.fm, ListenBrainz, AudioMuse, ReplayGain, Siri, форматы (FLAC, MP3, AAC).

Числа через plural-вариации каталога (one/few/many/other) или `Int.ruForm`, даты и длительности через форматтеры с текущей локалью (в приложении она всегда русская).
