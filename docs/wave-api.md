# Wave API (контракт клиента и сервера волны)

Сервер волны живёт на том же хосте, что Navidrome, и отдаётся по тому же адресу с префиксом
`/wave/api/v1` (например `https://media.tail4f898a.ts.net:8443/wave/api/v1/state`).
Волна у каждого пользователя Navidrome своя (курс, история, очередь, карта по его лайкам). Авторизация: те же query-параметры Subsonic, что клиент шлёт Navidrome (`u`, `t`, `s` или `p`,
`v`, `c`). Сервер проверяет их у Navidrome (`/rest/ping`) и кэширует успешную проверку на 10 мин.
Ошибка авторизации: `401 {"error": "auth"}`. Неверный ввод: `400 {"error": "<текст>"}`. Сбой сервера: `5xx {"error": "<текст>"}`.
Все ответы `application/json; charset=utf-8`, поля camelCase.

## Координаты
Карта и курс в одной плоскости, обе оси 0…1:
- `x`: 0 = «Только моё» (лайкнутое и часто слушаемое), ~0.5 = есть в библиотеке, но почти не
  звучало, 1 = «Незнакомое» (новое, скачано для волны, ещё не в библиотеке).
- `y`: 0 = «Спокойнее», 1 = «Энергичнее». Перцентиль энергии трека по анализу звука AudioMuse
  (энергия, темп, агрессивность), не ручная оценка. Трек ещё без анализа: `y` из настроения
  «Моей волны» Яндекса, `energySource: "yandex"`.

## Типы
```
Track    { id, title, artist, album, albumId, coverArt, duration, x, y,
           energySource: "audiomuse" | "yandex",
           isNew: bool,          // скачан для волны, не в библиотеке
           why: string }         // 1-2 фразы, только правдивые факты из данных
MapAlbum { albumId, coverArt, artist, album, x, y, trackCount }
Course   { x, y, label }        // label: «как обычно», «энергичнее», «что-то злое для зала»…
Step     { id, x, y, reaction: "played" | "liked" | "skipped" | "disliked" }
State    { course: Course, isDefault: bool,   // true = «Как обычно»
           queue: [Track],                    // 1-й = играет/играть сейчас, дальше очередь (≥ 10)
           history: [Step],                   // сессия, старые первыми, до 50
           answer: string | null,             // ответ Claude на последний запрос словами
           answerTrackIds: [id] }             // треки, названные в answer (подсветка на карте)
```
`coverArt` годится для Subsonic `getCoverArt`. `id` = id песни Navidrome, играется Subsonic `stream`.

## Эндпоинты
- `GET  /map` → `{ albums: [MapAlbum], bounds: {minX, maxX, minY, maxY} }`. Альбомы библиотеки и
  волны; `bounds` = облако, за которое курс не уходит. Меняется редко: клиент кэширует, `ETag`.
- `GET  /state` → `State`.
- `POST /course   {x, y}` → `State`. Курс в точку (тяга или клик по карте); сервер зажимает в `bounds`.
- `POST /nudge    {dir: "up" | "down" | "left" | "right"}` → `State`. Шаг 0.15 по оси
  (up = энергичнее, down = спокойнее, left = только моё, right = незнакомое).
- `POST /reset` → `State`. «Как обычно».
- `POST /ask      {text}` → `State` с `answer`. Claude понимает запрос и ставит курс; непонятое →
  курс не меняется, `answer` честно говорит, что не понял. До 40 с.
- `POST /event    {id, type: "started" | "finished" | "skipped" | "liked" | "unliked" | "disliked"}`
  → `State`. Реакция на трек. `liked` = звезда в Navidrome (клиент ставит сам через Subsonic `star`,
  событие для модели и Яндекса), `disliked` = трек навсегда уходит из волны этого человека (сервер кладёт в его плейлист
  «Не нравится»; у владельца сервера ещё общий стоп-лист и файл уходит из библиотеки), `skipped` = пропуск.

Очередь пополняется сервером: после любого события в `queue` снова ≥ 10 треков. Клиент играет
`queue[0]`, по окончании шлёт `finished` и берёт новый `queue[0]`.
После `liked` трек из `_Волна` переносится в библиотеку; Navidrome может дать ему новый `id`,
поэтому клиент не держит id волны дольше текущего `State` и берёт свежий из `/state`.
