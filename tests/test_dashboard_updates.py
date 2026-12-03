"""Run dashboard update/download paths with local fixtures, without the network."""
import io
import os
from pathlib import Path
import subprocess
import tarfile
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class FixtureCommands(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='dashboard update ')
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.bin = self.root / 'bin'
        self.bin.mkdir()
        self.downloads = self.root / 'downloads'
        self.downloads.mkdir()
        self.record = self.root / 'installer-arguments'
        self.git_record = self.root / 'git-arguments'
        self.env = os.environ | {
            'PATH': str(self.bin) + os.pathsep + os.environ['PATH'],
            'TMPDIR': str(self.downloads), 'RECORD': str(self.record),
            'GIT_RECORD': str(self.git_record),
        }

    def command(self, name, body):
        path = self.bin / name
        path.write_text('#!/usr/bin/env bash\nset -euo pipefail\n' + body + '\n')
        path.chmod(0o755)

    def run_script(self, script, *args):
        result = subprocess.run(['bash', str(script), *args], env=self.env,
            stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=10)
        self.assertEqual(list(self.downloads.iterdir()), [], 'download directory must be cleaned up')
        return result


@unittest.skipIf(os.geteuid() == 0 or not Path('/etc/arch-release').exists(), 'PoeDeploy bootstrap requires a normal Arch user')
class PoeDeployBootstrap(FixtureCommands):
    def setUp(self):
        super().setUp()
        self.command('sudo', 'exit 98')
        self.command('pacman', 'exit 98')
        self.command('curl', r"""
[[ "$*" == *'https://github.com/cyberpoe-uk/PoeDeploy/releases/latest' ]] || exit 96
printf '%s' 'https://github.com/cyberpoe-uk/PoeDeploy/releases/tag/v9.9.9'
""")
        self.command('git', '''
printf '%s\\n' "$@" >> "$GIT_RECORD"
[[ "$1" == clone ]] || exit 97
destination="${@: -1}"
mkdir -p "$destination"
printf '%s\\n' "${FIXTURE_RELEASE_VERSION:-v9.9.9}" > "$destination/VERSION"
cat > "$destination/poedeploy.sh" <<'INSTALLER'
#!/usr/bin/env bash
printf '%s\\n' "$@" > "$RECORD"
INSTALLER
''')

    def test_unknown_dashboard_is_rejected_before_downloading(self):
        result = self.run_script(ROOT / 'poedeploy-latest', '--install-dashboard', 'unsupported')
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(self.git_record.exists())
        self.assertIn('requires poedeck', result.stderr)

    def test_dashboard_actions_and_full_setup_use_the_same_release(self):
        for slug in ('poedeck', None):
            with self.subTest(slug=slug):
                self.git_record.unlink(missing_ok=True)
                args = ['--install-dashboard', slug] if slug else []
                result = self.run_script(ROOT / 'poedeploy-latest', *args)
                self.assertEqual(result.returncode, 0, result.stderr)
                git_args = self.git_record.read_text().splitlines()
                branch = git_args[git_args.index('--branch') + 1]
                self.assertEqual(branch, 'v9.9.9')

    def test_arch_preview_uses_the_tagged_archive_without_git_or_sudo(self):
        self.command('curl', r"""
case "$*" in
    *'https://github.com/cyberpoe-uk/PoeDeploy/releases/latest')
        printf '%s' 'https://github.com/cyberpoe-uk/PoeDeploy/releases/tag/v9.9.9' ;;
    *'/refs/tags/v9.9.9 '*) touch "${@: -1}" ;;
    *) exit 96 ;;
esac
""")
        self.command('tar', r"""
destination="$4"
printf 'v9.9.9\n' > "$destination/VERSION"
cat > "$destination/poedeploy.sh" <<'INSTALLER'
printf '%s\n' "$@" > "$RECORD"
INSTALLER
""")
        result = self.run_script(ROOT / 'poedeploy-latest', '--preview')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(self.git_record.exists())
        self.assertEqual(self.record.read_text().strip(), '--preview')

    def test_mismatched_release_does_not_launch_setup(self):
        self.env['FIXTURE_RELEASE_VERSION'] = 'v9.9.8'
        result = self.run_script(ROOT / 'poedeploy-latest')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('does not match VERSION v9.9.8', result.stderr)
        self.assertFalse(self.record.exists())


if __name__ == '__main__':
    unittest.main()
