"""Проверки владения и настоящих межпроцессных блокировок."""
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from model import UserError
from storage import Store, atomic_json, safe_remove


class StorageTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.game = Path(self.tmp.name)
        self.store = Store(self.game)

    def test_rejects_escape_and_foreign_owner(self):
        for name in ('../x', '.', 'a/b', 'CON', 'a.', 'x:y'):
            with self.subTest(name=name), self.assertRaises(UserError):
                self.store.instance(name)
        path = self.store.instance('valid')
        path.mkdir(parents=True)
        atomic_json(path / 'instance.json', {'schema': 1, 'id': 'valid', 'owner': 'alice', 'uuid': 'uuid'})
        self.assertEqual(self.store.read('valid', 'alice')['owner'], 'alice')
        with self.assertRaises(UserError):
            self.store.read('valid', 'bob')

    def test_lock_excludes_another_process_and_releases(self):
        command = [sys.executable, '-c',
                   'from pathlib import Path; from storage import Store; import sys; '
                   's=Store(Path(sys.argv[1])); '\
                   '\nwith s.lock("shared", timeout=.15): print("acquired")', str(self.game)]
        with self.store.lock('shared'):
            result = subprocess.run(command, cwd=Path(__file__).parent, capture_output=True, text=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn('занят другой операцией', result.stderr)
        result = subprocess.run(command, cwd=Path(__file__).parent, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_safe_remove_rejects_outside_root(self):
        outside = self.game / 'outside'
        outside.mkdir()
        with self.assertRaises(UserError):
            safe_remove(outside, self.store.root)
        self.assertTrue(outside.exists())

    @unittest.skipUnless(os.name == 'nt', 'Проверка Windows junction')
    def test_safe_remove_rejects_junction_even_under_development_folder(self):
        path = self.store.instance('linked')
        (path / '.vscode').mkdir(parents=True)
        outside = self.game / 'outside'
        outside.mkdir()
        marker = outside / 'keep.txt'
        marker.write_text('keep')
        link = path / '.vscode' / 'link'
        quoted = lambda p: "'" + str(p).replace("'", "''") + "'"
        result = subprocess.run(['pwsh', '-NoProfile', '-Command',
            f'New-Item -ItemType Junction -Path {quoted(link)} -Target {quoted(outside)} | Out-Null'], capture_output=True)
        self.assertEqual(result.returncode, 0)
        with self.assertRaises(UserError):
            safe_remove(path, self.store.root)
        self.assertEqual(marker.read_text(), 'keep')


if __name__ == '__main__':
    unittest.main()
