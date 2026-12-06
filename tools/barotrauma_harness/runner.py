"""Параллельные прогоны с независимой приёмкой и сохранением доказательств."""
from __future__ import annotations

import concurrent.futures
import copy
from pathlib import Path
import shutil
import threading
import time
import uuid

from model import UserError, expand_scenario, identifier
from runtime import Runtime
from storage import Store, atomic_json, no_links, read_json


def execute_step(runtime, step, default_timeout, barrier=None):
    timeout = step.get('timeout', default_timeout)
    command = step['command']
    if command == 'barrier':
        if barrier:
            try:
                barrier.wait(timeout)
            except threading.BrokenBarrierError as error:
                raise UserError('Другой вариант не достиг барьера или истёк таймаут.') from error
        return {'state': 'succeeded', 'barrier': True, 'utcEpoch': time.time()}
    if command in {'wait', 'wait-package'}:
        expected_package = (runtime.path / 'LocalMods' / step['value'] / 'filelist.xml').resolve() if command == 'wait-package' else None
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            status = runtime.status()
            if not status['process']:
                raise UserError('Игра завершилась во время wait.')
            if status['live'].get('fatal'):
                raise UserError(status['live']['fatal'])
            if expected_package is not None:
                for package in status['live'].get('packages', []):
                    if package.get('path') and (runtime.path / package['path']).resolve() == expected_package:
                        return status
            else:
                value = status['live']
                for field in step['field'].split('.'):
                    value = value.get(field) if isinstance(value, dict) else None
                if value == step['equals']:
                    return status
            time.sleep(.2)
        if expected_package is not None:
            raise UserError(f'Пакет {step["value"]} не появился среди активных пакетов стенда.')
        raise UserError(f'Не дождались {step["field"]}={step["equals"]!r}.')
    if command == 'status':
        return runtime.status()
    value = step['file'] if command == 'lua-file' else step.get('value', '')
    result = runtime.request(command, value, timeout=timeout, ttl=step.get('ttl'))
    if result.get('state') != 'succeeded':
        raise UserError(f'Шаг {command} не выполнен: {result}')
    return result


def collect(runtime, output):
    output.mkdir(parents=True, exist_ok=True)
    for name in ('instance.json', 'snapshot.json', 'isolation.json', 'live.json', 'hook.log', 'config_player.xml', 'serversettings.xml', 'crashreport.log', 'fault.json', 'exited.json', 'stdout.log', 'stderr.log'):
        source = runtime.path / name
        if source.is_file():
            shutil.copy2(source, output / name)
    for name in ('Ipc', 'ConsoleLogs'):
        source = runtime.path / name
        if source.exists():
            shutil.copytree(source, output / name, dirs_exist_ok=True)


def run_variant(store, name, owner, profile, steps, timeout, output, keep, barrier):
    runtime = Runtime(store, name, owner)
    result = {'instance': name, 'state': 'running', 'profile': profile, 'steps': [], 'startedAt': time.time()}
    created = False
    try:
        runtime.create(profile)
        created = True
        result['startup'] = runtime.start(timeout)
        result['readyAt'] = time.time()
        if barrier:
            execute_step(runtime, {'command': 'barrier'}, timeout, barrier)
        for step in steps:
            started = time.time()
            value = execute_step(runtime, step, timeout, barrier)
            entry = {'step': step, 'startedAt': started, 'finishedAt': time.time(), 'result': value}
            if step['command'] == 'screenshot':
                entry['artifact'] = str((output / 'Ipc' / Path(value['result']['path']).name).resolve())
            result['steps'].append(entry)
        result['state'] = 'succeeded'
    except (UserError, OSError, ValueError) as error:
        result['state'], result['error'] = 'failed', str(error)
        if barrier:
            barrier.abort()
    finally:
        reserved_uuid = getattr(runtime, 'created_uuid', None)
        if not created and isinstance(reserved_uuid, str):
            try:
                reserved = runtime.meta()
                created = reserved['uuid'] == reserved_uuid and reserved['owner'] == owner
            except UserError:
                pass
        if created:
            try:
                runtime.stop()
            except UserError as error:
                result['cleanupWarning'] = str(error)
                result['state'] = 'failed'
                try:
                    runtime.stop(terminate=True)
                except UserError as terminate_error:
                    result['cleanupError'] = str(terminate_error)
                    result['state'] = 'failed'
            try:
                collect(runtime, output)
                if not keep and 'cleanupError' not in result:
                    runtime.destroy(True)
            except (OSError, UserError) as error:
                result['cleanupError'] = str(error)
                result['state'] = 'failed'
        result['finishedAt'] = time.time()
        atomic_json(output / 'result.json', result)
    return result


def run_scenario(source, owner, game_override=None, prefix=None, keep=False, dry_run=False, parallelism=None):
    if not owner or not owner.strip():
        raise UserError('Сценарию требуется --owner.')
    scenario, variants = expand_scenario(source, game_override)
    game = Path(variants[0]['profile']['game'])
    if any(Path(item['profile']['game']) != game for item in variants):
        raise UserError('Одна матрица должна использовать один каталог игры.')
    store = Store(game)
    prefix = identifier(prefix or ('run-' + time.strftime('%Y%m%d-%H%M%S') + '-' + uuid.uuid4().hex[:6]))
    names = [identifier(prefix + '-' + variant['variant']) for variant in variants]
    if any(store.instance(name).exists() for name in names):
        raise UserError('ID варианта уже занят; выберите другой --id.')
    output = no_links(store.root / '.runs' / prefix)
    if output.exists():
        raise UserError('Каталог результатов уже существует; выберите другой --id.')
    if dry_run:
        return {'dryRun': True, 'instances': names, 'variants': variants, 'scenario': scenario}
    output.mkdir(parents=True)
    atomic_json(output / 'scenario.json', scenario)
    workers = parallelism or scenario['parallelism']
    report = {'schema': 1, 'owner': owner, 'startedAt': time.time(), 'artifacts': str(output), 'variants': []}
    try:
        for offset in range(0, len(variants), workers):
            batch = variants[offset:offset + workers]
            barrier = threading.Barrier(len(batch))
            with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as pool:
                futures = [pool.submit(run_variant, store, names[offset + index], owner, variant['profile'],
                    copy.deepcopy(scenario['steps']), scenario['timeout'], output / variant['variant'], keep, barrier)
                    for index, variant in enumerate(batch)]
                for future in futures:
                    report['variants'].append(future.result())
    finally:
        report['finishedAt'] = time.time()
        report['state'] = 'succeeded' if len(report['variants']) == len(variants) and all(v['state'] == 'succeeded' for v in report['variants']) else 'failed'
        atomic_json(output / 'report.json', report)
    return report
