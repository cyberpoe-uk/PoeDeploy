"""Dependency checking and execution must use a single verified release."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class ReleasePinning(unittest.TestCase):
    def test_new_release_between_preflight_and_install_does_not_change_checkout(self):
        with tempfile.TemporaryDirectory() as temporary:
            repo = Path(temporary) / 'release'
            repo.mkdir()
            def git(*args):
                return subprocess.check_output(['git', '-C', str(repo), *args], text=True).strip()
            git('init', '-q')
            git('config', 'user.name', 'Release test')
            git('config', 'user.email', 'test@example.invalid')
            (repo / 'install.sh').write_text('#!/bin/bash\ncat "$(dirname "$0")/apt-packages.txt"\nprintf "ARG:%s\\n" "$@"\n')
            (repo / 'apt-packages.txt').write_text('python3\njq\n')
            git('add', '.')
            git('commit', '-qm', 'First release')
            git('tag', 'v0.1.0')
            expected = git('rev-parse', 'HEAD')
            body = r'''
source ./poedeploy.sh
trap poedeck_release_cleanup EXIT
poedeck_prepare_release
original=$POEDECK_RELEASE_DIR
manifest=$(poedeploy_poedash_apt_packages)
[[ "$manifest" == $'python3\njq' ]]
printf 'new-dependency\n' > "$FIXTURE/apt-packages.txt"
git -C "$FIXTURE" add .
git -C "$FIXTURE" commit -qm 'New release during setup'
git -C "$FIXTURE" tag v0.2.0
poedeck_prepare_release
[[ "$POEDECK_RELEASE_DIR" == "$original" && "$POEDECK_RELEASE_COMMIT" == "$EXPECTED" ]]
poedeck_install_latest --dry-run
poedeck_install_latest --skip-deps --non-interactive
'''
            result = subprocess.run(['bash', '-euo', 'pipefail', '-c', body],
                                    cwd=ROOT, capture_output=True, text=True,
                                    env=dict(os.environ, POEDECK_REPOSITORY=repo.as_uri(),
                                             FIXTURE=str(repo), EXPECTED=expected))
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertIn('Verified PoeDeck v0.1.0', result.stdout)
            self.assertIn('ARG:--skip-deps', result.stdout)
            self.assertNotIn('new-dependency', result.stdout)


if __name__ == '__main__':
    unittest.main()
