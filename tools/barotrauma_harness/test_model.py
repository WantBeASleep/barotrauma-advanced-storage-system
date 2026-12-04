"""Проверки пользовательских профилей и матриц."""
import json
from pathlib import Path
import tempfile
import unittest

import model


class ProfileTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.game = self.root / 'game'
        self.game.mkdir()
        (self.game / 'Barotrauma.exe').touch()
        self.mod = self.root / 'mod'
        self.mod.mkdir()
        (self.mod / 'filelist.xml').write_text('<contentpackage name="test"/>')

    def profile(self, **changes):
        data = {'schema': 1, 'game': 'game', 'mods': [{'path': 'mod', 'name': 'test'}]}
        data.update(changes)
        path = self.root / 'profile.json'
        path.write_text(json.dumps(data), encoding='utf-8')
        return path

    def test_resolves_paths_relative_to_profile(self):
        result = model.load_profile(self.profile())
        self.assertEqual(result['game'], str(self.game.resolve()))
        self.assertEqual(result['mods'][0]['path'], str(self.mod.resolve()))
        self.assertEqual(result['language'], 'Russian')

    def test_audio_is_opt_in_and_requires_boolean(self):
        self.assertFalse(model.load_profile(self.profile())['audio'])
        self.assertTrue(model.load_profile(self.profile(audio=True))['audio'])
        for value in ('false', 0, None):
            with self.subTest(value=value), self.assertRaises(model.UserError):
                model.load_profile(self.profile(audio=value))

    def test_rejects_unknown_fields_duplicate_names_and_external_savepath(self):
        for changes in ({'widht': 900}, {'settings': {'SavePath': '../outside'}},
                        {'mods': [{'path': 'mod', 'name': 'same'}, {'path': 'mod', 'name': 'same'}]},
                        {'width': True}, {'language': 'unknown'}, {'fps': float('nan')}):
            with self.subTest(changes=changes), self.assertRaises(model.UserError):
                model.load_profile(self.profile(**changes))

    def test_imports_modlist_in_order(self):
        (self.root / 'mods.xml').write_text('<mods><Local path="mod/filelist.xml"/></mods>')
        result = model.load_profile(self.profile(mods=[], modlist='mods.xml'))
        self.assertEqual(result['mods'][0]['path'], str(self.mod.resolve()))

    def test_expands_four_variants_and_rejects_ambiguous_ids(self):
        profile = self.profile()
        data = {'schema': 1, 'profile': profile.name, 'matrix': {
            'language': ['Russian', 'English'], 'resolution': [[1280, 720], [1920, 1080]]},
            'steps': [{'command': 'status'}]}
        path = self.root / 'scenario.json'
        path.write_text(json.dumps(data))
        scenario, variants = model.expand_scenario(path)
        self.assertEqual(len(variants), 4)
        self.assertEqual(len({v['variant'] for v in variants}), 4)
        data['matrix']['language'] = ['Russian', 'Russian']
        path.write_text(json.dumps(data))
        with self.assertRaises(model.UserError):
            model.expand_scenario(path)


if __name__ == '__main__':
    unittest.main()
