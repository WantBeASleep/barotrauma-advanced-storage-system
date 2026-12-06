# Игровые сценарии Advance Storage System

[Общие команды harness](../barotrauma_harness/README.md). Запуск из корня мода.

## Матрица клиента

**Пример:** Russian/English × 1280×720/1920×1080 с загрузкой Advance Storage System:

```powershell
python -B tools/barotrauma_harness/harness.py run --scenario tools/game_tests/storage.json --owner my-chat --id ass-matrix-01 --dry-run
python -B tools/barotrauma_harness/harness.py run --scenario tools/game_tests/storage.json --owner my-chat --id ass-matrix-01
```

Используйте уникальный `--id` для каждого нового прогона и устойчивый собственный `--owner` для чата. Сценарий создаёт четыре **отдельные полные копии**, ждёт их меню, запускает мир, синхронизирует варианты барьером, проверяет включённый пакет ass-project, загрузку Lua-модулей и запись marker-файла в отдельный профиль, затем получает четыре PNG. Поведение меню, фильтров и выдачи предметов этот пример не проверяет. По умолчанию одновременно работают четыре варианта. `--parallelism N` меняет предел; большие матрицы исполняются группами, барьер относится к текущей группе. Максимум в одной матрице — 64 варианта.

Профиль одиночного стенда — [storage-profile.json](storage-profile.json).

## Проверка переносного кейса

Для проверки кейса после quickstart отправьте последовательно консольные команды `enablecheats`, `spawnitem ass_portable_case inventory` и `spawnitem steel inventory`, затем выполните `request ... lua-file tools/game_tests/storage-behavior.lua`. Проверка помещает сталь в кейс, выдаёт её через `storage_take.take` и выбирает шкаф. После `wait-frames 15` выполните `storage-check.lua` и сделайте GPU-снимок: ошибки запуска проверяются отдельно от появления и вёрстки меню. Сценарий не проверяет физическое перетаскивание, кнопку «Взять» и сетевую выдачу.
