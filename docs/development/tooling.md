# Инструменты разработки

Выполняй команды в PowerShell из корня мода. В VS Code открой рабочую область из `.vscode/` и установи рекомендованный Lua Language Server. Рабочая область использует Lua 5.2 и клиентские аннотации LuaCs. Для обновления аннотаций профили генератора `config_client.jsonc` и `config_server.jsonc` рассчитаны на запуск из `.vscode/luacs-annotations/` в моде под `LocalMods`.

## Тесты

В WSL установи Busted и Lua 5.2. Команда запускает все `*_test.lua` из каталога `Lua` и подключает модули по тем же путям, что и код мода.

```powershell
wsl --exec env 'LUA_PATH=./Lua/?.lua;./Lua/?/init.lua;;' lua5.2 /usr/bin/busted --pattern='_test%.lua$' Lua
```

## Проверки в игре

[Barotrauma harness](../../tools/barotrauma_harness/README.md) создаёт изолированную копию игры. [Скилл barotrauma-testing](../../.codex/skills/barotrauma-testing/SKILL.md) описывает запуск и чтение результатов. Для проверки загрузки текущего мода передай его каталог. Дополнительные пакеты Workshop можно указать через `--workshop`.

```powershell
python -B tools/barotrauma_harness/harness.py doctor
python -B tools/barotrauma_harness/harness.py smoke --mod . --owner my-chat --dry-run
python -B tools/barotrauma_harness/harness.py smoke --mod . --owner my-chat
```

Стенд сохраняет отчёт в `Temp/barotrauma-harness/.runs/<id>/report.json` в каталоге игры. Для проверки самого инструмента запусти:

```powershell
python -B -m unittest discover -s tools/barotrauma_harness -p 'test_*.py'
```

## Форматирование и линт

```powershell
python tools/luafmt/luafmt.py --check
python tools/lualint/lualint.py
```

Для записи форматирования убери `--check`. [StyLua](../../tools/luafmt/README.md) и [Selene](../../tools/lualint/README.md) запускаются из `bin/`. Selene использует `lua52` и общие определения клиентского и серверного API из `selene_std_luacs.yml`.
