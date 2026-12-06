# Стенды Barotrauma для агентов

Полноценные фоновые клиенты и private dedicated server с собственными модами, конфигами, профилями, кэшами, разрешениями C# и сохранениями. Управление выполняется на игровом потоке; PNG читается из GPU, без мыши, клавиатуры и захвата рабочего стола. Несколько агентов могут работать одновременно, каждый со своими ID и owner.

Для проверки мультиплеера на одном ПК можно подключить [два клиента к одному серверу](#локальный-сетевой-раунд) и проверить поведение мода у обоих игроков в общем раунде.

Стенды по умолчанию без звука: музыка, эффекты, UI и входящий голос имеют громкость 0 в конфиге тестовой копии. Для проверки звука задайте в профиле `"audio": true`: используются штатные уровни игры, без отключения звука при потере фокуса. Это действует и для ранее созданных стендов при следующем start; параметры основной игры и микшер Windows не меняются.

## Требования и перенос

Windows, Python 3.10+, PowerShell 7, установленная Barotrauma с .NET 8 и игровыми Cecil/Roslyn/reference assemblies. Для Lua/C# сценариев нужен установленный LuaCs, обычно Workshop 2559634234. Зависимости не устанавливаются автоматически; Python использует стандартную библиотеку.

Копируйте весь каталог `tools/barotrauma_harness` и скилл `barotrauma-testing`. Общие примеры находятся в `examples/`. Сценарии и артефакты проверок конкретного мода размещайте в `tools/game_tests/`.

Команды ниже выполняются из корня репозитория. Можно вызывать скрипт абсолютным путём из любого cwd. Аргументы CLI считаются от cwd, вложенные пути JSON — от содержащего их JSON. Если игра не найдена среди предков инструмента, задайте `--game-root` **перед** именем команды либо `game` в профиле. Глобальные настройки не записываются.

```powershell
python -B tools/barotrauma_harness/harness.py --help
python -B tools/barotrauma_harness/harness.py doctor
python -B tools/barotrauma_harness/harness.py list
```

Любой вывод — JSON; `--json` явно отмечает машинное использование. Ошибка, провал проверки, pending после таймаута дают ненулевой код завершения.

## Быстрая проверка загрузки мода

Из корня мода:

```powershell
python -B tools/barotrauma_harness/harness.py smoke --mod . --owner my-chat --id mod-smoke-01 --dry-run
python -B tools/barotrauma_harness/harness.py smoke --mod . --owner my-chat --id mod-smoke-01
```

`--mod` принимает каталог пакета или его `filelist.xml`. Harness запускает один
клиент, сверяет путь активного пакета с манифестом в стенде и сохраняет PNG.
Проверка заканчивается в меню. Для проверки игрового поведения используйте
`run --scenario <путь-к-JSON>`.

LuaCs, C# и sandbox включены по умолчанию. Для пакета без LuaCs используйте
`--no-luacs`. Установленные зависимости можно включить повторяемым
`--workshop <ID>` в порядке загрузки, перед проверяемым пакетом.
`--mod-name` задаёт имя каталога пакета в стенде. По умолчанию берётся имя
исходного каталога, если оно допустимо и свободно. В остальных случаях
используется `smoke-mod`. Допустимы латиница, цифры, дефис и подчёркивание.
Если установленные пакеты требуют другого конфига, задайте его JSON-профилем.

## Сценарии и параллельные клиенты

```powershell
python -B tools/barotrauma_harness/harness.py run --scenario tools/barotrauma_harness/examples/vanilla.json --owner my-chat --id vanilla-01 --dry-run
```

Снимите `--dry-run` для запуска. Для каждого нового прогона используйте уникальный
`--id` и устойчивый собственный `--owner`. Поле `matrix` задаёт сочетания
языка, разрешения или масштаба. По умолчанию одновременно работают четыре
варианта. `--parallelism N` меняет предел. Большие матрицы исполняются
группами, барьер относится к текущей группе. Максимум 64 варианта.

Результат содержит `state`, массив `variants`, шаги и абсолютные пути `steps[].artifact`. Полные доказательства сохраняются в `<игра>/Temp/barotrauma-harness/.runs/<id>/report.json`, рядом — `v01/result.json`, IPC, снимок профиля/версий, хеши файлов и логи. Артефакты сохраняются и при ошибке.

Успешный прогон требует `state=succeeded` у всех вариантов. Откройте **каждый PNG** и оцените интерфейс: скриншот сам по себе не доказывает правильную вёрстку. Callback/API-проверка также не доказывает физический ввод мышью, фокус или drag-and-drop. Консоль возвращает только `dispatched`; поведение проверяется следующим wait/Lua assert.

В конце `run` останавливает собственные процессы и удаляет созданные им runtime после сбора артефактов. `--keep` сохраняет остановленные runtime для диагностики/повторного запуска. Каталог `.runs` при этом остаётся. Существующие ID не переиспользуются и чужие стенды не очищаются.

Планируйте диск под каждую полную копию игры и выбранных модов. Подготовка включает копирование и SHA-256, поэтому занимает больше времени, чем повторный start. Никаких общих записываемых Content/DLC junction и автоматического скачивания подписок в профили нет.

## Один стенд

```powershell
python -B tools/barotrauma_harness/harness.py create --profile tools/barotrauma_harness/examples/vanilla-profile.json --id my-client --owner my-chat --dry-run
python -B tools/barotrauma_harness/harness.py create --profile tools/barotrauma_harness/examples/vanilla-profile.json --id my-client --owner my-chat
python -B tools/barotrauma_harness/harness.py start --id my-client --owner my-chat
python -B tools/barotrauma_harness/harness.py status --id my-client
python -B tools/barotrauma_harness/harness.py request --id my-client --owner my-chat console 'quickstart Azimuth'
python -B tools/barotrauma_harness/harness.py request --id my-client --owner my-chat screenshot
python -B tools/barotrauma_harness/harness.py stop --id my-client --owner my-chat
python -B tools/barotrauma_harness/harness.py destroy --id my-client --owner my-chat --yes
```

В первом меню LuaCs обычно `LoadedNoExec`: autorun ещё не исполнялся. После quickstart/входа в игру дождитесь `screen=GameScreen`, `luaCsState=Running`. Vanilla без LuaCs поддерживает статус, консоль и PNG, но Lua недоступен.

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
| `wait-package` | `value`: имя каталога активного пакета в LocalMods стенда. |
| `wait-frames` | `value`: количество Update, 1..36000. |
| `screenshot` | PNG после двух следующих Draw. Только client. |
| `status` | Чтение текущего состояния. |
| `barrier` | Все варианты текущей группы должны дойти до шага. |

Для шага доступны `timeout`, `ttl` и поясняющий `label`. `ttl` ограничивает **начало**, timeout — ожидание/исполнение. Строки не подставляются в shell; файлы исполняются только явными Lua/console шагами.

Обычный Lua-файл использует `assert` и `return {…}`. Для проверки после следующих кадров захватите локально `local probe = BT_HARNESS`, вызовите `probe.defer()`, зарегистрируйте очистку через `probe.on_cleanup(function() … end)` и завершите `probe.finish(result)`/`probe.fail(message)`. `probe.is_active()` позволяет игнорировать поздний callback. При таймауте вызывается cleanup; ресурсы/хуки теста нужно зарегистрировать в on_cleanup. Пример — `examples/deferred.lua`.

## Таймаут и восстановление

Каждый ответ содержит ID запроса. Состояния: queued, running, succeeded, failed, expired, abandoned. **Таймаут CLI не отменяет начатое действие.** Не повторяйте quickstart/Apply/спавн автоматически:

```powershell
python -B tools/barotrauma_harness/harness.py result --id my-client ID_ИЗ_ОТВЕТА
python -B tools/barotrauma_harness/harness.py status --id my-client
```

Дочитайте тот же ID, проверьте состояние игры и затем продолжайте. Просроченный ещё не начатый запрос не выполнится позже; запросы старой session после restart получают abandoned. При таймауте шага `run` фиксирует провал и переходит к остановке/сбору доказательств. Текст `dispatched` подтверждает только вызов консоли.

У прерванного запроса `abandoned` с `mayHaveExecuted:true` действие могло выполниться до падения процесса; этот ответ не является доказательством отсутствия эффекта.

Чужой owner: выберите новый ID; чтение list/status/result разрешено, изменение — только владельцу. Восстановление заброшенного стенда выполняйте по явному поручению владельца, не угадывая его намерения. Нельзя останавливать все процессы игры по имени.

Для явно порученной смены владельца остановленного стенда есть `recover --id <стенд> --owner <новый> --previous-owner <прежний>`; поддерживается dry-run. Автоматического захвата по истечении времени нет.

## Dedicated server и границы

Пример — `examples/server-profile.json`. Включены только приватный сервер и отдельные порты; public/UPnP выключены. Перед объявлением готовности и штатным выходом учитывается готовность ModSender, чтобы не прерывать архивирование модов. Серверный hook собран без клиентских графических зависимостей. Логи и управление не требуют консольного окна. Команда screenshot серверу возвращает ошибку.

### Локальный сетевой раунд

Harness позволяет на одном ПК запустить приватный dedicated server и два фоновых клиента в одном сетевом раунде. У каждого клиента свой runtime и каталог сохранений. Этот режим подходит для проверки взаимодействия игроков и изоляции личных данных при работе с одним игровым объектом. Варианты `run` с `matrix` запускаются как независимые стенды.

**Пример:** создайте три стенда командами `create` и `start` из раздела «Один стенд». Используйте один собственный `--owner` и три уникальных ID, например `mp-server`, `mp-a`, `mp-b`. Возьмите за основу `examples/server-profile.json` для сервера и `examples/vanilla-profile.json` для обоих клиентов. Во всех профилях включите `luacs.enabled` и задайте одинаковый упорядоченный список пакетов с модом. Копируя профиль в новый каталог, пересчитайте относительные пути. Для сервера выберите свободные `port` и `query_port`, например 28746 и 28747, и задайте `require_authentication: false` внутри `server`.

1. Дождитесь `live.serverPackagesReady=true` и `live.luaCsState=Running` на сервере. На каждом клиенте из меню выполните `request --id <клиент> --owner <владелец> console 'quickstart Azimuth'`. Перед Lua-запросом дождитесь `live.screen=GameScreen` и `live.luaCsState=Running`. Сверьте разные `live.saveFolder` у клиентов.
2. Сохраните приведённый Lua-код как `direct-a.lua` и отправьте его клиенту A через `request --id mp-a --owner <владелец> lua-file direct-a.lua`. Для клиента B скопируйте файл, замените имя на `Harness-B` и отправьте его в `mp-b`. В `target` указывайте loopback и **игровой** порт сервера.

   ```lua
   local player, target = "Harness-A", "127.0.0.1:28746"
   local descriptor = LuaUserData.RegisterType("Barotrauma.ServerListScreen")
   LuaUserData.MakeMethodAccessible(descriptor, "ShowDirectJoinPrompt")
   LuaUserData.RegisterType("Barotrauma.GameMain")
   local screen = LuaUserData.CreateStatic("Barotrauma.GameMain").ServerListScreen
   if not screen.ClientNameBox then screen.Select() end
   screen.ClientNameBox.Text = player
   screen.ShowDirectJoinPrompt()

   local function list(values)
      if type(values) == "table" then return values end
      local items = {}
      for value in values do items[#items + 1] = value end
      return items
   end

   local boxes = LuaUserData.CreateStatic("Barotrauma.GUIMessageBox").MessageBoxes
   for _, box in ipairs(list(boxes)) do
      if LuaUserData.IsTargetType(box, "Barotrauma.GUIMessageBox") then
         local buttons = list(box.Buttons)
         if #buttons == 3 then
            for field in box.Content.GetAllChildren() do
               if LuaUserData.IsTargetType(field, "Barotrauma.GUITextBox") then
                  field.Text = target
                  buttons[1].OnClicked.Invoke(buttons[1], nil)
                  return {player = player, target = target, submitted = true}
               end
            end
         end
      end
   end
   error("Не найден диалог прямого входа")
   ```

   Скрипт вызывает штатный диалог Direct Join и его обработчик на игровом потоке, поэтому окно можно оставить фоновым. Успешный Lua-ответ подтверждает отправку запроса. Обработчик кнопки может вернуть `false` при успешном подключении.

3. Сохраните серверную проверку как `round.lua` и вызовите её через `request --id mp-server --owner <владелец> lua-file round.lua`.

   ```lua
   local server = assert(Game.Server, "Сервер недоступен")
   local players = {}
   for client in server.ConnectedClients do
      players[#players + 1] = {name = tostring(client.Name), in_game = client.InGame}
   end
   return {players = players, started = server.GameStarted}
   ```

   Дождитесь обоих имён в `players`. Затем отправьте серверу отдельными запросами `console` команды `gamemode sandbox`, `sub Azimuth`, `startgame`. Повторяйте проверку до `started=true` и `in_game=true` у обоих игроков.
4. На каждом клиенте проверьте `live.screen=GameScreen` и выполните `request --id <клиент> --owner <владелец> lua 'assert(Game.IsMultiplayer and Game.Client); return {multiplayer = Game.IsMultiplayer}'`. Если игра отклоняет клиентский Lua-запрос из-за прав, на приватном тестовом сервере выдайте этому игроку разрешение через `console 'givecommandperm Harness-B cl_lua'`, подставив нужное имя. Для проверки мода добавьте Lua-утверждения с обеих сторон, например сравните ID общего объекта и проверьте разные личные данные клиентов.
5. Сохраните ответы и нужные GPU-снимки. Завершите оба клиента и сервер командами `stop`, затем удалите свои стенды через `destroy --yes`.

Стенды разделяют Windows-пользователя, Steam-аккаунт, CPU/GPU. Это не защитная песочница для недоверенных C# модов. Нет обещания независимых Steam-личностей, полного отсутствия сети, детерминированного FPS или успешного P2P/интернет-входа. Harness не исправляет AuthenticationRequired и не подменяет сетевую аутентификацию. Графическому клиенту нужен рабочий GPU; dedicated server не проверяет клиентскую вёрстку.

## Проверка инструмента

```powershell
python -B -m unittest discover -s tools/barotrauma_harness -p 'test_*.py' -v
```

Runtime, DLL и сохранения находятся внутри Temp игры.
