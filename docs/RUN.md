# Сборка, проверки и выкат

## Проверки перед коммитом

- Команды сборки без предупреждений и сборки тестов: раздел «Quality gates» в `CONTRIBUTING.md`. Схемы: `Cassette`, `CassetteTests`, `CassetteUITests`.
- Прогон с `-only-testing` может выполнить 0 тестов и всё равно написать об успехе: проверять число выполненных.
- `scripts/check-ru.sh`: ищет английские строки интерфейса, код выхода 1, если нашёл. Намеренное исключение помечается `// check-ru: ok`.
- Литерал в `return` или `case` типа `String` и в тосте `.show(…)` сам не переводится: нужен `String(localized:)`.
- `RussianCatalogTests`: у каждого ключа каталога есть `ru`, исходный язык `ru`. Словарь: `docs/glossary-ru.md`.
- CI (`.github/workflows/ci.yml`, раннер `xcode-27`): сборка iOS и macOS, тесты, предупреждения компилятора (`check-warnings.sh`), локализация (`verify-i18n.py`).
- Шаг `verify-i18n.py` по коду должен падать («no target languages found»): в каталоге есть только `ru`, а он исходный. Прогоном не проверено.

## Особые тесты

- `WaveLiveTests` включаются `TEST_RUNNER_WAVE_LIVE=https://<сервер>` и ходят на настоящий сервер: сбрасывают и двигают курс живой волны. Пароль берут из файла в `~/.secrets/`.
- Снимки экрана волны (`WaveMapSnapshotTests`) выключены, включаются `TEST_RUNNER_WAVE_SNAPSHOTS=1`. Вывод в `/tmp/cassette-wave-screen` или `WAVE_SNAPSHOTS_OUT`.
- `MainWindowFrameTests` (только macOS) работают с настоящим окном приложения. `minimumFollowsRail` падает, если в приложении не настроен сервер (остаётся экран входа).

## Проверка интерфейса

- Правила-исключения `ui-check`: `docs/ui-check-rules.json`.
- Флоу поиска и загрузки песен описаны в `docs/song-fetch-api.md`.
- Перевод текста песни в симуляторе не работает (кнопки нет). Интерфейс проверять в DEBUG-сборке с `MOOZIG_FAKE_TRANSLATION=1` (заглушка) или `=fail` (ошибка). Настоящий перевод на iOS не проверен.
- Сборку под симулятор подписывать ad-hoc (`CODE_SIGN_IDENTITY=-`): без подписи вход падает на связке ключей.

## Выкат на телефон и в TestFlight

```sh
scripts/deploy-adhoc.sh --skip-layout               # ad-hoc на страницу установки
scripts/deploy-adhoc.sh --skip-layout --testflight  # плюс загрузка в TestFlight
```

- `--skip-layout` обязателен: без него скрипт зовёт `scripts/layout-check.sh`, которого в репо нет, и выходит с ошибкой.
- Нужно: чистое дерево (неотслеживаемый файл тоже останавливает), доступ `ssh media`, ключ App Store Connect в `~/.appstoreconnect/private_keys/`. Запускать вне песочницы.
- На новом клоне задать `git config moozig.downloadUrl` (адрес страницы установки) и `git config moozig.deviceUdid`: в репо их нет, без них скрипт падает.
- Порядок: `check-ru` → Release-архив → ad-hoc экспорт (`scripts/export/AdHoc.plist`) → проверка UDID телефона и номера сборки → копия на `media`, обновление страницы и манифеста, сверка sha256.
- Успех: строка `готово: <версия> (<сборка>) на <адрес>`, страница на порту 8444 показывает ту же версию.
- Номер сборки: минуты с 2026-01-01 UTC. Версия берётся из `MARKETING_VERSION` проекта.
- Логи в `/tmp/cassette-deploy`: `archive.log`, `export.log`, `upload.log`.
- Экспорту `PATH` урезан до системного: `rsync` из Homebrew без флага `-E` ломает его.

## Сборка для App Store

Решение Севы 23.12.2026: в App Store пока не отправляем, приложение своё. Черновик 1.16.0 (513689) в App Store Connect заполнен и не отправлен.

```sh
scripts/deploy-store.sh            # архив и проверка, без выгрузки
scripts/deploy-store.sh --upload   # плюс загрузка в App Store Connect
```

- Нужны чистое дерево и, для выгрузки, тот же ключ App Store Connect.
- Собирает с `MOOZIG_STORE` и без `supporters.json`, потом ищет в готовом приложении запрещённые слова (`Яндекс`, `SongFetch`, `ko-fi` и другие) и `PrivacyInfo.xcprivacy` у приложения и расширений.
- Новое имя типа или строка из загрузки песен и сбора денег вне `#if !MOOZIG_STORE` попадёт в сборку; список слов в скрипте ловит не всякое.
- Архив и логи (`archive.log`, `upload.log`) в `/tmp/cassette-store`. Тексты карточки: `docs/appstore/`.

## Выкладка только по прямой ссылке (unlisted)

Понадобится, если Сева решит выкладывать. Приложение не попадает в общий поиск, если держать этот порядок:

1. Черновик: distribution Public, выпуск версии вручную (`releaseType: MANUAL`), в Notes for Review пометка про unlisted.
2. Отправить на ревью.
3. Сразу после отправки форма https://developer.apple.com/contact/request/unlisted-app/, подаёт владелец аккаунта.
4. Одобренная версия ждёт в Pending Developer Release. Release нажимать, когда в Pricing and Availability стоит «Unlisted App».
5. Apple отказала в доступе по ссылке: версия остаётся в Pending Developer Release, дальше решает Сева.

- App Privacy, DSA (частное лицо, не продавец) и форма есть только в вебе, в API их нет.
- Источники: https://developer.apple.com/support/unlisted-app-distribution/, https://developer.apple.com/help/app-store-connect/manage-your-apps-availability/set-distribution-methods
