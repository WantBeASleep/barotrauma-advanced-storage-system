"""Подготовка снимков, жизненный цикл собственных процессов и файловый IPC."""
from __future__ import annotations

import json
import os
from pathlib import Path
import re
import shutil
import socket
import subprocess
import tempfile
import time
import uuid
import xml.etree.ElementTree as ET

from model import UserError, number, read_json
from storage import Store, atomic_json, no_links, safe_remove, sha, tree_files

HERE = Path(__file__).resolve().parent
TERMINAL = {'succeeded', 'failed', 'expired', 'abandoned'}


def native(action, path, game=None):
    command = ['pwsh', '-NoProfile', '-File', str(HERE / 'native.ps1'), '-Action', action, '-Runtime', str(path)]
    if game:
        command += ['-GameRoot', str(game)]
    # Дочерняя игра может наследовать лишние handles помощника. Файлы вместо
    # PIPE позволяют дождаться только pwsh, не EOF от работающей игры.
    with tempfile.TemporaryFile() as output, tempfile.TemporaryFile() as errors:
        result = subprocess.run(command, stdout=output, stderr=errors)
        output.seek(0)
        errors.seek(0)
        stdout = output.read().decode('utf-8-sig', errors='replace')
        stderr = errors.read().decode('utf-8-sig', errors='replace')
    if result.returncode:
        raise UserError(f'Ошибка native/{action}: {stderr.strip() or stdout.strip()}')
    try:
        return json.loads(stdout.strip())
    except ValueError as error:
        raise UserError(f'Некорректный ответ native/{action}: {stdout[:1000]}') from error


def copy_tree(source: Path, destination: Path):
    files = list(tree_files(source))
    before = {item.relative_to(source).as_posix(): sha(item) for item in files}
    destination.mkdir(parents=True, exist_ok=True)
    for source_file in files:
        target = destination / source_file.relative_to(source)
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source_file, target)
    after = {item.relative_to(source).as_posix(): sha(item) for item in tree_files(source)}
    copied = {name: sha(destination / name) for name in before}
    if before != after or before != copied:
        raise UserError(f'Источник изменился во время копирования: {source}; повторите подготовку после окончания записи.')


def xml_value(value):
    return str(value).lower() if isinstance(value, bool) else str(value)


def configure(path, profile, approval_root=None):
    root = ET.Element('config', {'language': profile['language'], 'savepath': '',
        'savedebugconsolelogs': 'true', 'verboselogging': 'false', 'enablesplashscreen': 'false',
        'enablesubmarineautosave': 'false', 'pauseonfocuslost': 'false',
        'senduserstatistics': 'false'})
    for key, value in profile['settings'].items():
        for old in list(root.attrib):
            if old.casefold() == key.casefold():
                del root.attrib[old]
        root.set(key, xml_value(value))
    ET.SubElement(root, 'graphicssettings', {'displaymode': 'Windowed', 'width': str(profile['width']),
        'height': str(profile['height']), 'vsync': 'false', 'framelimit': str(profile['fps']),
        'hudscale': str(profile['ui_scale']), 'inventoryscale': str(profile['ui_scale']), 'textscale': str(profile['ui_scale'])})
    audio_enabled = profile.get('audio', False)
    audio = {'muteonfocuslost': xml_value(not audio_enabled)}
    if not audio_enabled:
        audio.update({key: '0' for key in ('musicvolume', 'soundvolume', 'uivolume', 'voicechatvolume')})
    ET.SubElement(root, 'audio', audio)
    packages = ET.SubElement(root, 'contentpackages')
    core = 'LocalMods/harness-core/' + Path(profile['core']).name if profile['core'] else 'Content/ContentPackages/Vanilla.xml'
    ET.SubElement(packages, 'corepackage', path=core)
    regular = ET.SubElement(packages, 'regularpackages')
    for mod in profile['mods']:
        if mod['enabled']:
            ET.SubElement(regular, 'package', path=f'LocalMods/{mod["name"]}/filelist.xml')
    ET.ElementTree(root).write(path / 'config_player.xml', encoding='utf-8', xml_declaration=True)
    server = profile['server']
    ET.ElementTree(ET.Element('serversettings', {'ServerName': server['name'], 'IsPublic': 'false',
        'EnableUPnP': 'false', 'RequireAuthentication': xml_value(server['require_authentication']),
        'Port': str(server['port']), 'QueryPort': str(server['query_port']), 'TickRate': str(server['tick_rate']),
        'MaxPlayers': str(server['max_players']), 'AutoRestart': 'false'})).write(path / 'serversettings.xml', encoding='utf-8')
    approvals = ET.Element('ApprovedAssemblies')
    if profile['luacs']['enabled']:
        values = {'CsRunPolicy': 'Enabled' if profile['luacs']['csharp'] else 'Disabled',
                  'DisableLuaSandbox': xml_value(not profile['luacs']['sandbox']),
                  'IsCsEnabledForSession': xml_value(profile['luacs']['csharp'])}
        defaults = path / 'LocalMods/luacs/Config/SettingsShared.xml'
        xml = ET.parse(defaults)
        for item in xml.findall('./Settings/Setting'):
            if item.get('Name') in values:
                item.set('Value', values[item.get('Name')])
        xml.write(defaults, encoding='utf-8', xml_declaration=True)
        persisted = ET.Element('Configuration')
        group = ET.SubElement(persisted, 'LuaCsForBarotrauma')
        for key, value in values.items():
            ET.SubElement(group, key, Value=value)
        settings = path / 'Data/Mods/LuaCsForBarotrauma/SettingsData.xml'
        settings.parent.mkdir(parents=True, exist_ok=True)
        ET.ElementTree(persisted).write(settings, encoding='utf-8', xml_declaration=True)
        if profile['luacs']['csharp']:
            for mod in profile['mods']:
                if not mod['enabled']:
                    continue
                for side in ('Client', 'Server'):
                    binaries = path / 'LocalMods' / mod['name'] / 'Windows' / side
                    if binaries.exists():
                        for binary in binaries.glob('*.dll'):
                            final_path = (approval_root or path) / binary.relative_to(path)
                            ET.SubElement(approvals, 'ApprovedAssembly', filePath=final_path.as_posix(), hash=sha(binary, 'md5'))
    (path / 'Data').mkdir(exist_ok=True)
    ET.ElementTree(approvals).write(path / 'Data/approvedassemblies.xml', encoding='utf-8', xml_declaration=True)


class Runtime:
    def __init__(self, store: Store, name: str, owner: str | None):
        self.store, self.name, self.owner = store, name.lower(), owner
        self.path = store.instance(name)
        self.created_uuid = None

    def meta(self, write=False):
        if write and (not isinstance(self.owner, str) or not self.owner.strip()):
            raise UserError('Для изменения стенда требуется непустой --owner.')
        result = self.store.read(self.name, self.owner if write else None)
        if write:
            list(tree_files(self.path, development=False))
        return result

    def process(self):
        if not (self.path / 'process.json').is_file():
            return None
        return native('Inspect', self.path)

    def status(self):
        meta = self.meta()
        process = self.process()
        live = read_json(self.path / 'live.json') if (self.path / 'live.json').is_file() else {}
        if live.get('session') != meta.get('session'):
            live = {}
        return {'id': self.name, 'owner': meta['owner'], 'process': process, 'ready': meta.get('ready', False),
                'profile': meta['profile'], 'live': live}

    def snapshot(self):
        profile = self.meta()['profile']
        roots = [self.path / 'LocalMods' / mod['name'] for mod in profile['mods']]
        if profile['core']:
            roots.append(self.path / 'LocalMods/harness-core')
        roots += [self.path / name for name in ('Content', 'DLC') if (self.path / name).exists()]
        files = [item for root in roots for item in tree_files(root)]
        files += [p for p in self.path.iterdir() if p.suffix.casefold() in {'.dll', '.exe'} and p.is_file()]
        return {p.relative_to(self.path).as_posix(): sha(p) for p in files}

    def verify_snapshot(self):
        expected = read_json(self.path / 'snapshot.json')
        actual = self.snapshot()
        if expected != actual:
            changed = sorted(k for k in expected.keys() | actual.keys() if expected.get(k) != actual.get(k))
            raise UserError('Снимок изменился; выполните sync/reset: ' + ', '.join(changed[:5]))
        isolation = read_json(self.path / 'isolation.json')
        if Path(isolation['profile']).resolve() != (self.path / 'Profile').resolve():
            raise UserError('Профиль патча изоляции не принадлежит стенду.')
        for item in isolation['assemblies']:
            if sha(self.path / item['name']) != item['patched']:
                raise UserError('Патч изоляции повреждён.')

    def create(self, profile, dry_run=False):
        if not isinstance(self.owner, str) or not self.owner.strip():
            raise UserError('Требуется --owner.')
        if self.path.exists():
            raise UserError('Стенд уже существует; выберите другой ID или reset.')
        if Path(profile['game']).resolve() != self.store.game:
            raise UserError('Профиль относится к другой игре.')
        sources = [Path(mod['path']) for mod in profile['mods']]
        if profile['core']:
            sources.append(Path(profile['core']).parent)
        sources += [self.store.game / name for name in ('Data', 'Submarines', 'x64', 'Content', 'DLC') if (self.store.game / name).exists()]
        for source in sources:
            if self.path.is_relative_to(source) or source.is_relative_to(self.path):
                raise UserError('Источник пересекается с runtime.')
            list(tree_files(source))
        if dry_run:
            return {'action': 'create', 'id': self.name, 'path': str(self.path), 'profile': profile, 'dryRun': True}
        with self.store.lock(self.name):
            if self.path.exists():
                raise UserError('Стенд уже создан другим процессом.')
            self.path.mkdir()
            meta = {'schema': 1, 'id': self.name, 'uuid': uuid.uuid4().hex, 'owner': self.owner,
                    'profile': profile, 'ready': False, 'session': None, 'created': time.time()}
            atomic_json(self.path / 'instance.json', meta)
            self.created_uuid = meta['uuid']
            self.materialize(meta)
        return {'action': 'create', 'id': self.name, 'path': str(self.path), 'ready': True}

    def materialize(self, meta):
        profile, game = meta['profile'], self.store.game
        for source in game.iterdir():
            if source.is_file() and source.suffix.casefold() in {'.exe', '.dll', '.json', '.xml', '.txt'} and source.name not in {'config_player.xml', 'serversettings.xml', '.last_crash.xml'}:
                no_links(source)
                shutil.copy2(source, self.path / source.name)
        for name in ('Data', 'Submarines', 'x64', 'Content', 'DLC'):
            if (game / name).exists():
                copy_tree(game / name, self.path / name)
        for name in ('Data/Mods',):
            safe_remove(self.path / name, self.path)
        for name in ('Profile', 'LocalMods', 'Tools', 'Ipc', 'ConsoleLogs'):
            (self.path / name).mkdir(exist_ok=True)
        for mod in profile['mods']:
            source = Path(mod['path'])
            if self.path.is_relative_to(source) or source.is_relative_to(self.path):
                raise UserError('Источник пакета пересекается с runtime.')
            copy_tree(source, self.path / 'LocalMods' / mod['name'])
        if profile['core']:
            copy_tree(Path(profile['core']).parent, self.path / 'LocalMods/harness-core')
        configure(self.path, profile)
        native('Prepare', self.path, game)
        native('Build', self.path, game)
        atomic_json(self.path / 'snapshot.json', self.snapshot())
        meta['toolHashes'] = {p.relative_to(HERE).as_posix(): sha(p) for p in tree_files(HERE) if p.suffix in {'.py', '.ps1', '.cs', '.lua'}}
        meta['ready'] = True
        atomic_json(self.path / 'instance.json', meta)

    def start(self, timeout=120, dry_run=False):
        number(timeout, .01, 3600, 'timeout')
        self.meta(True)
        if dry_run:
            return self._start(timeout, True)
        with self.store.lock(self.name, timeout=timeout):
            return self._start(timeout, False)

    def _start(self, timeout, dry_run):
        meta = self.meta(True)
        if not meta.get('ready'):
            raise UserError('Подготовка не завершена; выполните reset.')
        if self.process():
            raise UserError('Собственный процесс уже работает.')
        try:
            root = ET.parse(self.path / 'config_player.xml').getroot()
        except ET.ParseError as error:
            raise UserError(f'Повреждён config_player.xml: {error}') from error
        paths = [value for key, value in root.attrib.items() if key.casefold() == 'savepath']
        if len(paths) != 1 or paths[0]:
            raise UserError('SavePath должен быть единственным пустым атрибутом; профиль задаёт патч.')
        self.verify_snapshot()
        if dry_run:
            return {'action': 'start', 'id': self.name, 'dryRun': True}
        profile = meta['profile']
        if profile['kind'] == 'server':
            sockets = []
            try:
                for port in (profile['server']['port'], profile['server']['query_port']):
                    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
                    sockets.append(sock)
                    if os.name == 'nt':
                        sock.setsockopt(socket.SOL_SOCKET, socket.SO_EXCLUSIVEADDRUSE, 1)
                    sock.bind(('0.0.0.0', port))
            except OSError as error:
                raise UserError(f'Порт сервера занят: {error}') from error
            finally:
                for sock in sockets:
                    sock.close()
        self.abandon_pending()
        for crash in ('crashreport.log', '.last_crash.xml'):
            source = self.path / crash
            if source.exists():
                source.replace(self.path / 'Ipc' / (uuid.uuid4().hex + '-' + crash.lstrip('.')))
        configure(self.path, profile)
        meta['session'] = uuid.uuid4().hex
        atomic_json(self.path / 'instance.json', meta)
        native('Start', self.path)
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            status = self.status()
            if not status['process']:
                raise UserError(f'Процесс завершился во время загрузки; смотрите {self.path / "hook.log"}')
            live = status['live']
            if live.get('fatal'):
                raise UserError(live['fatal'])
            if live.get('ready'):
                return status
            time.sleep(.3)
        raise UserError(f'Таймаут загрузки {self.name}; процесс сохранён для диагностики: {self.path}')

    def abandon_pending(self):
        ipc = no_links(self.path / 'Ipc')
        for state_path in ipc.glob('*.state.json'):
            state = read_json(no_links(state_path))
            if state.get('state') not in TERMINAL:
                previous = state.get('state')
                state.update(state='abandoned', mayHaveExecuted=previous == 'running', previousState=previous)
                atomic_json(state_path, state)
        for pending in ipc.glob('*.request.json'):
            payload = read_json(no_links(pending))
            state_path = pending.with_name(payload['id'] + '.state.json')
            if not state_path.exists():
                atomic_json(state_path, {'id': payload['id'], 'session': payload.get('session'),
                                        'state': 'abandoned', 'mayHaveExecuted': False})
            pending.unlink()

    def request(self, command, value='', timeout=60, ttl=None, dry_run=False):
        number(timeout, .01, 3600, 'timeout')
        ttl = timeout if ttl is None else number(ttl, .01, 3600, 'ttl')
        self.meta(True)
        if command not in {'status', 'console', 'lua', 'lua-file', 'screenshot', 'wait-frames', 'exit'}:
            raise UserError('Неизвестная IPC команда.')
        if dry_run:
            if command == 'lua-file' and not Path(value).is_file():
                raise UserError(f'Lua-файл не найден: {value}')
            return {'command': command, 'value': str(value), 'id': self.name, 'dryRun': True}
        with self.store.lock(self.name, timeout=timeout):
            return self._request(command, value, timeout, ttl)

    def _request(self, command, value, timeout, ttl):
        meta = self.meta(True)
        if not self.process():
            raise UserError('Собственный процесс не запущен.')
        request_id = f'{time.time_ns():020d}-{uuid.uuid4().hex}'
        payload = {'schema': 1, 'id': request_id, 'instance': meta['uuid'], 'session': meta['session'], 'owner': self.owner,
                   'command': command, 'value': str(value), 'expires': time.time() + ttl, 'timeout': timeout}
        if command in {'lua', 'lua-file'}:
            source = Path(value).read_text(encoding='utf-8-sig') if command == 'lua-file' else str(value)
            probe_dir = self.path / 'LocalMods/harness-probes/Lua'
            no_links(probe_dir)
            probe_dir.mkdir(parents=True, exist_ok=True)
            source_path = probe_dir / (request_id + '.source.lua')
            source_path.write_text(source, encoding='utf-8')
            wrapper_path = probe_dir / (request_id + '.lua')
            wrapper = (HERE / 'lua_wrapper.lua').read_text(encoding='utf-8')
            wrapper = wrapper.replace('__REQUEST_ID__', request_id).replace('__SOURCE_PATH__', source_path.relative_to(self.path).as_posix())
            wrapper_path.write_text(wrapper, encoding='utf-8')
            payload['value'] = wrapper_path.relative_to(self.path).as_posix()
            payload['command'] = 'lua'
        atomic_json(self.path / 'Ipc' / (request_id + '.state.json'),
                    {'id': request_id, 'session': meta['session'], 'state': 'queued'})
        atomic_json(self.path / 'Ipc' / (request_id + '.request.json'), payload)
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            result = self.result(request_id)
            if result['state'] in TERMINAL:
                return result
            time.sleep(.1)
        result = self.result(request_id)
        result['timedOut'] = True
        result['message'] = 'Ожидание истекло; запрос мог начаться. Читайте result по ID, не повторяйте действие автоматически.'
        return result

    def result(self, request_id):
        self.meta()
        if not re.fullmatch(r'[0-9]{20}-[0-9a-f]{32}', request_id):
            raise UserError('Некорректный ID запроса.')
        return read_json(no_links(self.path / 'Ipc' / (request_id + '.state.json')))

    def stop(self, terminate=False, dry_run=False):
        self.meta(True)
        if dry_run:
            return {'action': 'stop', 'terminate': terminate, 'dryRun': True}
        with self.store.lock(self.name, timeout=60):
            self.meta(True)
            if not self.process():
                if not terminate:
                    self.check_exit()
                return {'action': 'stop', 'stopped': True}
            if terminate:
                native('Kill', self.path)
            else:
                response = self._request('exit', '', 30, 30)
                if response.get('state') != 'succeeded':
                    raise UserError(f'Выход не подтверждён: {response}')
            deadline = time.monotonic() + 30
            while self.process():
                if time.monotonic() > deadline:
                    raise UserError('Процесс не завершился; доступен stop --terminate.')
                time.sleep(.2)
            if not terminate:
                self.check_exit()
            return {'action': 'stop', 'stopped': True}

    def check_exit(self):
        session = self.meta().get('session')
        if not session:
            return
        if (self.path / 'fault.json').is_file():
            fault = read_json(no_links(self.path / 'fault.json'))
            if fault.get('session') == session:
                raise UserError(f'Процесс завершился с необработанной ошибкой: {fault.get("error")}')
        exited = read_json(no_links(self.path / 'exited.json')) if (self.path / 'exited.json').is_file() else {}
        if exited.get('session') != session or exited.get('code') != 0:
            raise UserError('Не подтверждён штатный выход текущей сессии; смотрите fault/exited/stderr.')

    def sync(self, dry_run=False):
        def prepare_sources(meta):
            sources = [(Path(mod['path']), self.path / 'LocalMods' / mod['name']) for mod in meta['profile']['mods']]
            if meta['profile']['core']:
                sources.append((Path(meta['profile']['core']).parent, self.path / 'LocalMods/harness-core'))
            for source, target in sources:
                list(tree_files(source))
                if not (source / ('filelist.xml' if target.name != 'harness-core' else Path(meta['profile']['core']).name)).is_file():
                    raise UserError(f'Исчез манифест пакета: {source}')
                if source.is_relative_to(self.path) or self.path.is_relative_to(source):
                    raise UserError('Источник пересекается с runtime.')
            return sources
        meta = self.meta(True)
        if self.process():
            raise UserError('Перед sync остановите стенд.')
        prepare_sources(meta)
        if dry_run:
            return {'action': 'sync', 'dryRun': True}
        with self.store.lock(self.name):
            meta = self.meta(True)
            if self.process():
                raise UserError('Перед sync остановите стенд.')
            sources = prepare_sources(meta)
            stage = self.path / ('.sync-' + uuid.uuid4().hex)
            backup = stage / 'backup'
            installed = []
            preserve_backup = False
            previous_snapshot = read_json(self.path / 'snapshot.json')
            try:
                stage.mkdir()
                for source, target in sources:
                    copy_tree(source, stage / target.relative_to(self.path))
                    manifest = 'filelist.xml' if target.name != 'harness-core' else Path(meta['profile']['core']).name
                    if not (stage / target.relative_to(self.path) / manifest).is_file():
                        raise UserError(f'Манифест исчез при подготовке снимка: {source}')
                configure(stage, meta['profile'], approval_root=self.path)
                relative_paths = [target.relative_to(self.path) for _, target in sources]
                relative_paths += [Path(name) for name in ('config_player.xml', 'serversettings.xml', 'Data/approvedassemblies.xml')]
                if meta['profile']['luacs']['enabled']:
                    relative_paths.append(Path('Data/Mods/LuaCsForBarotrauma/SettingsData.xml'))
                atomic_json(self.path / 'instance.json', {**meta, 'ready': False})
                for relative in relative_paths:
                    target, saved, new = self.path / relative, backup / relative, stage / relative
                    saved.parent.mkdir(parents=True, exist_ok=True)
                    had_target = target.exists()
                    if had_target:
                        target.rename(saved)
                    installed.append((target, saved, had_target))
                    target.parent.mkdir(parents=True, exist_ok=True)
                    new.rename(target)
                atomic_json(self.path / 'snapshot.json', self.snapshot())
                atomic_json(self.path / 'instance.json', {**meta, 'ready': True})
            except (OSError, UserError) as error:
                rollback_errors = []
                for target, saved, had_target in reversed(installed):
                    try:
                        safe_remove(target, self.path)
                        if had_target:
                            saved.rename(target)
                    except (OSError, UserError) as rollback_error:
                        rollback_errors.append(str(rollback_error))
                if rollback_errors:
                    preserve_backup = True
                    atomic_json(self.path / 'instance.json', {**meta, 'ready': False})
                    raise UserError(f'Откат не завершён; резерв сохранён в {backup}: {rollback_errors}') from error
                atomic_json(self.path / 'snapshot.json', previous_snapshot)
                atomic_json(self.path / 'instance.json', meta)
                raise
            finally:
                if not preserve_backup:
                    safe_remove(stage, self.path)
            return {'action': 'sync', 'ready': True}

    def reset(self, dry_run=False):
        self.meta(True)
        if self.process():
            raise UserError('Перед reset остановите стенд.')
        if dry_run:
            return {'action': 'reset', 'dryRun': True}
        with self.store.lock(self.name):
            meta = self.meta(True)
            if self.process():
                raise UserError('Перед reset остановите стенд.')
            meta['ready'] = False
            atomic_json(self.path / 'instance.json', meta)
            for name in ('Profile', 'LocalMods', 'Data', 'Content', 'DLC', 'Submarines', 'LuaCs.Temp'):
                safe_remove(self.path / name, self.path)
            self.materialize(meta)
        return {'action': 'reset', 'ready': True}

    def recover(self, previous_owner, dry_run=False):
        if not isinstance(self.owner, str) or not self.owner.strip() or not previous_owner:
            raise UserError('Восстановление требует --owner и --previous-owner.')
        self.store.read(self.name, previous_owner)
        if self.process():
            raise UserError('Восстановить владение можно только остановленным стендом.')
        if dry_run:
            return {'action': 'recover', 'dryRun': True, 'newOwner': self.owner}
        with self.store.lock(self.name):
            meta = self.store.read(self.name, previous_owner)
            if self.process():
                raise UserError('Стенд был запущен; восстановление отменено.')
            meta['owner'] = self.owner
            meta['session'] = None
            atomic_json(self.path / 'instance.json', meta)
        return {'action': 'recover', 'owner': self.owner}

    def destroy(self, confirm, dry_run=False):
        self.meta(True)
        if not confirm:
            raise UserError('Удаление требует --yes.')
        if dry_run:
            if self.process():
                raise UserError('Перед удалением остановите стенд.')
            return {'action': 'destroy', 'dryRun': True}
        with self.store.lock(self.name):
            self.meta(True)
            if self.process():
                raise UserError('Перед удалением остановите стенд.')
            safe_remove(self.path, self.store.root)
        return {'action': 'destroy', 'removed': True}
