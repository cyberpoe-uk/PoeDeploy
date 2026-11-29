"""No-network tests for the installer repository preflight."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
HELPERS = ROOT / "installer/repositories.sh"

APT_MOCK = r'''
poedeploy_support_message() { echo "$*" >&2; echo 'https://github.com/cyberpoe-uk/PoeDeploy/issues' >&2; }
sudo() { "$@"; }
apt-get() {
    printf 'apt-get %s\n' "$*" >> "$CALLS"
    case " $* " in
        *" update "*) [[ "$MODE" != refresh_failed ]] ;;
        *" indextargets "*)
            [[ "$MODE" != no_sources ]] && printf 'Packages|%s\n' "$INDEX"
            return 0 ;;
        *" -s "*)
            if [[ "$MODE" == boot_dependency ]]; then echo 'Inst shim-signed:amd64 [old] (new)'; fi
            [[ "$MODE" != unresolved ]] ;;
        *) return 99 ;;
    esac
}
apt-cache() {
    case "$1" in
        policy)
            if [[ "$MODE" == missing ]]; then printf '  Candidate: (none)\n'
            else printf '  Candidate: 1.0\n'; fi ;;
        madison)
            if [[ "$MODE" != installed_only ]]; then printf '%s | 1.0 | official archive\n' "$2"; fi ;;
        *) return 99 ;;
    esac
}
poedeploy_apt_preflight git
'''

PACMAN_MOCK = r'''
poedeploy_support_message() { echo "$*" >&2; }
sudo() { "$@"; }
pacman-conf() {
    if [[ "$1" == DBPath ]]; then echo /var/lib/pacman; return 0; fi
    [[ "$MODE" == no_sources ]] || echo core
    return 0
}
pacman() {
    printf '%s\n' "$*" >> "$CALLS"
    [[ "$1" == --dbpath && "$2" == /tmp/poedeploy-repos-* ]] || return 99
    case " $* " in
        *" -Sy "*) [[ "$MODE" != refresh_failed ]] ;;
        *" -Sl "*) [[ "$MODE" != no_index ]] ;;
        *" -Si "*) [[ "$MODE" != missing ]] ;;
        *" -Sp "*) [[ "$MODE" != unresolved ]] ;;
        *) return 99 ;;
    esac
}
poedeploy_pacman_preflight bash
'''

class RepositoryPreflightTests(unittest.TestCase):
    def run_check(self, mock, mode):
        with tempfile.TemporaryDirectory() as temp:
            index = Path(temp) / "Packages"
            index.write_text("Package: git\n")
            calls = Path(temp) / "calls"
            env = dict(os.environ, MODE=mode, INDEX=str(index), CALLS=str(calls), TMPDIR="/tmp")
            result = subprocess.run(
                ["bash", "-c", 'set -Eeuo pipefail; source "$1";\n' + mock, "test", str(HELPERS)],
                env=env, text=True, capture_output=True, timeout=10,
            )
            return result, calls.read_text() if calls.exists() else ""

    def test_apt_success(self):
        result, calls = self.run_check(APT_MOCK, "ok")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("APT::Update::Error-Mode=any", calls)
        self.assertIn("-s --no-remove --no-install-recommends install -- git", calls)

    def test_apt_rejects_invalid_repositories_before_simulation(self):
        for mode in ("refresh_failed", "no_sources", "missing", "installed_only"):
            with self.subTest(mode=mode):
                result, calls = self.run_check(APT_MOCK, mode)
                self.assertNotEqual(result.returncode, 0)
                self.assertNotIn("install git", calls)
                self.assertIn("github.com", result.stderr)

    def test_apt_rejects_unresolvable_transaction(self):
        result, calls = self.run_check(APT_MOCK, "unresolved")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("-s --no-remove --no-install-recommends install -- git", calls)

    def test_apt_rejects_boot_dependency(self):
        result, calls = self.run_check(APT_MOCK, "boot_dependency")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("includes boot packages", result.stderr)
        self.assertNotIn("-y", calls)

    def test_pacman_isolated_success(self):
        result, calls = self.run_check(PACMAN_MOCK, "ok")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("-Sy", calls)
        self.assertIn("-Si bash", calls)
        self.assertTrue(all(line.startswith("--dbpath /tmp/poedeploy-repos-") for line in calls.splitlines()))

    def test_pacman_failures(self):
        for mode in ("refresh_failed", "no_sources", "no_index", "missing"):
            with self.subTest(mode=mode):
                result, calls = self.run_check(PACMAN_MOCK, mode)
                self.assertNotEqual(result.returncode, 0)
                self.assertNotIn("-Syu", calls)

if __name__ == "__main__":
    unittest.main()
