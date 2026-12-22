# Song Fetch API: любая песня из поиска

Сервис рядом с волной на сервере Moozig (`media:~/music-tools/getsong.py`, `getsong.service`, порт 8691,
тесты `venv/bin/python -m pytest tests/test_getsong.py`). Адрес `https://<сервер>/get/api/v1/` (tailscale serve
`/get` и nginx `location /get/` рядом с `/wave/`). Авторизация как у волны: `u, t, s` (или `p`) Navidrome в query.
Клиент: `Cassette/Services/SongFetch/SongFetchClient.swift`, модель `SongFetchModel`, вью `CatalogSearchSection`.

## Каталоги
Яндекс Музыка (подписка владельца сервера, `yandex_music` + `yandex-music-downloader`, как ym-sync) и Apple Music
(iTunes Search API, витрина BR, `gamdl` через wrapper, как am-sync). Выдача через одного, одна песня
дважды не идёт (ключ `musiclib.key` + `twins.json`), караоке и каверы «в стиле» в конце, Apple без
совпадения слов запроса отбрасывается. Детским входам (`kids.KIDS`) explicit не отдаётся.

## GET /search?q=
`{"results": [{"source": "yandex|apple", "id": "<номер трека каталога>", "title", "artist", "album",
"year": int|null, "duration": сек, "cover": url|null, "explicit": bool, "songId": id Navidrome|null}]}`.
`songId` есть: песня уже в библиотеке. Оба каталога не ответили → 502. Кэш запроса 10 мин.

## POST /fetch `{"source", "id"}`
Загрузка (job): `{"id", "source", "trackId", "state", "song", "error"}`, `state`: `queued | downloading |
importing | ready | failed | cancelled`. Песня уже в библиотеке → сразу `ready`. Тот же трек во время загрузки
→ та же job. `song` при `ready` = ответ Subsonic `getSong` (файл найден в базе Navidrome по пути).
Файл ложится в библиотеку по путям ym-sync/am-sync (FLAC в MP4 перепаковка, ALAC → FLAC, AAC как есть),
путь пишется в `getsong-keep.txt`: inventory.py не уносит выбранное руками (лайвы, стоп-лист).
Загрузки по одной; Navidrome подхватывает файл watcher'ом, через 15 с без него сервис зовёт `startScan`.

## GET /fetch/<id>, POST /fetch/<id>/cancel
Состояние и отмена. Отмена убивает загрузчик и убирает уже положенный файл. Неизвестная job → 404.

## Клиент
Тап по строке → POST /fetch, опрос раз в секунду до `ready | failed | cancelled` (5 сбоев сети подряд =
ошибка). Докачалось: песня встаёт следующей за играющей, несколько подряд: последняя докачанная первой.
Пустая очередь: играет одна. Пауза или конец очереди: играет сразу, очередь остаётся за ней. Радио не перебивает. Выбор места: `AppContainer.placeForFetched`.
Отмена до ответа на POST /fetch запрос не рвёт (иначе job осталась бы на сервере): клиент отменит её, когда придёт `id`.
Повторный тап после отмены это новая попытка (`attempts`), ответы прежней строку не трогают.
Клиент не зовёт для свежей песни `/seed`: волна её ещё не знает (400),
песня, что уже была в библиотеке, играет через волну, как тап в результатах библиотеки.
Сервер без сервиса (404) или офлайн: секции каталогов нет, пустая библиотека сама говорит «Ничего не нашлось».
`song` разбирается со стратегией дат SwiftSonic: `created` Navidrome с наносекундами, голый `JSONDecoder` на нём падает.
Проверка интерфейса: флоу `~/toolbox/ui-check/flows/cassette-search.json` (состояния) и `cassette-e2e.json`
(скачать и включить на живом сервере); сборка под симулятор подписана ad-hoc (`CODE_SIGN_IDENTITY=-`), без подписи
вход падает на связке ключей.
