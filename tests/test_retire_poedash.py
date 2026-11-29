"""Exercise PoeDash retirement with isolated desktop and package fixtures."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / 'installer/retire-poedash.py'


class RetirePoeDash(unittest.TestCase):
    def test_retirement_removes_managed_runtime_and_archives_user_data(self):
        with tempfile.TemporaryDirectory() as temp:
            home = Path(temp)
            config, state, cache = (home / name for name in ('config', 'state', 'cache'))
            old = config / 'poedash'
            new = config / 'poedeck/scripts'
            old.mkdir(parents=True)
            new.mkdir(parents=True)
            for parent in (state, cache):
                (parent / 'poedash').mkdir(parents=True)
                (parent / 'poedash/example').write_text(parent.name)
            (old / 'install.json').write_text('{}')
            (old / 'dashboard-id').write_text('poedash\n')
            (old / 'settings.json').write_text('{"custom": true}')
            (old / 'poedash.py').write_text(
                "from pathlib import Path\nimport sys\n"
                "root = Path(sys.argv[2])\n"
                "with (root / 'actions').open('a') as log: log.write(sys.argv[-1] + '\\n')\n"
            )
            (new / 'dashboard-control.py').touch()
            waybar = config / 'waybar/config.jsonc'
            waybar.parent.mkdir()
            name = 'custom/poedash'
            command = str(old / 'scripts/dashboard-control.py')
            waybar.write_text(
                '{\n    ' + json.dumps(name) + ': ' + json.dumps({'on-click': command}) + ',\n'
                '    "modules-right": ["clock", "custom/poedash", "tray"],\n'
                '    "clock": {}\n}\n'
            )
            env = dict(os.environ, XDG_CONFIG_HOME=str(config), XDG_STATE_HOME=str(state),
                       XDG_CACHE_HOME=str(cache))
            result = subprocess.run(['python3', SCRIPT], env=env, capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertFalse(old.exists())
            self.assertFalse((state / 'poedash').exists())
            self.assertFalse((cache / 'poedash').exists())
            self.assertTrue(new.is_dir())
            backup, = (state / 'poedeploy/retired-dashboards').iterdir()
            self.assertEqual((backup / 'config/actions').read_text(), 'disable\nuninstall\n')
            self.assertEqual(json.loads((backup / 'config/settings.json').read_text()), {'custom': True})
            self.assertEqual((backup / 'state/example').read_text(), 'state')
            self.assertEqual(json.loads(waybar.read_text())['modules-right'], ['clock', 'tray'])
            self.assertNotIn(name, json.loads(waybar.read_text()))
            second = subprocess.run(['python3', SCRIPT], env=env, capture_output=True, text=True)
            self.assertEqual(second.returncode, 0, second.stdout + second.stderr)
            self.assertEqual(list(backup.parent.iterdir()), [backup])
