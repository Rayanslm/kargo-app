import os
from pathlib import Path
import plistlib
import subprocess
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / 'prepare-sidestore-candidate.sh'
GROUP = 'group.com.rayanslm.kargo'


class CandidateSigningTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        for name in ('App', 'Widget', 'bin', 'Payload/Kargo.app/PlugIns/KargoWidget.appex'):
            (self.root / name).mkdir(parents=True, exist_ok=True)
        for name in ('Payload/Kargo.app/Kargo', 'Payload/Kargo.app/PlugIns/KargoWidget.appex/KargoWidget'):
            (self.root / name).touch()
        for name in ('App/Kargo.entitlements', 'Widget/KargoWidget.entitlements'):
            (self.root / name).write_bytes(plistlib.dumps({'com.apple.security.application-groups': [GROUP]}))
        mock = self.root / 'bin/codesign'
        mock.write_text('''#!/bin/bash
set -eu
printf '%s\\n' "$*" >> "$MOCK_LOG"
if [[ "$1" == --display ]]; then
  if [[ "${*: -1}" == *.appex ]]; then cat Widget/KargoWidget.entitlements; else cat App/Kargo.entitlements; fi
fi
''')
        mock.chmod(0o755)
        self.env = dict(os.environ, PATH=str(self.root / 'bin') + os.pathsep + os.environ['PATH'],
                        MOCK_LOG=str(self.root / 'log'))

    def run_script(self):
        return subprocess.run(['bash', str(SCRIPT), 'Payload/Kargo.app'], cwd=self.root,
                              env=self.env, text=True, capture_output=True)

    def test_signs_widget_before_app_and_verifies_both(self):
        result = self.run_script()
        self.assertEqual(result.returncode, 0, result.stderr)
        commands = (self.root / 'log').read_text().splitlines()
        self.assertEqual(len(commands), 6)
        self.assertIn('Widget/KargoWidget.entitlements', commands[0])
        self.assertTrue(commands[0].endswith('KargoWidget.appex'))
        self.assertIn('App/Kargo.entitlements', commands[1])
        self.assertTrue(commands[1].endswith('Kargo.app'))
        self.assertTrue(commands[2].startswith('--verify'))
        self.assertTrue(commands[3].startswith('--verify'))
        self.assertIn('ne prouve pas les droits Apple', result.stdout)

    def test_rejects_missing_or_different_group(self):
        (self.root / 'Widget/KargoWidget.entitlements').write_bytes(plistlib.dumps({
            'com.apple.security.application-groups': ['group.example.wrong']}))
        result = self.run_script()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('incorrects', result.stderr)

    def test_rejects_missing_widget(self):
        (self.root / 'Payload/Kargo.app/PlugIns/KargoWidget.appex/KargoWidget').unlink()
        result = self.run_script()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('manquant', result.stderr)


if __name__ == '__main__':
    unittest.main()
