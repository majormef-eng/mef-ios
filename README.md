# MEF Music для iPhone

Swift и SwiftUI, iOS 26. Тот же сервер и тот же движок каталога, что у Android и Windows.

- `Sources/` — приложение, `web/` — движок каталога (JavaScript внутри приложения, без веб-страницы), `Resources/engine/engine.js` — он же в собранном виде. Команда сборки движка записана в `web/vite.config.mjs`, проверка на компьютере: `node web/test.mjs search "queen"`.
- `icons.mjs` рисует иконки на выбор.
- `bash ci.sh "что изменилось"` отправляет код и ждёт ответ сборки. Каждая отправка в `main` собирает неподписанный `MEF.ipa`: GitHub → Actions → последняя сборка → Artifacts → `MEF-ipa`. Файл ставится через AltServer или 3uTools.
- Слово `[look]` в описании ещё и запускает приложение в симуляторе: снимки экранов и журнал лежат в ветке `ci-log`, папка `shots`.
- `python publish.py "Что нового"` кладёт готовый `MEF.ipa` в источник для AltStore: у кого он добавлен, увидит обновление на айфоне.
