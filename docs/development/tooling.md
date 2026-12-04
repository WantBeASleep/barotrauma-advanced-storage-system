# Команды проверок

## Тесты

Тесты запускай через Busted в WSL под Lua 5.2. В дистрибутиве WSL должны быть доступны команды `busted` и `lua5.2`.

Из PowerShell в корне репозитория:

```powershell
wsl --exec busted --lua=lua5.2 --pattern='_test%.lua$' --lpath='./Lua/?.lua;./Lua/?/init.lua' Lua
```

Команда рекурсивно ищет `*_test.lua` в `Lua` согласно [правилу размещения](structure.md#тесты-lua). Параметр `--pattern` заменяет стандартный шаблон Busted `_spec`, а `--lpath` задаёт пути поиска модулей. Параметры описаны в [документации Busted](https://lunarmodules.github.io/busted/#usage).

## Проверки в игре

Для запуска изолированных клиентов и dedicated server используй [barotrauma_harness](../../tools/barotrauma_harness/README.md) и skill [barotrauma-testing](../../.codex/skills/barotrauma-testing/SKILL.md). Основной профиль игры не меняется; стенды и результаты находятся в `Temp/barotrauma-harness` установленной игры.

**Пример:** проверка загрузки мода в матрице Russian/English × 1280×720/1920×1080:

```powershell
python -B tools/barotrauma_harness/harness.py doctor
python -B tools/barotrauma_harness/harness.py run --scenario tools/barotrauma_harness/examples/storage.json --owner my-chat --id ass-check-01 --dry-run
python -B tools/barotrauma_harness/harness.py run --scenario tools/barotrauma_harness/examples/storage.json --owner my-chat --id ass-check-01
```

Задавай собственный `owner` и новый `id` для каждого прогона. Проверки самой тулзы:

```powershell
python -B -m unittest discover -s tools/barotrauma_harness -p 'test_*.py' -v
```

## Форматирование и линт

Форматирование:

```powershell
python tools/luafmt/luafmt.py
```

Проверка форматирования без изменения файлов:

```powershell
python tools/luafmt/luafmt.py --check
```

Линт:

```powershell
python tools/lualint/lualint.py
```

Параметры запуска и требования — в README [luafmt](../../tools/luafmt/README.md) и [lualint](../../tools/lualint/README.md).

Selene использует `lua52` и единый `selene_std_luacs.yml` для клиента и сервера.
