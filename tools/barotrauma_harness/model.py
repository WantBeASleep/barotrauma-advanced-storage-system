"""Профили и сценарии: проверка данных без побочных эффектов."""
from __future__ import annotations

import copy
import itertools
import json
import math
import re
from pathlib import Path
import xml.etree.ElementTree as ET


RESERVED_PACKAGE_NAMES = {'harness-probes', 'harness-core'}


class UserError(Exception):
    """Ожидаемый отказ входных данных, среды или состояния стенда."""


def fields(data: dict, allowed: set, context: str) -> None:
    if not isinstance(data, dict):
        raise UserError(f'{context}: требуется JSON-объект.')
    extra = set(data) - allowed
    if extra:
        raise UserError(f'{context}: неизвестные поля: {", ".join(sorted(extra))}.')


def number(value, low, high, context, integer=False):
    if isinstance(value, bool) or not isinstance(value, (int, float)) or not math.isfinite(value):
        raise UserError(f'{context}: требуется конечное число.')
    if not low <= value <= high or (integer and not isinstance(value, int)):
        raise UserError(f'{context}: допустимо {low}..{high}.')
    return value


def identifier(value: str) -> str:
    if not isinstance(value, str) or not re.fullmatch(r'[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}', value):
        raise UserError('ID: используйте 1..80 латинских букв, цифр, дефисов или подчёркиваний.')
    if re.fullmatch(r'(?i:con|prn|aux|nul|com[0-9]|lpt[0-9])', value):
        raise UserError('Зарезервированное Windows имя.')
    return value


def read_json(path: Path):
    try:
        return json.loads(path.read_text(encoding='utf-8-sig'))
    except (OSError, ValueError) as error:
        raise UserError(f'Не удалось прочитать JSON {path}: {error}') from error


def resolve(value, base: Path) -> Path:
    if not isinstance(value, str) or not value.strip():
        raise UserError('Путь должен быть непустой строкой.')
    path = Path(value).expanduser()
    return (base / path).resolve() if not path.is_absolute() else path.resolve()


def find_game() -> Path:
    for parent in Path(__file__).resolve().parents:
        if (parent / 'Barotrauma.exe').is_file():
            return parent
    raise UserError('Не найден каталог игры. Укажите --game-root или поле game в профиле.')


def boolean(value, name):
    if not isinstance(value, bool):
        raise UserError(f'{name}: требуется true/false.')
    return value


def load_profile(path: Path | dict, game_override=None, *, base=None) -> dict:
    data = copy.deepcopy(path) if isinstance(path, dict) else read_json(Path(path))
    base = Path(base or (Path.cwd() if isinstance(path, dict) else Path(path).resolve().parent))
    fields(data, {'schema', 'game', 'kind', 'language', 'width', 'height', 'ui_scale', 'fps', 'audio',
                  'mods', 'modlist', 'core', 'settings', 'luacs', 'server'}, 'Профиль')
    if type(data.get('schema')) is not int or data.get('schema') != 1:
        raise UserError('Поддерживается schema=1.')
    game = Path(game_override).resolve() if game_override else (resolve(data['game'], base) if data.get('game') else find_game())
    if not (game / 'Barotrauma.exe').is_file():
        raise UserError(f'Игра не найдена: {game}')
    kind = data.get('kind', 'client')
    language = data.get('language', 'Russian')
    if kind not in ('client', 'server') or language not in ('Russian', 'English'):
        raise UserError('kind: client/server; language: Russian/English.')
    settings = data.get('settings', {})
    if not isinstance(settings, dict):
        raise UserError('settings: требуется объект XML-атрибутов корневого config.')
    seen = set()
    for key, value in settings.items():
        if not re.fullmatch(r'[a-zA-Z][a-zA-Z0-9_]*', key) or key.casefold() in seen:
            raise UserError(f'Неоднозначная настройка: {key}')
        if key.casefold() in {'savepath', 'language', 'pauseonfocuslost'}:
            raise UserError(f'{key} управляется профилем harness.')
        if not isinstance(value, (str, bool, int, float)) or (isinstance(value, float) and not math.isfinite(value)):
            raise UserError(f'Недопустимое значение settings.{key}')
        seen.add(key.casefold())
    mods = data.get('mods', [])
    if not isinstance(mods, list):
        raise UserError('mods: требуется массив.')
    if data.get('modlist'):
        try:
            modlist = resolve(data['modlist'], base)
            entries = ET.parse(modlist).getroot()
        except (ET.ParseError, OSError) as error:
            raise UserError(f'Ошибка ModList: {error}') from error
        for node in entries:
            if node.tag == 'Workshop':
                mods.append({'workshop': node.get('id')})
            elif node.tag == 'Local':
                value = node.get('path')
                if value:
                    source = resolve(value, modlist.parent)
                    if not source.exists():
                        source = resolve(value, game)
                elif node.get('name'):
                    source = game / 'LocalMods' / node.get('name')
                else:
                    raise UserError('Local в ModList требует path или name.')
                mods.append({'path': str(source)})
            else:
                raise UserError(f'Неизвестный элемент ModList: {node.tag}')
    normalized = []
    names = set()
    for item in mods:
        fields(item, {'path', 'workshop', 'name', 'enabled'}, 'Пакет')
        if ('path' in item) == ('workshop' in item):
            raise UserError('Пакет требует ровно одно из path/workshop.')
        if 'workshop' in item:
            workshop_id = str(item['workshop'])
            if not workshop_id.isdigit():
                raise UserError('Workshop ID должен содержать цифры.')
            source = game.parent.parent / 'workshop/content/602960' / workshop_id
        else:
            source = resolve(item['path'], base)
        if source.is_file():
            if source.name.casefold() != 'filelist.xml':
                raise UserError('Путь пакета должен вести к папке или filelist.xml.')
            source = source.parent
        if not (source / 'filelist.xml').is_file():
            raise UserError(f'Нет filelist.xml: {source}')
        name = identifier(item.get('name', source.name))
        if name.casefold() in names or name.casefold() in RESERVED_PACKAGE_NAMES:
            raise UserError(f'Повторное/зарезервированное имя пакета: {name}')
        names.add(name.casefold())
        normalized.append({'path': str(source.resolve()), 'name': name,
                           'enabled': boolean(item.get('enabled', True), 'enabled')})
    luacs = data.get('luacs', {})
    fields(luacs, {'enabled', 'csharp', 'sandbox', 'path'}, 'luacs')
    luacs = {'enabled': boolean(luacs.get('enabled', False), 'luacs.enabled'),
             'csharp': boolean(luacs.get('csharp', True), 'luacs.csharp'),
             'sandbox': boolean(luacs.get('sandbox', True), 'luacs.sandbox'),
             'path': str(resolve(luacs['path'], base)) if luacs.get('path') else str(game.parent.parent / 'workshop/content/602960/2559634234')}
    if luacs['enabled']:
        if not (Path(luacs['path']) / 'filelist.xml').is_file():
            raise UserError('Не найден LuaCs; задайте luacs.path.')
        if 'luacs' in names:
            raise UserError('Имя luacs зарезервировано включённой платформой.')
        normalized.insert(0, {'path': luacs['path'], 'name': 'luacs', 'enabled': True})
    server = data.get('server', {})
    fields(server, {'port', 'query_port', 'name', 'tick_rate', 'max_players', 'require_authentication'}, 'server')
    server = {'port': number(server.get('port', 28100), 1024, 65535, 'port', True),
              'query_port': number(server.get('query_port', 28101), 1024, 65535, 'query_port', True),
              'name': server.get('name', 'Harness private'),
              'tick_rate': number(server.get('tick_rate', 30), 1, 120, 'tick_rate', True),
              'max_players': number(server.get('max_players', 4), 1, 16, 'max_players', True),
              'require_authentication': boolean(server.get('require_authentication', False), 'require_authentication')}
    if not isinstance(server['name'], str) or not server['name'] or server['port'] == server['query_port']:
        raise UserError('Некорректные имя или совпадающие порты сервера.')
    core = str(resolve(data['core'], base)) if data.get('core') else None
    if core and not Path(core).is_file():
        raise UserError(f'Core package не найден: {core}')
    return {'schema': 1, 'game': str(game), 'kind': kind, 'language': language,
            'width': number(data.get('width', 1280), 320, 16384, 'width', True),
            'height': number(data.get('height', 720), 200, 16384, 'height', True),
            'ui_scale': number(data.get('ui_scale', 1.0), .5, 2.0, 'ui_scale'),
            'fps': number(data.get('fps', 30), 1, 240, 'fps', True),
            'audio': boolean(data.get('audio', False), 'audio'),
            'mods': normalized, 'core': core, 'settings': settings, 'luacs': luacs, 'server': server}


STEP_FIELDS = {'command', 'value', 'file', 'timeout', 'ttl', 'field', 'equals', 'label'}
COMMANDS = {'status', 'console', 'lua', 'lua-file', 'screenshot', 'wait', 'wait-package', 'wait-frames', 'barrier'}


def expand_scenario(source: Path | dict, game_override=None):
    if isinstance(source, dict):
        data, scenario_base = copy.deepcopy(source), Path.cwd()
    else:
        path = Path(source).resolve()
        data, scenario_base = read_json(path), path.parent
    fields(data, {'schema', 'profile', 'matrix', 'steps', 'parallelism', 'timeout'}, 'Сценарий')
    if type(data.get('schema')) is not int or data.get('schema') != 1 or 'profile' not in data:
        raise UserError('Сценарий требует schema=1 и profile.')
    profile_source = data['profile']
    if isinstance(profile_source, str):
        profile_path = resolve(profile_source, scenario_base)
        raw_profile, profile_base = read_json(profile_path), profile_path.parent
    else:
        raw_profile, profile_base = profile_source, scenario_base
    matrix = data.get('matrix', {})
    fields(matrix, {'language', 'resolution', 'ui_scale'}, 'matrix')
    for key, values in matrix.items():
        if not isinstance(values, list) or not values or len({json.dumps(v, sort_keys=True) for v in values}) != len(values):
            raise UserError(f'matrix.{key}: нужен непустой массив без повторов.')
    variants = []
    for index, values in enumerate(itertools.product(*matrix.values()), 1):
        profile = copy.deepcopy(raw_profile)
        for key, value in zip(matrix, values):
            if key == 'resolution':
                if not isinstance(value, list) or len(value) != 2:
                    raise UserError('resolution: ожидается [width,height].')
                profile['width'], profile['height'] = value
            else:
                profile[key] = value
        profile = load_profile(profile, game_override, base=profile_base)
        variants.append({'variant': f'v{index:02}', 'profile': profile})
        if len(variants) > 64:
            raise UserError('Матрица ограничена 64 вариантами; разделите сценарий.')
    ports = []
    for variant in variants:
        if variant['profile']['kind'] == 'server':
            ports.extend([variant['profile']['server']['port'], variant['profile']['server']['query_port']])
    if len(ports) != len(set(ports)):
        raise UserError('Варианты серверов используют пересекающиеся порты.')
    steps = data.get('steps', [])
    if not isinstance(steps, list) or not steps:
        raise UserError('Нужен непустой массив steps.')
    for step in steps:
        fields(step, STEP_FIELDS, 'Шаг')
        if step.get('command') not in COMMANDS:
            raise UserError(f'Неизвестная команда шага: {step.get("command")}')
        for key in ('timeout', 'ttl'):
            if key in step:
                number(step[key], .01, 3600, key)
        if step['command'] == 'lua-file':
            step['file'] = str(resolve(step.get('file'), scenario_base))
            if not Path(step['file']).is_file():
                raise UserError(f'Нет Lua-файла {step["file"]}')
        if step['command'] == 'wait' and (not isinstance(step.get('field'), str) or 'equals' not in step):
            raise UserError('wait требует field и equals.')
        if step['command'] == 'wait-package':
            identifier(step.get('value'))
    data['parallelism'] = number(data.get('parallelism', 4), 1, 64, 'parallelism', True)
    data['timeout'] = number(data.get('timeout', 120), .1, 3600, 'timeout')
    return data, variants
