"""Сценарии: ошибки и очистка не должны затрагивать чужие стенды."""
import tempfile
import json
import subprocess
import sys
import unittest
from pathlib import Path
from unittest import mock

from model import UserError
from runner import execute_step, run_variant, run_scenario


class RunnerTests(unittest.TestCase):
    def test_smoke_uses_safe_alias_for_unusable_folder_names(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            game = root / 'steamapps/common/game'
            game.mkdir(parents=True)
            (game / 'Barotrauma.exe').touch()
            for workshop_id in ('2559634234', '123456'):
                dependency = game.parent.parent / 'workshop/content/602960' / workshop_id
                dependency.mkdir(parents=True)
                (dependency / 'filelist.xml').touch()
            script = Path(__file__).with_name('harness.py').resolve()
            for folder_name, dependency, explicit_name, expected in (
                ('Мой мод.v2', [], [], 'smoke-mod'),
                ('LuaCS', [], [], 'smoke-mod'),
                ('123456', ['--workshop', '123456'], [], 'smoke-mod'),
                ('harness-core', [], [], 'smoke-mod'),
                ('Мой мод.v2', [], ['--mod-name', 'selected-mod'], 'selected-mod'),
            ):
                with self.subTest(folder=folder_name, explicit_name=explicit_name):
                    mod = root / folder_name
                    mod.mkdir(exist_ok=True)
                    (mod / 'filelist.xml').touch()
                    other_file = mod / 'other.xml'
                    other_file.touch()
                    base = [sys.executable, '-X', 'utf8', '-B', str(script), '--game-root', str(game),
                            'smoke', '--owner', 'test', '--dry-run', *dependency, *explicit_name]
                    completed = subprocess.run([*base, '--mod', '.'], cwd=mod, capture_output=True, text=True, encoding='utf-8')
                    self.assertEqual(completed.returncode, 0, completed.stderr or completed.stdout)
                    plan = json.loads(completed.stdout)
                    self.assertEqual(plan['variants'][0]['profile']['mods'][-1],
                                     {'path': str(mod.resolve()), 'name': expected, 'enabled': True})
                    self.assertEqual(plan['scenario']['steps'][0]['value'], expected)
                    rejected = subprocess.run([*base, '--mod', 'other.xml'], cwd=mod, capture_output=True, text=True, encoding='utf-8')
                    self.assertEqual(rejected.returncode, 1)
                    self.assertIn('filelist.xml', json.loads(rejected.stdout)['error'])
            self.assertFalse((game / 'Temp').exists())

    def test_smoke_plans_same_package_for_directory_and_manifest_from_another_cwd(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            game = root / 'game'
            game.mkdir()
            (game / 'Barotrauma.exe').touch()
            mod = root / 'sample-mod'
            mod.mkdir()
            (mod / 'filelist.xml').write_text('<contentpackage name="Sample"/>')
            script = Path(__file__).with_name('harness.py').resolve()
            for path in ('sample-mod', 'sample-mod/filelist.xml'):
                with self.subTest(path=path):
                    completed = subprocess.run([sys.executable, '-X', 'utf8', '-B', str(script), '--game-root', str(game),
                                                'smoke', '--mod', path, '--owner', 'test', '--id', 'smoke-test',
                                                '--no-luacs', '--dry-run'],
                                               cwd=root, capture_output=True, text=True, encoding='utf-8')
                    self.assertEqual(completed.returncode, 0, completed.stderr or completed.stdout)
                    plan = json.loads(completed.stdout)
                    self.assertTrue(plan['dryRun'])
                    self.assertEqual(plan['variants'][0]['profile']['mods'], [
                        {'path': str(mod.resolve()), 'name': 'sample-mod', 'enabled': True}])
                    self.assertEqual(plan['scenario']['steps'][0], {'command': 'wait-package', 'value': 'sample-mod'})
            self.assertFalse((game / 'Temp').exists())

    def test_wait_package_matches_the_runtime_manifest(self):
        with tempfile.TemporaryDirectory() as directory:
            runtime = mock.Mock(path=Path(directory))
            expected = str(runtime.path / 'LocalMods/sample-mod/filelist.xml')
            runtime.status.side_effect = [
                {'process': {'pid': 1}, 'live': {'packages': [
                    {'name': 'Sample', 'path': str(runtime.path.parent / 'sample-mod/filelist.xml')}]}},
                {'process': {'pid': 1}, 'live': {'packages': [{'name': 'Sample', 'path': expected}]}},
            ]
            result = execute_step(runtime, {'command': 'wait-package', 'value': 'sample-mod'}, 1)
            self.assertEqual(result['live']['packages'][0]['path'], expected)
            self.assertEqual(runtime.status.call_count, 2)

    def test_failed_lua_and_pending_timeout_are_never_success(self):
        runtime = mock.Mock()
        for result in ({'state': 'failed', 'result': 'assert'}, {'state': 'running', 'timedOut': True}):
            runtime.request.return_value = result
            with self.subTest(result=result), self.assertRaises(UserError):
                execute_step(runtime, {'command': 'lua', 'value': 'assert(false)'}, 1)

    def test_wait_checks_real_status(self):
        runtime = mock.Mock()
        runtime.status.return_value = {'process': {'pid': 1}, 'live': {'screen': 'GameScreen'}}
        result = execute_step(runtime, {'command': 'wait', 'field': 'screen', 'equals': 'GameScreen'}, 1)
        self.assertEqual(result['live']['screen'], 'GameScreen')

    def test_failed_create_never_stops_existing_runtime(self):
        with tempfile.TemporaryDirectory() as directory:
            runtime = mock.Mock()
            runtime.create.side_effect = UserError('существующий чужой ID')
            with mock.patch('runner.Runtime', return_value=runtime):
                result = run_variant(mock.Mock(), 'existing', 'alice', {}, [], 1, Path(directory), False, None)
            self.assertEqual(result['state'], 'failed')
            runtime.stop.assert_not_called()
            runtime.destroy.assert_not_called()

    def test_crash_during_stop_is_failure_even_when_termination_cleanup_succeeds(self):
        with tempfile.TemporaryDirectory() as directory:
            runtime = mock.Mock()
            runtime.stop.side_effect = [UserError('fault during exit'), {'stopped': True}]
            runtime.start.return_value = {'ready': True}
            with mock.patch('runner.Runtime', return_value=runtime), mock.patch('runner.collect'):
                result = run_variant(mock.Mock(), 'owned', 'alice', {}, [], 1, Path(directory), False, None)
            self.assertEqual(result['state'], 'failed')

    def test_reserved_partial_create_is_collected_and_removed(self):
        with tempfile.TemporaryDirectory() as directory:
            runtime = mock.Mock()
            runtime.create.side_effect = UserError('hook build failed')
            runtime.created_uuid = 'reserved-uuid'
            runtime.meta.return_value = {'uuid': 'reserved-uuid', 'owner': 'alice'}
            with mock.patch('runner.Runtime', return_value=runtime), mock.patch('runner.collect') as collect:
                result = run_variant(mock.Mock(), 'owned', 'alice', {}, [], 1, Path(directory), False, None)
            self.assertEqual(result['state'], 'failed')
            runtime.stop.assert_called_once()
            runtime.destroy.assert_called_once_with(True)
            collect.assert_called_once()

    def test_dry_run_rejects_preexisting_artifacts_before_writes(self):
        with tempfile.TemporaryDirectory() as directory:
            root=Path(directory)
            game=root/'game'
            game.mkdir()
            (game/'Barotrauma.exe').touch()
            (game/'Temp/barotrauma-harness/.runs/existing').mkdir(parents=True)
            scenario=root/'scenario.json'
            scenario.write_text(json.dumps({'schema':1,'profile':{'schema':1,'game':str(game)},'steps':[{'command':'status'}]}))
            with self.assertRaises(UserError):
                run_scenario(scenario,'alice',prefix='existing',dry_run=True)
            self.assertFalse((game/'Temp/barotrauma-harness/.locks').exists())


if __name__ == '__main__':
    unittest.main()
