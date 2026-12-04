"""Сценарии: ошибки и очистка не должны затрагивать чужие стенды."""
import tempfile
import json
import unittest
from pathlib import Path
from unittest import mock

from model import UserError
from runner import execute_step, run_variant, run_scenario


class RunnerTests(unittest.TestCase):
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
