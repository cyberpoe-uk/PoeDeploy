"""Dashboard controls must keep their identity and refresh without setup actions."""
import importlib.util
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from test_workflows import run_bash

ROOT = Path(__file__).resolve().parents[1]


class DashboardRouting(unittest.TestCase):
    def test_explicit_poedash_install_accepts_a_retired_selection_for_migration(self):
        result = run_bash(r'''
config_root=$(mktemp -d)
trap 'rm -rf -- "$config_root"' EXIT
export XDG_CONFIG_HOME="$config_root"
mkdir -p "$config_root/poedeploy"
printf 'pendash\n' > "$config_root/poedeploy/dashboard"
validate_dashboard_update_target poedash
''')
        self.assertEqual(result.returncode,0,result.stdout+result.stderr)
        self.assertIn('manual migration',result.stdout)

    def test_refresh_dispatch_disables_package_setup_for_dashboard(self):
        result = run_bash(r'''
load_version() { :; }
check_not_root() { :; }
check_arch() { :; }
validate_dashboard_update_target() { :; }
pd_logger_init() { :; }
install_bundled_dashboard_application() {
    case "$2" in
        poedash) [[ "$*" == 'PoeDeck update poedash --skip-deps --non-interactive' ]] || exit 91 ;;
        *) exit 93 ;;
    esac
}
main --install-dashboard poedash
''')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_cancelled_installer_reports_failure_without_an_unset_log_error(self):
        result = run_bash(r'''
unset POEDEPLOY_LOG
ensure_command_dependencies() { :; }
ui_run_interactive() { return 130; }
install_bundled_dashboard_application 'PoeDash update' poedash --skip-deps --non-interactive
[[ "${FAILED_PACKAGES[*]}" == 'PoeDash update' ]]
''')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('installation failed', result.stdout + result.stderr)
        self.assertNotIn('unbound variable', result.stdout + result.stderr)

    def test_refresh_does_not_bootstrap_packages_or_an_aur_helper(self):
        result = run_bash(r'''
ensure_command_dependencies() { exit 91; }
install_yay() { exit 92; }
command() {
    case "$*" in '-v paru'|'-v yay') return 1 ;; esac
    builtin command "$@"
}
ui_run_interactive() { :; }
install_bundled_dashboard_application 'PoeDash update' poedash --skip-deps --non-interactive
[[ ${#FAILED_PACKAGES[@]} == 0 ]]
''')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_missing_python_on_refresh_fails_without_installing_it(self):
        result = run_bash(r'''
ensure_command_dependencies() { exit 91; }
install_yay() { exit 92; }
ui_run_interactive() { exit 93; }
command() {
    if [[ "$*" == '-v python3' ]]; then return 1; fi
    builtin command "$@"
}
install_bundled_dashboard_application 'PoeDash update' poedash --skip-deps --non-interactive
[[ "${FAILED_PACKAGES[*]}" == 'PoeDash update' ]]
''')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('needs Python 3', result.stdout + result.stderr)


if __name__ == '__main__':
    unittest.main()
