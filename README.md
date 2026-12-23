# MEF Music для iPhone

Swift и SwiftUI, iOS 26. Тот же сервер и тот же движок каталога, что у Android и Windows.

- `Sources/` — приложение, `Resources/engine/engine.js` — собранный движок. Пересобрать его из корня большого проекта: `node node_modules/vite/bin/vite.js build --config ios/web/vite.config.mjs`.
- Каждая отправка в ветку `main` собирает неподписанный `MEF.ipa`: GitHub → Actions → последняя сборка → Artifacts → `MEF-ipa`. Дальше файл ставится через Sideloadly.
- Пока нет: совместных комнат, эквалайзера, 3D-режима, снега.
