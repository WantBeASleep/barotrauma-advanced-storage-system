"""Независимые фоновые стенды Barotrauma и параллельные сценарии."""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import shutil
import sys

from model import RESERVED_PACKAGE_NAMES, UserError, find_game, identifier, load_profile, number
from runner import run_scenario
from runtime import Runtime
from storage import Store


class RussianParser(argparse.ArgumentParser):
    def format_help(self):
        return super().format_help().replace('usage:', 'использование:').replace('positional arguments:', 'аргументы:').replace('options:', 'параметры:')

    def format_usage(self):
        return super().format_usage().replace('usage:', 'использование:')

    def error(self, message):
        self.print_usage(sys.stderr)
        self.exit(2, 'Ошибка аргументов: ' + message + '\n')


def help_flag(parser):
    parser.add_argument('-h', '--help', action='help', help='показать справку и завершить без записи файлов')


def parser():
    result = RussianParser(description=__doc__, add_help=False,
        epilog='Пример: python tools/barotrauma_harness/harness.py smoke --mod . --owner мой-чат --dry-run')
    help_flag(result)
    result.add_argument('--game-root', type=Path, help='каталог игры; иначе game из JSON или поиск среди предков инструмента')
    result.add_argument('--json', action='store_true', help='машинный JSON-вывод, включая ошибки')
    commands = result.add_subparsers(dest='action', required=True, title='команды', metavar='команда')
    descriptions = {'doctor': 'проверить окружение без установки и записи', 'list': 'показать зарегистрированные стенды и владельцев',
        'create': 'создать полную изолированную копию из JSON-профиля', 'start': 'запустить стенд и дождаться меню/сервера',
        'status': 'прочитать живое состояние без изменения стенда', 'request': 'отправить команду своему стенду',
        'result': 'прочитать состояние и результат ранее отправленного запроса', 'sync': 'обновить пакеты остановленного стенда из исходников',
        'stop': 'завершить только собственный проверенный процесс', 'reset': 'восстановить чистую среду, сохранив прошлые IPC/логи',
        'destroy': 'удалить остановленный собственный стенд с --yes', 'recover': 'явно сменить владельца остановленного заброшенного стенда',
        'run': 'выполнить JSON-сценарий/матрицу с отдельными стендами',
        'smoke': 'запустить клиент, проверить активный пакет и получить снимок экрана'}
    for name, description in descriptions.items():
        command = commands.add_parser(name, description=description, help=description, add_help=False)
        help_flag(command)
        if name not in {'doctor', 'list', 'run', 'smoke'}:
            command.add_argument('--id', required=True, help='уникальное имя стенда: латиница, цифры, дефис, подчёркивание; регистр не учитывается')
        if name not in {'doctor', 'list', 'status', 'result'}:
            command.add_argument('--owner', required=True, help='устойчивый идентификатор вашего чата/агента; чужие стенды изменять нельзя')
            command.add_argument('--dry-run', action='store_true', help='проверить и показать действие без записи, запуска и удаления')
        if name == 'create':
            command.add_argument('--profile', required=True, type=Path, help='JSON-профиль schema=1; вложенные пути считаются от него')
        if name in {'start', 'request'}:
            command.add_argument('--timeout', type=float, default=120 if name == 'start' else 60,
                                 help='ожидание в секундах (start:120, request:60); таймаут не отменяет начатую операцию')
        if name == 'request':
            command.add_argument('command', choices=['status', 'console', 'lua', 'lua-file', 'screenshot', 'wait-frames', 'exit'], help='команда драйвера; lua-file принимает путь от текущего каталога')
            command.add_argument('value', nargs='?', default='', help='текст команды, Lua, путь или число кадров (по умолчанию пусто)')
            command.add_argument('--ttl', type=float, help='срок начала исполнения в секундах; по умолчанию равен timeout')
        if name == 'result':
            command.add_argument('request_id', help='ID из ответа request; результат можно читать после таймаута')
        if name == 'stop':
            command.add_argument('--terminate', action='store_true', help='аварийно завершить только PID с совпадающими путём и временем создания')
        if name == 'destroy':
            command.add_argument('--yes', action='store_true', help='явно разрешить удаление собственных файлов runtime')
        if name == 'recover':
            command.add_argument('--previous-owner', required=True, help='прежний owner; используйте только по явному поручению владельца')
        if name in {'run', 'smoke'}:
            command.add_argument('--id', help='префикс ID вариантов и каталога результатов; иначе время + случайный суффикс')
            command.add_argument('--keep', action='store_true', help='сохранить остановленные runtime; по умолчанию после сбора доказательств удаляются')
        if name == 'run':
            command.add_argument('--scenario', type=Path, required=True, help='JSON-сценарий schema=1; пути считаются от соответствующих JSON')
            command.add_argument('--parallelism', type=int, help='предел параллельных вариантов, 1..64; иначе из JSON, по умолчанию 4')
        if name == 'smoke':
            command.add_argument('--mod', type=Path, required=True, help='каталог проверяемого мода или его filelist.xml; путь от текущего каталога')
            command.add_argument('--mod-name', help='имя папки пакета в стенде; по умолчанию исходное имя, если оно допустимо и свободно, иначе smoke-mod')
            command.add_argument('--workshop', action='append', default=[], help='ID установленной зависимости Workshop; можно указать несколько раз в порядке загрузки')
            command.add_argument('--no-luacs', action='store_true', help='не подключать LuaCs; по умолчанию LuaCs, C# и sandbox включены')
    return result


def smoke_package_name(folder_name, workshop, luacs_enabled):
    reserved = RESERVED_PACKAGE_NAMES.union(workshop)
    if luacs_enabled:
        reserved.add('luacs')
    try:
        name = identifier(folder_name)
    except UserError:
        return 'smoke-mod'
    return 'smoke-mod' if name.casefold() in reserved else name


def dispatch(args):
    if args.action == 'smoke':
        source = args.mod.expanduser()
        if source.is_file() and source.name.casefold() != 'filelist.xml':
            raise UserError('Путь пакета должен вести к папке или filelist.xml.')
        source = source.resolve()
        folder_name = source.parent.name if source.is_file() else source.name
        luacs_enabled = not args.no_luacs
        name = args.mod_name if args.mod_name is not None else smoke_package_name(folder_name, args.workshop, luacs_enabled)
        scenario = {
            'schema': 1,
            'profile': {'schema': 1, 'luacs': {'enabled': luacs_enabled},
                        'mods': [{'workshop': item} for item in args.workshop] + [{'path': str(source), 'name': name}]},
            'steps': [{'command': 'wait-package', 'value': name}, {'command': 'screenshot'}],
        }
        return run_scenario(scenario, args.owner, args.game_root, args.id, args.keep, args.dry_run)
    if args.action == 'run':
        if args.parallelism is not None:
            number(args.parallelism, 1, 64, 'parallelism', True)
        return run_scenario(args.scenario, args.owner, args.game_root, args.id, args.keep, args.dry_run, args.parallelism)
    if args.action == 'create':
        profile = load_profile(args.profile, args.game_root)
        return Runtime(Store(Path(profile['game'])), args.id, args.owner).create(profile, args.dry_run)
    game = args.game_root.resolve() if args.game_root else find_game()
    store = Store(game)
    if args.action == 'doctor':
        files = ['Barotrauma.exe', 'Barotrauma.dll', 'Mono.Cecil.dll', 'Microsoft.CodeAnalysis.CSharp.dll', 'Basic.Reference.Assemblies.Net80.dll']
        checks = {name: (game / name).is_file() for name in files}
        checks['PowerShell7'] = shutil.which('pwsh') is not None
        return {'game': str(game), 'checks': checks, 'state': 'succeeded' if all(checks.values()) else 'failed'}
    if args.action == 'list':
        entries = []
        if store.root.exists():
            for path in sorted(store.root.iterdir()):
                if path.name.startswith('.') or not path.is_dir():
                    continue
                try:
                    entries.append(Runtime(store, path.name, None).status())
                except UserError as error:
                    entries.append({'id': path.name, 'error': str(error)})
        return {'instances': entries}
    runtime = Runtime(store, args.id, getattr(args, 'owner', None))
    if args.action == 'status':
        return runtime.status()
    if args.action == 'result':
        return runtime.result(args.request_id)
    if args.action == 'start':
        return runtime.start(args.timeout, args.dry_run)
    if args.action == 'request':
        return runtime.request(args.command, args.value, args.timeout, args.ttl, args.dry_run)
    if args.action == 'stop':
        return runtime.stop(args.terminate, args.dry_run)
    if args.action == 'sync':
        return runtime.sync(args.dry_run)
    if args.action == 'reset':
        return runtime.reset(args.dry_run)
    if args.action == 'destroy':
        return runtime.destroy(args.yes, args.dry_run)
    if args.action == 'recover':
        return runtime.recover(args.previous_owner, args.dry_run)
    raise UserError('Неизвестное действие.')


def main(argv=None):
    args = parser().parse_args(argv)
    try:
        value = dispatch(args)
    except (UserError, OSError, ValueError) as error:
        value = {'state': 'failed', 'error': str(error)}
    print(json.dumps(value, ensure_ascii=False, indent=2))
    return 1 if value.get('state') in {'failed', 'expired', 'abandoned', 'running', 'queued'} or value.get('timedOut') else 0


if __name__ == '__main__':
    raise SystemExit(main())
