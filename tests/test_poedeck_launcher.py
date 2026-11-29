import os
from pathlib import Path
import subprocess
import tempfile
import unittest


class PoeDeckLauncherTests(unittest.TestCase):
    def test_dry_run_fetches_main_even_when_a_tag_points_elsewhere(self):
        launcher = Path(__file__).resolve().parents[1] / 'installer/poedeck-latest.sh'
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repo = root / 'repository'
            repo.mkdir()

            def run_git(*args):
                return subprocess.check_output(['git', '-C', str(repo), *args], text=True).strip()

            run_git('init', '-q', '--initial-branch=main')
            run_git('config', 'user.name', 'Launcher test')
            run_git('config', 'user.email', 'launcher@example.invalid')
            marker = root / 'installer-ran'
            (repo / 'install.sh').write_text(f'#!/bin/bash\ntouch "{marker}"\n')
            run_git('add', 'install.sh')
            run_git('commit', '-qm', 'Fixture installer')
            run_git('branch', 'release')
            run_git('checkout', '-q', 'release')
            (repo / 'VERSION').write_text('v99.0.0\n')
            run_git('add', 'VERSION')
            run_git('commit', '-qm', 'Published release')
            run_git('tag', 'v99.0.0')
            main_commit = run_git('rev-parse', 'main')
            self.assertNotEqual(main_commit, run_git('rev-parse', 'v99.0.0'))

            env = dict(os.environ, POEDECK_REPOSITORY=repo.as_uri())
            result = subprocess.run(['bash', str(launcher), '--dry-run'],
                                    env=env, text=True, capture_output=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn(f'Verified PoeDeck main at {main_commit}', result.stdout)
            self.assertFalse(marker.exists(), 'Dry run executed the installer')



if __name__ == '__main__':
    unittest.main()
