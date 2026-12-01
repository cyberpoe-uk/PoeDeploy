#!/usr/bin/env bash

source "$SCRIPT_DIR/installer/poedeck-latest.sh"

install_poedeck_from_repository() (
    if [[ -z "${POEDECK_CHECKOUT_DIR:-}" ]]; then
        trap poedeck_checkout_cleanup EXIT
    fi
    poedeck_install_latest "$@" || return $?
    if [[ " $* " != *' --dry-run '* ]]; then
        python3 "$SCRIPT_DIR/installer/kora-icons.py" ||
            warning 'Kora could not be installed. PoeDeck will use the current desktop icons.'
    fi
    if [[ " $* " != *' --dry-run '* && -d "${XDG_CONFIG_HOME:-$HOME/.config}/poedash" ]]; then
        python3 "$SCRIPT_DIR/installer/retire-poedash.py"
    fi
)

poedeploy_poedeck_selected() {
    [[ "${SELECTED_SETUP_MODULES[poedeck]:-false}" == true ]] ||
        [[ "${SELECTED_SETUP_MODULES[applications]:-false}" == true &&
           " ${SELECTED_PACKAGES[*]} " == *' @poedeck '* ]]
}

poedeploy_poedeck_flags() {
    local config="${XDG_CONFIG_HOME:-$HOME/.config}/hypr/hyprland.lua" version
    POEDECK_FLAGS=()
    if [[ "${POE_BACKEND:-pacman}" == apt ]]; then POEDECK_FLAGS+=(--no-start); fi
    if [[ -f "$config" && -O "$config" ]] &&
       version=$(Hyprland --version 2>/dev/null) &&
       [[ "$version" =~ Hyprland[[:space:]]+v?([0-9]+)\.([0-9]+) ]] &&
       (( 10#${BASH_REMATCH[1]} > 0 || 10#${BASH_REMATCH[2]} >= 55 )); then
        POEDECK_FLAGS+=(--hyprland-config "$config")
    else
        POEDECK_FLAGS+=(--no-integrate)
    fi
}

poedeploy_poedeck_installed() {
    [[ -x "$HOME/.local/bin/poedeck" && -f "${XDG_CONFIG_HOME:-$HOME/.config}/poedeck/install.json" ]]
}

install_poedeck_logged() {
    if [[ -n "${POEDEPLOY_LOG:-}" ]]; then
        install_poedeck_from_repository "$@" 2>&1 | tee -a -- "$POEDEPLOY_LOG"
    else
        install_poedeck_from_repository "$@"
    fi
}

install_bundled_dashboard_application() {
    local name="$1"
    shift 2

    ui_set_operation "Installing $name"
    local files_only=false non_interactive=false option status=0
    for option in "$@"; do
        case "$option" in
            --skip-deps|--skip-packages|--update-dashboard) files_only=true ;;
            --non-interactive) non_interactive=true ;;
        esac
    done
    if [[ "$files_only" == true ]]; then
        if ! command -v python3 >/dev/null 2>&1; then
            warning "$name needs Python 3. Install the missing dependency before refreshing dashboard files."
            FAILED_PACKAGES+=("$name")
            return 0
        fi
    else
        ensure_command_dependencies python3:python
    fi
    if [[ "${POE_BACKEND:-pacman}" == apt && "$files_only" == true && "$non_interactive" == true ]]; then
        if [[ "${PD_UI_ACTIVE:-false}" != true || "${PD_TERMINAL_OWNED:-false}" == true ]]; then
            install_poedeck_logged "$@" || status=$?
        else
            install_poedeck_from_repository "$@" || status=$?
        fi
    else
        ui_run_interactive install_poedeck_logged "$@" || status=$?
    fi
    if ((status == 0)); then
        INSTALLED_PACKAGES+=("$name")
        success "$name installed successfully."
    else
        if [[ -n "${POEDEPLOY_LOG:-}" ]]; then
            warning "$name installation failed. Review $POEDEPLOY_LOG."
        else
            warning "$name installation failed. See the terminal output above."
        fi
        FAILED_PACKAGES+=("$name")
    fi
}

validate_dashboard_update_target() {
    local requested="$1" selected_file="${XDG_CONFIG_HOME:-$HOME/.config}/poedeploy/dashboard"
    local selected
    [[ -f "$selected_file" ]] || return 0
    selected=$(< "$selected_file")
    if [[ "$selected" == poedash && "$requested" == poedeck &&
          -f "${XDG_CONFIG_HOME:-$HOME/.config}/poedash/install.json" ]]; then
        return 0
    fi
    if [[ "$selected" != "$requested" ]]; then
        warning 'A different dashboard is selected. Follow the PoeDeck migration guide before refreshing.'
        return 1
    fi
}
