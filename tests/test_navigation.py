"""Reversible planning: fake every choice, never run a package transaction."""
import unittest
from test_workflows import run_bash


class Navigation(unittest.TestCase):
    def check(self, body):
        result = run_bash(body)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        return result

    def test_full_setup_skips_unmatched_huawei_without_any_privileged_commands(self):
        self.check(r'''
matebook_audio_product_matches() { return 1; }
matebook_audio_subsystem_matches() { exit 91; }
ui_nav_choose() {
    case "$1" in
        Welcome) echo 'Full setup' ;;
        'Optional applications') : ;;
        'Review plan') echo 'Install selected sections' ;;
        *) exit 92 ;;
    esac
}
interactive_plan
[[ "$RUN_MODE" == full && "${SELECTED_SETUP_MODULES[matebook_audio]:-false}" == false ]]
[[ ${#SELECTED_SETUP_MODULES[@]} == $((${#SETUP_MODULE_IDS[@]} - 1)) ]]
''')

    def test_apt_full_setup_discloses_excluded_sections_before_review(self):
        self.check(r'''
POE_BACKEND=apt
SETUP_MODULE_IDS=(timeshift)
APT_UNAVAILABLE=('ML4W is skipped on APT.')
scope_shown=$(mktemp)
ui_nav_choose() {
    local options
    options=$(cat)
    case "$1" in
        Welcome) echo 'Full setup' ;;
        'Full setup: unavailable on this system')
            [[ "$options" == *'ML4W is skipped on APT.'* ]] || exit 91
            printf yes > "$scope_shown"
            echo 'Continue with available sections' ;;
        'Review plan')
            [[ $(< "$scope_shown") == yes ]] || exit 92
            echo 'Install selected sections' ;;
        *) exit 93 ;;
    esac
}
interactive_plan
[[ "${SELECTED_SETUP_MODULES[timeshift]}" == true ]]
[[ -z "${SELECTED_SETUP_MODULES[ml4w]:-}" ]]
''')

    def test_matching_huawei_is_in_full_plan_but_still_requires_its_runtime_opt_in(self):
        self.check(r'''
matebook_audio_product_matches() { return 0; }
matebook_audio_subsystem_matches() { return 0; }
ui_nav_choose() {
    case "$1" in Welcome) echo 'Full setup' ;; 'Optional applications') : ;; 'Review plan') echo 'Install selected sections' ;; esac
}
interactive_plan
[[ "${SELECTED_SETUP_MODULES[matebook_audio]}" == true ]]
''')

    def test_escape_and_backspace_revisit_previous_choices(self):
        self.check(r'''
navigation_index=$(mktemp)
echo 0 > "$navigation_index"
ui_nav_choose() {
    local i
    read -r i < "$navigation_index"
    echo "$((i + 1))" > "$navigation_index"
    case "$i" in
        0) [[ "$1" == Welcome ]]; echo 'Choose sections' ;;
        1) echo 'System update' ;;
        2) [[ "$1" == 'Review plan' ]]; return 125 ;;
        3) [[ "$1" == 'Setup sections' && "$3" == *'System update'* ]]; return 126 ;;
        4) [[ "$1" == Welcome ]]; echo 'Choose sections' ;;
        5) [[ "$3" == *'System update'* ]]; echo 'System update' ;;
        6) echo 'Install selected sections' ;;
        *) exit 93 ;;
    esac
}
interactive_plan
[[ "${SELECTED_SETUP_MODULES[update]}" == true && ${#SELECTED_SETUP_MODULES[@]} == 1 ]]
rm "$navigation_index"
''')

    def test_poedeck_section_goes_to_review_and_back_to_sections(self):
        self.check(r'''
section_round=$(mktemp)
echo 0 > "$section_round"
SECTION_STATUS[yay]=installed
SECTION_STATUS[uki]=unavailable
APPLICATION_STATUS[Firefox]=installed
ui_nav_choose() {
    local options n
    options=$(cat)
    case "$1" in
        Welcome) echo 'Choose sections' ;;
        'Setup sections')
            [[ "$options" == *'AUR helper (yay) (installed)'* ]] || exit 91
            [[ "$options" == *'Unified kernel images (UKI) (unavailable)'* ]] || exit 92
            [[ "$options" == *'PoeDeck desktop dashboard'* ]] || exit 93
            read -r n < "$section_round"
            echo "$((n + 1))" > "$section_round"
            if ((n == 0)); then echo 'PoeDeck desktop dashboard'; else echo 'Optional applications'; fi ;;
        'Optional applications')
            [[ "$options" == *'Firefox (installed)'* && "$options" != *PoeDeck* ]] || exit 94
            echo VLC ;;
        'Review plan')
            if [[ $(< "$section_round") == 1 ]]; then return 125; fi
            echo 'Install selected sections' ;;
    esac
}
ui_nav_prompt() { exit 95; }
interactive_plan
[[ "${SELECTED_PACKAGES[*]}" == "vlc vlc-plugins-all" && -z "${SELECTED_SETUP_MODULES[poedeck]:-}" ]]
rm "$section_round"
''')

    def test_matebook_menu_visibility_requires_model_and_codec_on_both_backends(self):
        self.check(r'''
matebook_audio_product_matches() { [[ "$model" == matched ]]; }
matebook_audio_subsystem_matches() { [[ "$codec" == matched ]]; }
poedeploy_package_installed() { return 1; }
poedeploy_apt_missing_packages() { printf '%s\n' "$@"; }
poedeploy_apt_display_manager() { echo none; }
poedeploy_ml4w_apt_packages() { return 1; }
APT_APPLICATIONS=()
for profile in poedeploy_arch_menu_status poedeploy_apt_profile; do
    model=unmatched codec=matched
    "$profile"
    [[ " ${SECTION_MENU_IDS[*]} " != *' matebook_audio '* ]] || exit 91
    [[ " ${SETUP_MODULE_IDS[*]} " != *' matebook_audio '* ]] || exit 92
    model=matched codec=unmatched
    "$profile"
    [[ " ${SECTION_MENU_IDS[*]} " != *' matebook_audio '* ]] || exit 93
    codec=matched
    "$profile"
    [[ " ${SECTION_MENU_IDS[*]} " == *' matebook_audio '* ]] || exit 94
    [[ " ${SETUP_MODULE_IDS[*]} " == *' matebook_audio '* ]] || exit 95
done
''')

    def test_backspace_at_welcome_does_not_cancel_until_escape(self):
        self.check(r'''nav_counter=$(mktemp)
echo 0 > "$nav_counter"
ui_nav_choose() {
    local n
    read -r n < "$nav_counter"
    echo "$((n + 1))" > "$nav_counter"
    if ((n == 0)); then return 126; else return 125; fi
}
if interactive_plan; then exit 95; fi
[[ "$(cat "$nav_counter")" == 2 ]]
rm "$nav_counter"
''')

    def test_root_backspace_stays_at_start_and_ctrl_c_aborts(self):
        self.check(r'''
ui_nav_choose() { return 130; }
if interactive_plan; then exit 94; else [[ "$?" == 130 ]]; fi
''')


if __name__ == '__main__':
    unittest.main()
