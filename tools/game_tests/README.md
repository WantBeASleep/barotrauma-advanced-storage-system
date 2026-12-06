# Игровые сценарии Advance Storage System

[Общие команды harness](../barotrauma_harness/README.md). Запуск из корня мода.

## Матрица клиента

**Пример:** Russian/English × 1280×720/1920×1080 с загрузкой Advance Storage System:

```powershell
python -B tools/barotrauma_harness/harness.py run --scenario tools/game_tests/storage.json --owner my-chat --id ass-matrix-01 --dry-run
python -B tools/barotrauma_harness/harness.py run --scenario tools/game_tests/storage.json --owner my-chat --id ass-matrix-01
```

Используйте уникальный `--id` для каждого нового прогона и устойчивый собственный `--owner` для чата. Сценарий создаёт четыре **отдельные полные копии**, ждёт их меню, запускает мир, синхронизирует варианты барьером, проверяет включённый пакет DEV-ass-project, загрузку Lua-модулей и запись marker-файла в отдельный профиль, затем получает четыре PNG. Поведение меню, фильтров и выдачи предметов этот пример не проверяет. По умолчанию одновременно работают четыре варианта. `--parallelism N` меняет предел; большие матрицы исполняются группами, барьер относится к текущей группе. Максимум в одной матрице — 64 варианта.

Профиль одиночного стенда — [storage-profile.json](storage-profile.json).

## Проверка переносного кейса

Для проверки кейса после quickstart отправьте последовательно консольные команды `enablecheats`, `spawnitem ass_portable_case inventory` и `spawnitem steel inventory`, затем выполните `request ... lua-file tools/game_tests/storage-behavior.lua`. Проверка помещает сталь в кейс, выдаёт её через `storage_take.take` и выбирает шкаф. После `wait-frames 15` выполните `storage-check.lua` и сделайте GPU-снимок: ошибки запуска проверяются отдельно от появления и вёрстки меню. Сценарий не проверяет физическое перетаскивание, кнопку «Взять» и сетевую выдачу.

## Проверка личного избранного

Запускайте [favorites.json](favorites.json) с чистым профилем и новым ID. Сценарий проверяет добавление и удаление через звёздочки в одновременно открытых меню шкафа и кейса, приоритет строк, совместную работу поиска и категорий, выбор отсутствующих типов из каталога игры, удаление из окна настройки и общий список в другом шкафу. Наведение на кейс эмулируется внутри тестового клиента. Кнопки вызываются через их игровые обработчики. Физический ввод, перетаскивание диалога и сетевой режим требуют отдельной проверки.

```powershell
python -B tools/barotrauma_harness/harness.py run --scenario tools/game_tests/favorites.json --owner my-chat --id ass-favorites-01 --keep
```

Чтобы проверить сохранение списка, запустите оставшийся остановленный экземпляр с тем же ID и владельцем. После входа в игровой мир [favorites-restart.lua](favorites-restart.lua) проверяет, что итоговый список из прогона восстановился, а удалённая запись отсутствует.

```powershell
python -B tools/barotrauma_harness/harness.py start --id ass-favorites-01-v01 --owner my-chat
python -B tools/barotrauma_harness/harness.py request --id ass-favorites-01-v01 --owner my-chat console 'quickstart Azimuth'
python -B tools/barotrauma_harness/harness.py status --id ass-favorites-01-v01
# После screen=GameScreen и luaCsState=Running
python -B tools/barotrauma_harness/harness.py request --id ass-favorites-01-v01 --owner my-chat lua-file tools/game_tests/favorites-restart.lua
python -B tools/barotrauma_harness/harness.py stop --id ass-favorites-01-v01 --owner my-chat
python -B tools/barotrauma_harness/harness.py destroy --id ass-favorites-01-v01 --owner my-chat --yes
```

Из worktree вне каталога игры перед каждым именем команды добавьте `--game-root` с путём к установленной Barotrauma. Отчёт и PNG находятся в `Temp/barotrauma-harness/.runs/ass-favorites-01` внутри игры. Результат проверки перезапуска выводится последним запросом с Lua-файлом.
