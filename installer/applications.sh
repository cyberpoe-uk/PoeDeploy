#!/usr/bin/env bash

source "$SCRIPT_DIR/installer/poedeck-latest.sh"

install_poedeck_from_repository() {
    poedeck_install_latest "$@"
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
        if [[ -n "${POEDEPLOY_LOG:-}" && ( "${PD_UI_ACTIVE:-false}" != true || "${PD_TERMINAL_OWNED:-false}" == true ) ]]; then
            install_poedeck_from_repository "$@" 2>&1 | tee -a -- "$POEDEPLOY_LOG" || status=$?
        else
            install_poedeck_from_repository "$@" || status=$?
        fi
    else
        ui_run_interactive install_poedeck_from_repository "$@" || status=$?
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
    case "$selected" in
        poedash|poedeck) ;;
        pendash)
            if [[ "$requested" == poedash ]]; then
                info "PoeDeck requires manual migration from the retired dashboard."
                return 0
            fi
            ;;
        *) warning "Unrecognised saved dashboard selection. Reinstall the intended dashboard."; return 1 ;;
    esac
    if [[ "$selected" != "$requested" && "$selected" != poedeck ]]; then
        warning "The selected dashboard is $selected, but this control requested $requested. Use the $selected updater to repair the bar controls."
        return 1
    fi
}
