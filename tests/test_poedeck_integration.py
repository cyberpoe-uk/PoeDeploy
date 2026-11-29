"""Dependency checking and execution must use a single checked-out commit."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class CheckoutPinning(unittest.TestCase):
    def test_main_advancing_between_preflight_and_install_does_not_change_checkout(self):
        with tempfile.TemporaryDirectory() as temporary:
            repo = Path(temporary) / 'release'
            repo.mkdir()
            def git(*args):
                return subprocess.check_output(['git', '-C', str(repo), *args], text=True).strip()
            git('init', '-q', '--initial-branch=main')
            git('config', 'user.name', 'Release test')
            git('config', 'user.email', 'test@example.invalid')
            (repo / 'install.sh').write_text('#!/bin/bash\ncat "$(dirname "$0")/apt-packages.txt"\nprintf "ARG:%s\\n" "$@"\n')
            (repo / 'apt-packages.txt').write_text('python3\njq\n')
            git('add', '.')
            git('commit', '-qm', 'First release')
            expected = git('rev-parse', 'HEAD')
            body = r'''
source ./poedeploy.sh
trap poedeck_checkout_cleanup EXIT
poedeck_prepare_checkout
original=$POEDECK_CHECKOUT_DIR
manifest=$(poedeploy_poedeck_apt_packages)
[[ "$manifest" == $'python3\njq' ]]
printf 'new-dependency\n' > "$FIXTURE/apt-packages.txt"
git -C "$FIXTURE" add .
git -C "$FIXTURE" commit -qm 'Advance main during setup'
poedeck_prepare_checkout
[[ "$POEDECK_CHECKOUT_DIR" == "$original" && "$POEDECK_CHECKOUT_COMMIT" == "$EXPECTED" ]]
poedeck_install_latest --dry-run
poedeck_install_latest --skip-deps --non-interactive
'''
            result = subprocess.run(['bash', '-euo', 'pipefail', '-c', body],
                                    cwd=ROOT, capture_output=True, text=True,
                                    env=dict(os.environ, POEDECK_REPOSITORY=repo.as_uri(),
                                             FIXTURE=str(repo), EXPECTED=expected))
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertIn(f'Verified PoeDeck main at {expected}', result.stdout)
            self.assertIn('ARG:--skip-deps', result.stdout)
            self.assertNotIn('new-dependency', result.stdout)


if __name__ == '__main__':
    unittest.main()
