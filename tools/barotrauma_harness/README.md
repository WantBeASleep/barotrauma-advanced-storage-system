# Стенды Barotrauma для агентов

Полноценные фоновые клиенты и private dedicated server с собственными модами, конфигами, профилями, кэшами, разрешениями C# и сохранениями. Управление выполняется на игровом потоке; PNG читается из GPU, без мыши, клавиатуры и захвата рабочего стола. Несколько агентов могут работать одновременно, каждый со своими ID и owner.

Стенды по умолчанию без звука: музыка, эффекты, UI и входящий голос имеют громкость 0 в конфиге тестовой копии. Для проверки звука задайте в профиле `"audio": true`: используются штатные уровни игры, без отключения звука при потере фокуса. Это действует и для ранее созданных стендов при следующем start; параметры основной игры и микшер Windows не меняются.

## Требования и перенос

Windows, Python 3.10+, PowerShell 7, установленная Barotrauma с .NET 8 и игровыми Cecil/Roslyn/reference assemblies. Проверяемая версия игры — 1.15.33.2. Для Lua/C# сценариев нужен установленный LuaCs, обычно Workshop 2559634234. Зависимости не устанавливаются автоматически; Python использует стандартную библиотеку.

В другой репозиторий копируются **целиком** `tools/barotrauma_harness` и `.codex/skills/barotrauma-testing`. Импортов из Medical Icons/dev_client и глобальной установки нет. Игру, mods runtime и бинарники hook переносить не надо. Пример `storage.json` проверяет загрузку Advance Storage System; для другого мода замените профиль/проверку или начните с vanilla.

Команды ниже выполняются из корня репозитория. Можно вызывать скрипт абсолютным путём из любого cwd. Аргументы CLI считаются от cwd, вложенные пути JSON — от содержащего их JSON. Если игра не найдена среди предков инструмента, задайте `--game-root` **перед** именем команды либо `game` в профиле. Глобальные настройки не записываются.

```powershell
python -B tools/barotrauma_harness/harness.py --help
python -B tools/barotrauma_harness/harness.py doctor
python -B tools/barotrauma_harness/harness.py list
```

Любой вывод — JSON; `--json` явно отмечает машинное использование. Ошибка, провал проверки, pending после таймаута дают ненулевой код завершения.

## Четыре параллельных клиента

**Пример:** Russian/English × 1280×720/1920×1080 с загрузкой Advance Storage System:

```powershell
python -B tools/barotrauma_harness/harness.py run --scenario tools/barotrauma_harness/examples/storage.json --owner my-chat --id ass-matrix-01 --dry-run
python -B tools/barotrauma_harness/harness.py run --scenario tools/barotrauma_harness/examples/storage.json --owner my-chat --id ass-matrix-01
```

Используйте уникальный `--id` для каждого нового прогона и устойчивый собственный `--owner` для чата. Сценарий создаёт четыре **отдельные полные копии**, ждёт их меню, запускает мир, синхронизирует варианты барьером, проверяет включённый пакет ass-project, загрузку Lua-модулей и запись marker-файла в отдельный профиль, затем получает четыре PNG. Поведение меню, фильтров и выдачи предметов этот пример не проверяет. По умолчанию одновременно работают четыре варианта. `--parallelism N` меняет предел; большие матрицы исполняются группами, барьер относится к текущей группе. Максимум в одной матрице — 64 варианта.

Результат содержит `state`, массив `variants`, шаги и абсолютные пути `steps[].artifact`. Полные доказательства сохраняются в `<игра>/Temp/barotrauma-harness/.runs/<id>/report.json`, рядом — `v01/result.json`, IPC, снимок профиля/версий, хеши файлов и логи. Артефакты сохраняются и при ошибке.

Успешный прогон требует `state=succeeded` у всех вариантов. Откройте **каждый PNG** и оцените интерфейс: скриншот сам по себе не доказывает правильную вёрстку. Callback/API-проверка также не доказывает физический ввод мышью, фокус или drag-and-drop. Консоль возвращает только `dispatched`; поведение проверяется следующим wait/Lua assert.

В конце `run` останавливает собственные процессы и удаляет созданные им runtime после сбора артефактов. `--keep` сохраняет остановленные runtime для диагностики/повторного запуска. Каталог `.runs` при этом остаётся. Существующие ID не переиспользуются и чужие стенды не очищаются.

Планируйте диск под каждую полную копию игры и выбранных модов. Подготовка включает копирование и SHA-256, поэтому занимает больше времени, чем повторный start. Никаких общих записываемых Content/DLC junction и автоматического скачивания подписок в профили нет.

## Один стенд

```powershell
python -B tools/barotrauma_harness/harness.py create --profile tools/barotrauma_harness/examples/storage-profile.json --id my-ass --owner my-chat --dry-run
python -B tools/barotrauma_harness/harness.py create --profile tools/barotrauma_harness/examples/storage-profile.json --id my-ass --owner my-chat
python -B tools/barotrauma_harness/harness.py start --id my-ass --owner my-chat
python -B tools/barotrauma_harness/harness.py status --id my-ass
python -B tools/barotrauma_harness/harness.py request --id my-ass --owner my-chat console 'quickstart Azimuth'
python -B tools/barotrauma_harness/harness.py request --id my-ass --owner my-chat lua 'assert(Game.SaveFolder); return Game.SaveFolder'
python -B tools/barotrauma_harness/harness.py request --id my-ass --owner my-chat screenshot
python -B tools/barotrauma_harness/harness.py stop --id my-ass --owner my-chat
python -B tools/barotrauma_harness/harness.py destroy --id my-ass --owner my-chat --yes
```

В первом меню LuaCs обычно `LoadedNoExec`: autorun ещё не исполнялся. После quickstart/входа в игру дождитесь `screen=GameScreen`, `luaCsState=Running`. Vanilla без LuaCs поддерживает статус, консоль и PNG, но Lua недоступен.

Для проверки кейса после quickstart отправьте последовательно консольные команды `enablecheats`, `spawnitem ass_portable_case inventory` и `spawnitem steel inventory`, затем выполните `request ... lua-file tools/barotrauma_harness/examples/storage-behavior.lua`. Проверка помещает сталь в кейс, выдаёт её через `storage_take.take` и выбирает шкаф. После `wait-frames 15` выполните `storage-check.lua` и сделайте GPU-снимок: ошибки запуска проверяются отдельно от появления и вёрстки меню. Сценарий не проверяет физическое перетаскивание, кнопку «Взять» и сетевую выдачу.

После правки мода: `stop` → `sync` → `start`. `sync` заменяет только выбранные копии пакетов и обновляет их хеши; требует остановленного процесса. `reset` заново материализует чистый профиль и ресурсы, сохраняя старые IPC/логи. Оба поддерживают `--dry-run`. Для новой конфигурации создайте новый стенд с новым профилем.

`sync` сначала собирает и проверяет временные копии; исчезнувший worktree или ошибка копирования не удаляют последний рабочий снимок. При ошибке замены выполняется откат.

Если Windows блокирует и замену, и обратное переименование, стенд остаётся неготовым, резерв сохраняется в указанном сообщением `.sync-…/backup`. Сначала восстановите файлы из этого резерва либо выполните reset из доступных исходников; резерв автоматически не удаляется.

`stop --terminate` предназначен для зависшего собственного процесса. Перед завершением всегда сверяются PID, абсолютный путь exe и время создания; переиспользованный чужой PID не является разрешением на остановку. Операции защищены межпроцессными блокировками.

## Профиль schema=1

Минимальный JSON — `{"schema":1}`: vanilla client, Russian, 1280×720, UI scale 1, 30 FPS. Неизвестные поля и неверные типы отклоняются.

| Поле | Значение и база пути |
| --- | --- |
| `game` | Каталог установки; необязателен при `--game-root`/поиске среди предков. |
| `kind` | `client` по умолчанию или `server`. |
| `language` | `Russian` или `English`. |
| `width`, `height` | Целые 320..16384 и 200..16384. |
| `ui_scale`, `fps` | 0.5..2.0 и целое 1..240. Масштаб задаёт HUD, inventory и текст. |
| `audio` | `false` по умолчанию: все каналы воспроизведения выключены. `true` — звук для аудиотестов, штатная громкость игры, слышно и без фокуса. |
| `mods` | Упорядоченный массив пакетов. `{ "path":"../my-mod", "name":"my-mod", "enabled":true }` либо `{ "workshop":"123456789" }`. `path` — папка или filelist.xml; `name` задаёт безопасное имя папки в runtime. |
| `modlist` | XML со списком `<Workshop id="…"/>`, `<Local path="…"/>`/`<Local name="…"/>`. Добавляется после `mods`, порядок сохраняется. Local path разрешается от XML, затем от игры; name — из LocalMods игры. |
| `core` | Манифест альтернативного core; его папка целиком копируется. По умолчанию Vanilla из копии Content. |
| `luacs` | `{ "enabled":true, "csharp":true, "sandbox":true, "path":"…" }`. По умолчанию выключен, C# разрешён при включении, sandbox включён. Путь по умолчанию — установленный Workshop 2559634234. LuaCs добавляется первым под именем `luacs`. Не добавляйте его повторно через mods/ModList. |
| `settings` | Скалярные XML-атрибуты корневого config. `savepath`, `language`, `pauseonfocuslost` управляются самим harness. |
| `server` | `port`=28100, `query_port`=28101, `name`, `tick_rate`=30, `max_players`=4, `require_authentication`=false. Каждому серверу нужны свои два порта. |

Все пакеты, включая Workshop, становятся снимками в LocalMods стенда. Изменения исходников/подписок не меняют работающую копию. Хеши проверяются перед start; изменение снимка требует явного sync/reset. Среда с незавершённой подготовкой не запускается.

DefaultSaveFolder изолируется проверенным IL-патчем **копий** Barotrauma.dll и DedicatedServer.dll до загрузки. При изменении шаблона игры подготовка прекращается. Native status сообщает фактические пути `defaultSaveFolder`/`saveFolder` и активные `packages`. C# доверие и настройки LuaCs принадлежат только стенду; sandbox выключается лишь явным `sandbox:false` в профиле и отражается в отчёте.

## Сценарий и Lua-проверки

Сценарий содержит `schema:1`, `profile` (путь или объект), `matrix`, `steps`, необязательные `parallelism`=4 и `timeout`=120. Оси matrix: `language`, `resolution` (массивы `[width,height]`), `ui_scale`. Пустая matrix даёт один вариант. Разный состав модов задаётся разными профилями/сценариями; они могут работать одновременно.

Шаги:

| `command` | Остальные поля |
| --- | --- |
| `console`, `lua` | `value`: штатная команда или Lua-код. Lua может вернуть JSON-совместимый результат. |
| `lua-file` | `file`: путь от сценария. Проверка копируется в runtime и выполняется под pcall; assert/ошибка дают failed. |
| `wait` | `field` в live status (поддерживается точка), `equals`: ожидаемое JSON-значение. |
| `wait-frames` | `value`: количество Update, 1..36000. |
| `screenshot` | PNG после двух следующих Draw. Только client. |
| `status` | Чтение текущего состояния. |
| `barrier` | Все варианты текущей группы должны дойти до шага. |

Для шага доступны `timeout`, `ttl` и поясняющий `label`. `ttl` ограничивает **начало**, timeout — ожидание/исполнение. Строки не подставляются в shell; файлы исполняются только явными Lua/console шагами.

Обычный Lua-файл использует `assert` и `return {…}`. Для проверки после следующих кадров захватите локально `local probe = BT_HARNESS`, вызовите `probe.defer()`, зарегистрируйте очистку через `probe.on_cleanup(function() … end)` и завершите `probe.finish(result)`/`probe.fail(message)`. `probe.is_active()` позволяет игнорировать поздний callback. При таймауте вызывается cleanup; ресурсы/хуки теста нужно зарегистрировать в on_cleanup. Пример — `examples/deferred.lua`.

## Таймаут и восстановление

Каждый ответ содержит ID запроса. Состояния: queued, running, succeeded, failed, expired, abandoned. **Таймаут CLI не отменяет начатое действие.** Не повторяйте quickstart/Apply/спавн автоматически:

```powershell
python -B tools/barotrauma_harness/harness.py result --id my-ass ID_ИЗ_ОТВЕТА
python -B tools/barotrauma_harness/harness.py status --id my-ass
```

Дочитайте тот же ID, проверьте состояние игры и затем продолжайте. Просроченный ещё не начатый запрос не выполнится позже; запросы старой session после restart получают abandoned. При таймауте шага `run` фиксирует провал и переходит к остановке/сбору доказательств. Текст `dispatched` подтверждает только вызов консоли.

У прерванного запроса `abandoned` с `mayHaveExecuted:true` действие могло выполниться до падения процесса; этот ответ не является доказательством отсутствия эффекта.

Чужой owner: выберите новый ID; чтение list/status/result разрешено, изменение — только владельцу. Восстановление заброшенного стенда выполняйте по явному поручению владельца, не угадывая его намерения. Нельзя останавливать все процессы игры по имени.

Для явно порученной смены владельца остановленного стенда есть `recover --id <стенд> --owner <новый> --previous-owner <прежний>`; поддерживается dry-run. Автоматического захвата по истечении времени нет.

## Dedicated server и границы

Пример — `examples/server-profile.json`. Включены только приватный сервер и отдельные порты; public/UPnP выключены. Перед объявлением готовности и штатным выходом учитывается готовность ModSender, чтобы не прерывать архивирование модов. Серверный hook собран без клиентских графических зависимостей. Логи и управление не требуют консольного окна. Команда screenshot серверу возвращает ошибку.

Стенды разделяют Windows-пользователя, Steam-аккаунт, CPU/GPU. Это не защитная песочница для недоверенных C# модов. Нет обещания независимых Steam-личностей, полного отсутствия сети, детерминированного FPS или успешного P2P/интернет-входа. Harness не исправляет AuthenticationRequired и не подменяет сетевую аутентификацию. Графическому клиенту нужен рабочий GPU; dedicated server не проверяет клиентскую вёрстку.

## Проверка инструмента

```powershell
python -B -m unittest discover -s tools/barotrauma_harness -p 'test_*.py' -v
```

Историческая нативная приёмка исходного harness в Medical Icons, версии и её границы — в [evidence/README.md](evidence/README.md); это не приёмка текущего мода. Runtime/DLL/сохранения находятся только внутри Temp игры и в git не попадают.
