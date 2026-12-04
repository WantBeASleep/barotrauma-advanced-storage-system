"""Границы runtime: dry-run, чужой владелец и протокол поздних результатов."""
import json
import os
import subprocess
from pathlib import Path
import tempfile
import xml.etree.ElementTree as ET
import unittest
from unittest import mock

from model import UserError, load_profile
from storage import Store, atomic_json
from runtime import Runtime, copy_tree, native, configure


class RuntimeTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.game = Path(self.tmp.name) / 'game'
        self.game.mkdir()
        (self.game / 'Barotrauma.exe').touch()
        self.profile = load_profile({'schema': 1, 'game': str(self.game)})
        self.store = Store(self.game)
        self.runtime = Runtime(self.store, 'test', 'alice')

    def marker(self):
        self.runtime.path.mkdir(parents=True)
        meta = {'schema': 1, 'id': 'test', 'uuid': 'fixture', 'owner': 'alice',
                'ready': True, 'profile': self.profile, 'session': 'session'}
        atomic_json(self.runtime.path / 'instance.json', meta)
        return meta

    def test_normal_and_legacy_profiles_mute_all_playback_channels(self):
        self.runtime.path.mkdir(parents=True)
        for legacy in (False, True):
            profile = dict(self.profile)
            if legacy:
                profile.pop('audio', None)
            configure(self.runtime.path, profile)
            audio = ET.parse(self.runtime.path/'config_player.xml').find('audio')
            for key in ('musicvolume', 'soundvolume', 'uivolume', 'voicechatvolume'):
                self.assertEqual(audio.get(key), '0', key)

    def test_audio_test_profile_keeps_game_defaults_audible_without_focus(self):
        self.runtime.path.mkdir(parents=True)
        profile = load_profile({'schema': 1, 'game': str(self.game), 'audio': True})
        configure(self.runtime.path, profile)
        audio = ET.parse(self.runtime.path/'config_player.xml').find('audio')
        self.assertEqual(audio.attrib, {'muteonfocuslost': 'false'})

    def test_create_dry_run_never_creates_store(self):
        self.runtime.create(self.profile, dry_run=True)
        self.assertFalse(self.store.root.exists())

    def test_foreign_owner_cannot_stop_even_in_dry_run(self):
        self.marker()
        with self.assertRaises(UserError), mock.patch('runtime.native') as native:
            Runtime(self.store, 'test', 'bob').stop(dry_run=True)
        native.assert_not_called()

    def test_start_rejects_external_and_ambiguous_savepath_before_native(self):
        self.marker()
        for attributes in ('SavePath="outside"', 'savepath="" SavePath=""'):
            (self.runtime.path / 'config_player.xml').write_text('<config '+attributes+'/>')
            with self.subTest(attributes=attributes), mock.patch.object(self.runtime, 'process', return_value=None), \
                    mock.patch.object(self.runtime, 'verify_snapshot'), mock.patch('runtime.native') as native:
                with self.assertRaises(UserError):
                    self.runtime.start(dry_run=True)
                native.assert_not_called()

    def test_result_rejects_path_traversal_and_exposes_pending_request(self):
        self.marker()
        with self.assertRaises(UserError):
            self.runtime.result('../../outside')
        request_id = '00000000000000000001-' + 'a'*32
        atomic_json(self.runtime.path / 'Ipc' / (request_id+'.state.json'),
                    {'id': request_id, 'state': 'running', 'session': 'session'})
        self.assertEqual(self.runtime.result(request_id)['state'], 'running')

    def test_destroy_requires_explicit_confirmation_and_stopped_process(self):
        self.marker()
        with self.assertRaises(UserError):
            self.runtime.destroy(False)
        with mock.patch.object(self.runtime, 'process', return_value={'pid': 4}):
            with self.assertRaises(UserError):
                self.runtime.destroy(True)
        self.assertTrue(self.runtime.path.exists())

    def test_failed_exit_request_cannot_report_successful_stop(self):
        self.marker()
        with mock.patch.object(self.runtime, 'process', return_value={'pid': 1}), \
                mock.patch.object(self.runtime, '_request', return_value={'state': 'failed', 'result': 'busy'}):
            with self.assertRaises(UserError):
                self.runtime.stop()

    def test_recovery_requires_stopped_process_and_exact_previous_owner(self):
        self.marker()
        with mock.patch.object(self.runtime, 'process', return_value={'pid': 1}):
            with self.assertRaises(UserError):
                self.runtime.recover('alice')
        with mock.patch.object(self.runtime, 'process', return_value=None):
            with self.assertRaises(UserError):
                self.runtime.recover('bob')
            other = Runtime(self.store, 'test', 'new-owner')
            with mock.patch.object(other, 'process', return_value=None):
                other.recover('alice')
        self.assertEqual(self.store.read('test')['owner'], 'new-owner')

    def test_snapshot_refuses_source_changed_during_copy(self):
        import shutil
        source = self.game / 'source'
        source.mkdir()
        item = source / 'code.lua'
        item.write_text('old')
        original_copy = shutil.copy2
        def mutate(src, dst):
            original_copy(src, dst)
            item.write_text('new')
        with mock.patch('runtime.shutil.copy2', side_effect=mutate):
            with self.assertRaises(UserError):
                copy_tree(source, self.game / 'copied')

    def test_restart_abandons_running_state_without_request_file(self):
        self.marker()
        request_id = '00000000000000000001-' + 'b'*32
        atomic_json(self.runtime.path/'Ipc'/(request_id+'.state.json'),
                    {'id': request_id, 'state': 'running', 'session': 'session'})
        self.runtime.abandon_pending()
        self.assertEqual(self.runtime.result(request_id)['state'], 'abandoned')

    def test_sync_missing_source_preserves_last_valid_copy(self):
        self.profile['mods'] = [{'path': str(self.game/'missing'), 'name': 'mod', 'enabled': True}]
        self.marker()
        target = self.runtime.path/'LocalMods/mod'
        target.mkdir(parents=True)
        (target/'filelist.xml').write_text('<contentpackage/>')
        atomic_json(self.runtime.path/'snapshot.json', {'fixture': 'old'})
        with mock.patch.object(self.runtime, 'process', return_value=None):
            with self.assertRaises(UserError):
                self.runtime.sync()
        self.assertEqual((target/'filelist.xml').read_text(), '<contentpackage/>')
        self.assertTrue(self.runtime.meta()['ready'])

    def test_sync_copy_failure_keeps_previous_snapshot_ready(self):
        source = self.game/'source'
        source.mkdir()
        (source/'filelist.xml').write_text('<contentpackage/>')
        self.profile['mods'] = [{'path': str(source), 'name': 'mod', 'enabled': True}]
        self.marker()
        target = self.runtime.path/'LocalMods/mod'
        target.mkdir(parents=True)
        (target/'filelist.xml').write_text('previous')
        atomic_json(self.runtime.path/'snapshot.json', {'fixture': 'old'})
        with mock.patch.object(self.runtime, 'process', return_value=None), \
                mock.patch('runtime.copy_tree', side_effect=OSError('copy failed')):
            with self.assertRaises(OSError):
                self.runtime.sync()
        self.assertTrue((target/'filelist.xml').exists())
        self.assertTrue(self.runtime.meta()['ready'])

    @unittest.skipUnless(os.name == 'nt', 'Процессная проверка Windows')
    def test_reused_pid_is_not_live_instance_and_cannot_be_killed(self):
        self.marker()
        atomic_json(self.runtime.path/'process.json', {'pid': os.getpid(), 'started': '2000-01-01T00:00:00.0000000Z',
                    'executable': str(self.runtime.path/'Barotrauma.exe')})
        self.assertIsNone(self.runtime.process())
        with self.assertRaises(UserError):
            native('Kill', self.runtime.path)

    @unittest.skipUnless(os.name == 'nt', 'Проверка Windows junction')
    def test_start_refuses_destination_junction_before_any_native_or_write(self):
        self.marker()
        outside = self.game/'outside'
        outside.mkdir()
        marker = outside/'keep.txt'
        marker.write_text('unchanged')
        quoted = lambda p: "'"+str(p).replace("'", "''")+"'"
        for name in ('Profile', 'Data', 'Tools', 'Ipc'):
            link = self.runtime.path/name
            subprocess.run(['pwsh','-NoProfile','-Command',
                f'New-Item -ItemType Junction -Path {quoted(link)} -Target {quoted(outside)} | Out-Null'], check=True)
            try:
                with mock.patch('runtime.native') as calls, self.assertRaises(UserError):
                    self.runtime.start(dry_run=True)
                calls.assert_not_called()
                self.assertEqual(marker.read_text(), 'unchanged')
            finally:
                os.rmdir(link)

    def staged_fixture(self):
        source = self.game/'source'
        source.mkdir()
        (source/'filelist.xml').write_text('<contentpackage/>')
        self.profile['mods'] = [{'path': str(source), 'name': 'mod', 'enabled': True}]
        self.marker()
        target = self.runtime.path/'LocalMods/mod'
        target.mkdir(parents=True)
        (target/'filelist.xml').write_text('previous')
        atomic_json(self.runtime.path/'snapshot.json', {'fixture': 'old'})
        return source,target

    def test_sync_revalidates_staged_manifest_after_source_disappears(self):
        source,target = self.staged_fixture()
        original_copy = copy_tree
        def vanish(src,dst):
            (source/'filelist.xml').unlink()
            original_copy(src,dst)
        with mock.patch.object(self.runtime,'process',return_value=None), mock.patch('runtime.copy_tree',side_effect=vanish):
            with self.assertRaises(UserError):
                self.runtime.sync()
        self.assertEqual((target/'filelist.xml').read_text(),'previous')

    def test_sync_retains_recovery_backup_when_rollback_cannot_restore_target(self):
        source,target = self.staged_fixture()
        original_rename = Path.rename
        def deny_restore(path,destination):
            if Path(destination)==target and path!=target:
                raise OSError('Windows target busy')
            return original_rename(path,destination)
        with mock.patch.object(self.runtime,'process',return_value=None), mock.patch.object(Path,'rename',deny_restore):
            with self.assertRaises(UserError):
                self.runtime.sync()
        backups=list(self.runtime.path.glob('.sync-*/backup/LocalMods/mod/filelist.xml'))
        self.assertEqual(len(backups),1)
        self.assertEqual(backups[0].read_text(),'previous')
        self.assertFalse(self.runtime.meta()['ready'])


if __name__ == '__main__':
    unittest.main()
