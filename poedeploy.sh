#!/usr/bin/env bash

set -Eeuo pipefail

# ============================================================

# PoeDeploy - Arch Linux Setup Script

# ============================================================

ML4W_URL="https://ml4w.com/os/stable"

GITHUB_RAW_BASE="https://raw.githubusercontent.com/cyberpoe-uk/PoeDeploy/main"

VERSION_URL="${GITHUB_RAW_BASE}/VERSION"

POEDEPLOY_PLYMOUTH_THEME_URL="${GITHUB_RAW_BASE}/themes/poedeploy/plymouth/poedeploy.zip"

GITHUB_THEMES_API="https://api.github.com/repos/cyberpoe-uk/PoeDeploy/git/trees/main?recursive=1"

declare -A POEDEPLOY_PLYMOUTH_THEME_LABELS=(
    [poedeploy]="PoeDeploy"
    [blackarch-green-static]="BlackArch Green (Static)"
    [blackarch-green-animated]="BlackArch Green (Animated)"
    [blackarch-orange-static]="BlackArch Orange (Static)"
    [blackarch-orange-animated]="BlackArch Orange (Animated)"
    [blackarch-purple-static]="BlackArch Purple (Static)"
    [blackarch-purple-animated]="BlackArch Purple (Animated)"
    [blackarch-red-static]="BlackArch Red (Static)"
    [blackarch-red-animated]="BlackArch Red (Animated)"
    [blackarch-blue-static]="BlackArch Blue (Static)"
    [blackarch-blue-animated]="BlackArch Blue (Animated)"
    [blackarch-white-static]="BlackArch White (Static)"
    [blackarch-white-animated]="BlackArch White (Animated)"
)

UKI_BLACK_SPLASH_URL="${GITHUB_RAW_BASE}/assets/uki/poedeploy-black.bmp"

# ------------------------------------------------------------

# Colours

# ------------------------------------------------------------

GREEN='\033[0;32m'

YELLOW='\033[1;33m'

RED='\033[0;31m'

BLUE='\033[0;34m'

CYAN='\033[0;36m'

NC='\033[0m'

UI_WIDTH=80
UI_BOLD=''
UI_DIM=''

# ------------------------------------------------------------

# Installation tracking

# ------------------------------------------------------------

FAILED_PACKAGES=()

SKIPPED_PACKAGES=()

INSTALLED_PACKAGES=()

SELECTED_PACKAGES=()

SELECTED_APPS=()


ML4W_ENABLED=false

CONFIGURE_ML4W_SDDM=false

DEFAULT_BROWSER_ACTION="not selected"

SECURE_BOOT_ACTION="not selected"
SECURE_BOOT_VERIFY_STATUS="not run"
SECURE_BOOT_OTHER_FILES_WARNING=false
SECURE_BOOT_AUTOMATIC_ACTION="none"
BOOT_IMAGE_ACTION="not rebuilt"
declare -A VERIFIED_PLYMOUTH_UKIS=()

UKI_ACTION="not selected"

RUN_MODE="full"
ARCH_BASE_PACKAGES=(git curl wget jq zip unzip less iproute2 iputils bind openssh
    openbsd-netcat traceroute mtr tcpdump ethtool rsync nfs-utils cifs-utils
    smbclient whois nano pciutils procps-ng psmisc xdg-utils)
ARCH_SETUP_MODULE_IDS=(update yay base gpu network plymouth uki timeshift ml4w sddm fingerprint applications browser shares tailscale secure_boot matebook_audio poedeck)
SETUP_MODULE_IDS=("${ARCH_SETUP_MODULE_IDS[@]}")
SECTION_MENU_IDS=("${SETUP_MODULE_IDS[@]}")
declare -A SETUP_MODULE_LABELS=(
    [update]="System update"
    [yay]="AUR helper (yay)"
    [base]="Base system and network tools"
    [gpu]="GPU drivers"
    [network]="NetworkManager"
    [plymouth]="Plymouth boot theme"
    [uki]="Unified kernel images (UKI)"
    [timeshift]="Timeshift"
    [ml4w]="ML4W desktop"
    [sddm]="SDDM login screen"
    [fingerprint]="Fingerprint authentication"
    [poedeck]="PoeDeck desktop dashboard"
    [applications]="Optional applications"
    [browser]="Default browser"
    [shares]="SMB / NFS shares"
    [tailscale]="Tailscale service"
    [matebook_audio]="Huawei MateBook 14s audio workaround"
    [secure_boot]="Secure Boot: keys, enrollment and signing"
)
declare -A SELECTED_SETUP_MODULES=() SECTION_STATUS=() APPLICATION_STATUS=()
PROCESSED_SETUP_MODULES=()

# ------------------------------------------------------------

# Version

# ------------------------------------------------------------

SCRIPT_VERSION="unknown"

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" 2>/dev/null && pwd || true)"

for poedeploy_component in \
    ui/logger.sh ui/progress.sh ui/keyboard.sh ui/dashboard.sh ui/navigation.sh \
    installer/applications.sh installer/tailscale.sh installer/fingerprint.sh installer/matebook-audio.sh \
    installer/distribution.sh installer/repositories.sh installer/packages.sh installer/ml4w-apt.sh installer/sddm-theme-apt.sh installer/debian.sh; do
    if [[ ! -r "$SCRIPT_DIR/$poedeploy_component" ]]; then
        printf '[ERROR] PoeDeploy component is missing: %s\n' "$poedeploy_component" >&2
        exit 1
    fi
    # shellcheck source=/dev/null
    source "$SCRIPT_DIR/$poedeploy_component"
done
unset poedeploy_component

load_version() {

    local local_version_file="${SCRIPT_DIR}/VERSION"

    if [[ -f "$local_version_file" ]]; then

        SCRIPT_VERSION=$(tr -d '[:space:]' < "$local_version_file")

    elif command -v curl >/dev/null 2>&1; then

        SCRIPT_VERSION=$(curl -fsSL "$VERSION_URL" 2>/dev/null | tr -d '[:space:]' || true)

    elif command -v wget >/dev/null 2>&1; then

        SCRIPT_VERSION=$(wget -qO- "$VERSION_URL" 2>/dev/null | tr -d '[:space:]' || true)

    fi

    [[ -n "$SCRIPT_VERSION" ]] || SCRIPT_VERSION="unknown"

}

# ------------------------------------------------------------

# Output helpers

# ------------------------------------------------------------

initialise_ui() {
    local rows
    UI_WIDTH=80
    UI_BOLD=''
    UI_DIM=''
    GREEN='' YELLOW='' RED='' BLUE='' CYAN='' NC=''
    if [[ -t 1 && "${TERM:-dumb}" != dumb ]]; then
        if ! read -r rows UI_WIDTH < <(stty size 2>/dev/null </dev/tty); then
            UI_WIDTH=$(tput cols 2>/dev/null) || UI_WIDTH=80
        fi
        [[ "$UI_WIDTH" =~ ^[0-9]+$ ]] || UI_WIDTH=80
        if [[ -z "${NO_COLOR:-}" ]]; then
            BLUE=$'\033[38;2;0;79;254m'
            CYAN=$'\033[0;36m'
            GREEN=$'\033[0;32m'
            YELLOW=$'\033[1;33m'
            RED=$'\033[0;31m'
            NC=$'\033[0m'
            UI_BOLD=$'\033[1m'
            UI_DIM=$'\033[2m'
        fi
    fi
}

ui_rule() {
    local width="$UI_WIDTH" rule
    ((width <= 72)) || width=72
    ((width > 1)) || width=2
    printf -v rule '%*s' "$((width - 1))" ''
    printf '%b%s%b\n' "$UI_DIM" "${rule// /─}" "$NC"
}

ui_heading() {
    if [[ "${PD_UI_ACTIVE:-false}" == true ]]; then
        pd_log STAGE "$1${2:+ - $2}"
        ui_set_operation "$1"
        [[ "${PD_TERMINAL_OWNED:-false}" == true ]] || return 0
    fi
    printf '\n%b%s%b\n' "${BLUE}${UI_BOLD}" "$1" "$NC"
    ui_rule
    [[ -z "${2:-}" ]] || printf '%s\n' "$2"
    printf '\n'
}

ui_start_fresh_view() {
    # Scroll completed output into the terminal's normal history, then return
    # to the top of the newly blank viewport. Unlike clearing the screen, this
    # keeps the earlier setup output available when the user scrolls back.
    [[ -t 1 && "${TERM:-dumb}" != dumb ]] || return 0

    local terminal_rows i
    terminal_rows=$(tput lines 2>/dev/null) || return 0
    [[ "$terminal_rows" =~ ^[0-9]+$ ]] || return 0
    ((terminal_rows > 1)) || return 0

    for ((i = 1; i < terminal_rows; i++)); do
        printf '\n'
    done
    tput cup 0 0 2>/dev/null || printf '\033[H'
}

show_task_progress() {
    # Count sections, not time. Package builds can take very different amounts of time.
    ui_heading "Step $1 of $2  |  $3"
}

info() {
    if [[ "${PD_UI_ACTIVE:-false}" == true ]]; then
        pd_log INFO "$1"
        ui_set_operation "$1"
    fi
    if [[ "${PD_UI_ACTIVE:-false}" != true || "${PD_TERMINAL_OWNED:-false}" == true ]]; then
        printf '%b[INFO]%b %s\n' "$BLUE" "$NC" "$1"
    fi

}

success() {
    if [[ "${PD_UI_ACTIVE:-false}" == true ]]; then
        pd_log OK "$1"
        ui_set_operation "$1"
    fi
    if [[ "${PD_UI_ACTIVE:-false}" != true || "${PD_TERMINAL_OWNED:-false}" == true ]]; then
        printf '%b[ OK ]%b %s\n' "$GREEN" "$NC" "$1"
    fi

}

warning() {
    if [[ "${PD_UI_ACTIVE:-false}" == true ]]; then
        pd_log WARN "$1"
        ui_step_warning "$1"
    fi
    if [[ "${PD_UI_ACTIVE:-false}" != true || "${PD_TERMINAL_OWNED:-false}" == true ]]; then
        printf '%b[WARN]%b %s\n' "$YELLOW" "$NC" "$1"
    fi

}

error() {
    if [[ "${PD_UI_ACTIVE:-false}" == true ]]; then
        pd_log ERROR "$1"
        PD_ERROR_COUNT=$((PD_ERROR_COUNT + 1))
        ui_set_operation "$1"
    fi
    if [[ "${PD_UI_ACTIVE:-false}" != true || "${PD_TERMINAL_OWNED:-false}" == true ]]; then
        printf '%b[ERROR]%b %s\n' "$RED" "$NC" "$1"
    fi

}

die() {

    error "$1"

    exit 1

}

unexpected_error() {

    local exit_code="$1"
    local line_number="$2"

    error "Unexpected failure near line $line_number (exit code $exit_code)."
    error "PoeDeploy stopped before continuing with dependent steps."
}

trap 'unexpected_error "$?" "$LINENO"' ERR

# ============================================================

# 0. SAFETY / VERSION

# ============================================================

show_header() {
    initialise_ui
    printf '\n'
    if ((UI_WIDTH >= 74)); then
        local blue='' white='' gold='' row
        local -a gradient=('' '' '' '' '')
        if [[ -n "$NC" ]]; then
            blue=$'\033[38;5;39m'
            white=$'\033[97m'
            gold=$'\033[38;5;220m'
            gradient=($'\033[38;5;81m' $'\033[38;5;75m' $'\033[38;5;39m' $'\033[38;5;33m' $'\033[38;5;27m')
        fi
        local -a icon=(
            "${blue}╭─────────────╮"
            "${blue}│ ${white}● ● ●${blue}       │"
            "${blue}├─────────────┤"
            "${blue}│ ${white}╭─╮   ❯_${blue}    │"
            "${blue}│ ${white}│${gold}▾${white}│${blue}    ╭──╮  "
            "${blue}╰─${white}╰─╯${blue}────┤▰ │  "
            "  ${gold}▀ ▀${blue}     ╰──╯ "
        )
        local -a poe=(
            '████   ▄█▄  █████'
            '█   █ █   █ █    '
            '████  █   █ ████ '
            '█     █   █ █    '
            '█      ▀█▀  █████'
        )
        local -a deploy=(
            '████  █████ ████  █      ▄█▄  █   █'
            '█   █ █     █   █ █     █   █  █ █ '
            '█   █ ████  ████  █     █   █   █  '
            '█   █ █     █     █     █   █   █  '
            '████  █████ █     █████  ▀█▀    █  '
        )
        printf '  %s%s\n' "${icon[0]}" "$NC"
        for ((row=0; row<5; row++)); do
            printf '  %s  %s%s  %s%s%s\n' "${icon[row+1]}" "$white" "${poe[row]}" "${gradient[row]}" "${deploy[row]}" "$NC"
        done
        printf '  %s%s\n' "${icon[6]}" "$NC"
    else
        printf '%sPoeDeploy%s\n' "$BLUE" "$NC"
    fi
    printf '\nVersion: %s\n' "$SCRIPT_VERSION"
    printf '%s%s setup and configuration%s\n' "$UI_DIM" "${POE_OS_NAME:-Arch Linux}" "$NC"
    ui_rule
    printf '\n'
}

confirm_start() {

    warning "This script will make changes to your ${POE_OS_NAME:-Arch Linux} system."

    warning "It may install packages, drivers and system services."

    echo

    ui_prompt answer "Continue with PoeDeploy? [Y/n]: "

    if [[ -z "$answer" || "$answer" =~ ^[Yy]$ ]]; then
        :
    else

        info "Installation cancelled."

        exit 0

    fi

}

POEDEPLOY_IN_CHROOT=false

detect_chroot() {
    POEDEPLOY_IN_CHROOT=false
    # An unprivileged process may not inspect /proc/1/root. This probe is
    # optional; permission errors must not be presented as installer failures.
    if command -v systemd-detect-virt >/dev/null 2>&1 && systemd-detect-virt --quiet --chroot 2>/dev/null; then
        POEDEPLOY_IN_CHROOT=true
    else
        local init_root current_root
        init_root=$(stat -Lc '%d:%i' /proc/1/root/. 2>/dev/null) || return 0
        current_root=$(stat -Lc '%d:%i' /. 2>/dev/null) || return 0
        if [[ -n "$init_root" && -n "$current_root" && "$init_root" != "$current_root" ]]; then
            POEDEPLOY_IN_CHROOT=true
        fi
    fi
}

check_not_root() {

    if [[ "$EUID" -eq 0 ]]; then
        if [[ "$POEDEPLOY_IN_CHROOT" == true ]]; then
            sudo() { command "$@"; }
            warning "Chroot detected. Privileged commands will run directly. Services will only be enabled, not started."
            return 0
        fi
        die "Run PoeDeploy as a regular user. It will request sudo when required."
    fi

    POEDEPLOY_SUDO_BIN=$(type -P sudo || true)
    if [[ -z "$POEDEPLOY_SUDO_BIN" ]]; then
        die "sudo is required to run PoeDeploy."
    fi

    sudo() {
        local authentication_status
        if [[ "${PD_UI_ACTIVE:-false}" == true && "${PD_TERMINAL_OWNED:-false}" != true ]] &&
           ! command "$POEDEPLOY_SUDO_BIN" -n true 2>/dev/null; then
            ui_dashboard_pause || return $?
            if command "$POEDEPLOY_SUDO_BIN" -v </dev/tty >/dev/tty 2>&1; then
                authentication_status=0
            else
                authentication_status=$?
            fi
            if ((authentication_status == 0)); then
                # Keep keyboard ownership through the command too: sudo policy
                # may require another prompt even immediately after validation.
                if command "$POEDEPLOY_SUDO_BIN" "$@"; then
                    authentication_status=0
                else
                    authentication_status=$?
                fi
            fi
            ui_dashboard_resume
            return "$authentication_status"
        fi
        command "$POEDEPLOY_SUDO_BIN" "$@"
    }
}

can_use_checklist() {
    command -v gum >/dev/null 2>&1 &&
        [[ -t 0 && -t 2 && "${TERM:-dumb}" != dumb ]] &&
        (: </dev/tty) 2>/dev/null
}

# Options arrive on stdin. Only selected labels are written to stdout.
# Keep both menus consistent and preserve gum's cancellation exit status.
choose_checklist() {
    local header="$1" defaults="${2:-}"
    local status
    ui_dashboard_pause || return $?
    if gum choose --no-limit --selected="$defaults" \
        --cursor='> ' --cursor-prefix '[ ] ' --selected-prefix '[✓] ' \
        --unselected-prefix '[ ] ' --height=15 --no-show-help \
        --cursor.foreground='#004FFE' \
        --selected.foreground='#004FFE' \
        --header.foreground='#004FFE' \
        --header="$header"; then
        status=0
    else
        status=$?
    fi
    ui_dashboard_resume
    return "$status"
}

choose_setup_checklist() {
    local module selection label matched
    local -a options=()
    for module in "${SECTION_MENU_IDS[@]}"; do
        options+=("$(section_menu_label "$module")")
    done

    echo
    info "Choose the setup sections for this run. Nothing starts selected."
    echo "↑/↓ navigate · x toggle · Enter continue · Esc/Ctrl+C cancel"
    while true; do
        if ! selection=$(printf '%s\n' "${options[@]}" |
            choose_checklist "Setup sections"); then
            SELECTED_SETUP_MODULES=()
            return 1
        fi
        if [[ -z "$selection" ]]; then
            warning "Select at least one section, or press Esc to cancel."
            continue
        fi
        SELECTED_SETUP_MODULES=()
        while IFS= read -r label; do
            menu_option_selectable "$label" || continue
            matched=false
            for module in "${SETUP_MODULE_IDS[@]}"; do
                if [[ "$label" == "${SETUP_MODULE_LABELS[$module]}" ]]; then
                    SELECTED_SETUP_MODULES["$module"]=true
                    matched=true
                    break
                fi
            done
            if [[ "$matched" != true ]]; then
                warning "The checklist returned an unknown section. Cancelling."
                SELECTED_SETUP_MODULES=()
                return 1
            fi
        done <<< "$selection"
        (("${#SELECTED_SETUP_MODULES[@]}")) && return 0
        warning "Select at least one available section."
    done
}

choose_run_mode() {
    local selection
    local -a options=(
        'Choose sections (Select specific setup tasks)'
        'Full setup (Go through all setup, with optional choices.)'
        'Exit'
    )
    echo "Set up your system, or choose individual sections."
    echo "Either option works on your first run or any later run."
    echo
    if can_use_checklist; then
        if ! selection=$(printf '%s\n' "${options[@]}" | gum choose \
            --selected="${options[0]}" --height=3 --cursor='> ' --show-help \
            --cursor.foreground='#004FFE' --selected.foreground='#004FFE' \
            --header.foreground='#004FFE' --header='What would you like to do?'); then
            return 1
        fi
        case "$selection" in
            "${options[0]}") RUN_MODE=selected ;;
            "${options[1]}") RUN_MODE=full ;;
            *) return 1 ;;
        esac
        return 0
    fi
    printf 'What would you like to do?\n\n'
    printf '  1. %s\n  2. %s\n  3. %s\n\n' "${options[@]}"
    echo "Enter 1–3 · Enter defaults to Choose sections · Ctrl+C exits"
    while true; do
        if ! ui_prompt selection "Choice [1]: "; then
            return 1
        fi
        case "$selection" in
            1|"") RUN_MODE=selected; return 0 ;;
            2) RUN_MODE=full; return 0 ;;
            3|q|quit|exit) return 1 ;;
            *) warning "Choose 1, 2 or 3." ;;
        esac
    done
}

choose_setup_modules() {
    local module input token index marker
    local valid
    local -a tokens=()
    SELECTED_SETUP_MODULES=()
    choose_run_mode || return 1
    if [[ "$RUN_MODE" == full ]]; then
        for module in "${SETUP_MODULE_IDS[@]}"; do
            SELECTED_SETUP_MODULES["$module"]=true
        done
        return 0
    fi

    if can_use_checklist; then
        choose_setup_checklist
        return $?
    fi

    info "Using the numbered menu (the interactive checklist needs gum and a terminal)."
    while true; do
        echo
        info "Choose the setup sections for this run. [x] marks selected sections."
        for index in "${!SECTION_MENU_IDS[@]}"; do
            module="${SECTION_MENU_IDS[$index]}"
            marker=" "
            if [[ "${SELECTED_SETUP_MODULES[$module]:-false}" == true ]]; then
                marker="x"
            fi
            printf '  [%s] %2d. %s\n' "$marker" "$((index + 1))" "$(section_menu_label "$module")"
        done
        echo "Enter numbers to toggle, for example 6 11. You can also enter all, none, run, or quit."
        if ! ui_prompt input "Selection: "; then
            return 1
        fi
        case "${input,,}" in
            run|r)
                if ((${#SELECTED_SETUP_MODULES[@]} == 0)); then
                    warning "Select at least one section, or enter quit."
                else
                    return 0
                fi
                ;;
            quit|q) return 1 ;;
            all|a)
                for module in "${SETUP_MODULE_IDS[@]}"; do
                    SELECTED_SETUP_MODULES["$module"]=true
                done
                ;;
            none|n) SELECTED_SETUP_MODULES=() ;;
            *)
                read -r -a tokens <<< "${input//,/ }"
                valid=true
                ((${#tokens[@]} > 0)) || valid=false
                for token in "${tokens[@]}"; do
                    if [[ ! "$token" =~ ^[0-9]{1,2}$ ]] ||
                       ((10#$token < 1 || 10#$token > ${#SECTION_MENU_IDS[@]})); then
                        valid=false
                        break
                    fi
                done
                if [[ "$valid" != true ]]; then
                    warning "Enter section numbers between 1 and ${#SECTION_MENU_IDS[@]}, or a menu command."
                    continue
                fi
                for token in "${tokens[@]}"; do
                    module="${SECTION_MENU_IDS[$((10#$token - 1))]}"
                    [[ -z "${SECTION_STATUS[$module]:-}" ]] || continue
                    if [[ "${SELECTED_SETUP_MODULES[$module]:-false}" == true ]]; then
                        unset 'SELECTED_SETUP_MODULES[$module]'
                    else
                        SELECTED_SETUP_MODULES["$module"]=true
                    fi
                done
                ;;
        esac
    done
}

show_selected_setup_modules() {
    local module number=0 mode_label='Choose sections'
    [[ "$RUN_MODE" != full ]] || mode_label='Full setup'
    ui_heading "Review your setup" "Nothing has started yet."
    printf '  Mode: %s\n\n' "$mode_label"
    for module in "${SETUP_MODULE_IDS[@]}"; do
        if [[ "${SELECTED_SETUP_MODULES[$module]:-false}" == true ]]; then
            number=$((number + 1))
            printf '  %2d. %s\n' "$number" "${SETUP_MODULE_LABELS[$module]}"
        fi
    done
    printf '\n'
    info "Only these sections and the tools they need will run."
    info "You will see the command output as setup runs."
    printf '\n'
}

firmware_secure_boot_enabled() {
    local variable value
    for variable in /sys/firmware/efi/efivars/SecureBoot-*; do
        [[ -r "$variable" ]] || continue
        value=$(od -An -t u1 -j 4 -N 1 "$variable" 2>/dev/null | tr -d '[:space:]')
        [[ "$value" == 1 ]] && return 0
    done
    return 1
}

ensure_command_dependencies() {
    local dependency command_name package
    local -a missing=()
    for dependency in "$@"; do
        command_name="${dependency%%:*}"
        package="${dependency#*:}"
        if ! command -v "$command_name" >/dev/null 2>&1; then
            missing+=("$package")
        fi
    done
    if ((${#missing[@]} > 0)); then
        info "Installing missing dependencies for this section: ${missing[*]}"
        poedeploy_package_install "${missing[@]}"
    fi
}

# ============================================================

# 1. ENVIRONMENT CHECKS

# ============================================================

check_arch() {

    info "Checking operating system..."

    if [[ "${POE_OS_ID:-}" != arch && ! -f /etc/arch-release ]]; then

        die "This script can only be run on Arch Linux."

    fi

    success "Arch Linux detected."

}

check_internet() {

    info "Checking internet connectivity..."

    local online=false

    if command -v ping >/dev/null 2>&1 && ping -c 1 -W 3 archlinux.org &>/dev/null; then
        online=true
    elif command -v curl >/dev/null 2>&1 && curl -fsSI --max-time 8 https://archlinux.org/ >/dev/null; then
        online=true
    elif command -v wget >/dev/null 2>&1 && wget -q --spider --timeout=8 https://archlinux.org/; then
        online=true
    fi

    if [[ "$online" != true ]]; then

        die "Internet connection is unavailable."

    fi

    success "Internet connection available."

}

wait_for_pacman_lock() {

    local lock_file="/var/lib/pacman/db.lck"
    local waited_seconds=0
    local owners owner_status process_status identity stale_identity=""

    while [[ -e "$lock_file" ]]; do
        # libalpm may close its lock descriptor during a transaction: an empty
        # fuser result alone is not evidence of a stale lock.
        if ! command -v pgrep >/dev/null 2>&1 || ! command -v fuser >/dev/null 2>&1; then
            error "Cannot safely inspect the Pacman lock. pgrep (procps-ng) and fuser (psmisc) are required."
            error "The lock has been left intact. Check running package operations before removing it manually."
            return 1
        fi
        if pgrep -x 'pacman|yay|paru|makepkg|packagekitd|pamac-daemon' >/dev/null; then
            process_status=0
        else
            process_status=$?
        fi
        if ((process_status > 1)); then
            error "Could not inspect running package managers. Leaving the Pacman lock intact."
            return 1
        fi
        if owners=$(sudo fuser "$lock_file" 2>&1); then
            process_status=0
        else
            owner_status=$?
            if [[ ! -e "$lock_file" ]]; then
                break
            fi
            if ((owner_status != 1)) || [[ -n "$owners" ]]; then
                error "Could not inspect the Pacman lock (exit code $owner_status): $owners"
                return 1
            fi
        fi

        if ((process_status == 0)); then
            stale_identity=""

            if ((waited_seconds == 0)); then
                warning "Another package operation is using the Pacman database."
                info "Waiting for it to finish. Do not close PoeDeploy..."
            elif ((waited_seconds % 30 == 0)); then
                info "Pacman is still busy. Waited ${waited_seconds} seconds..."
            fi

            sleep 5
            ((waited_seconds += 5))
            continue

        fi

        # Recheck the same lock after a grace period before treating it as stale.
        if ! identity=$(stat -c '%d:%i:%Y:%s' -- "$lock_file"); then
            [[ ! -e "$lock_file" ]] && continue
            return 1
        fi
        if [[ "$identity" != "$stale_identity" ]]; then
            stale_identity="$identity"
            sleep 2
            continue
        fi

        warning "Found a stale Pacman lock left by an interrupted package operation."
        sudo rm -f -- "$lock_file"
        success "Removed the stale Pacman database lock."

    done

    if ((waited_seconds > 0)); then
        success "The other package operation has finished."
    fi

}

update_system() {

    info "Synchronising and updating Arch Linux..."

    while true; do

        wait_for_pacman_lock

        if sudo pacman -Syu --needed --noconfirm; then
            break
        fi

        if [[ -e /var/lib/pacman/db.lck ]]; then
            warning "The Pacman database became locked before the update started. Retrying..."
            continue
        fi

        return 1

    done

    success "Arch Linux is up to date."

}

# ============================================================

# 2. YAY

# ============================================================

install_yay() {

    if command -v yay &>/dev/null; then

        success "yay is already installed."

        return

    fi

    info "yay is not installed."

    sudo pacman -S --needed --noconfirm git base-devel

    local temp_dir

    temp_dir=$(mktemp -d)

    info "Building yay from the AUR..."

    git clone https://aur.archlinux.org/yay.git "$temp_dir/yay"

    (

        cd "$temp_dir/yay"

        ui_run_interactive makepkg -si --noconfirm

    )

    rm -rf "$temp_dir"

    command -v yay &>/dev/null ||

        die "yay installation failed."

    success "yay installed."

}

# ============================================================

# 3. BASE TOOLS

# ============================================================

install_base_tools() {

    info "Checking base system/network tools..."

    sudo pacman -S --needed --noconfirm "${ARCH_BASE_PACKAGES[@]}"

    success "Base tools checked."

}

# ============================================================

# 4. HARDWARE DETECTION

# ============================================================

GPU_VENDOR="Unknown"

GPU_MODEL="Unknown"

detect_gpu() {

    info "Detecting GPU..."

    local gpu_info

    if ! command -v lspci >/dev/null 2>&1; then
        GPU_MODEL="not checked (pciutils not installed)"
        return 0
    fi

    gpu_info=$(
        lspci | grep -Ei \
            '^[[:xdigit:]]{2,4}(:[[:xdigit:]]{2})?:[[:xdigit:]]{2}\.[[:xdigit:]][[:space:]]+(VGA compatible controller|3D controller|Display controller):' ||
            true
    )

    if [[ -z "$gpu_info" ]]; then

        warning "No GPU detected."

        return

    fi

    printf '%s\n' "$gpu_info"

    GPU_MODEL=$(
        sed -E \
            -e 's/^[^[:space:]]+[[:space:]]+(VGA compatible controller|3D controller|Display controller):[[:space:]]*//' \
            -e 's/^(NVIDIA Corporation|Intel Corporation|Advanced Micro Devices, Inc\. \[AMD\/ATI\]|AMD\/ATI)[[:space:]]+//' \
            <<< "$gpu_info" |
            awk 'NF { printf "%s%s", separator, $0; separator=" + " } END { print "" }'
    )

    if grep -qi "NVIDIA" <<< "$gpu_info"; then

        GPU_VENDOR="NVIDIA"

    elif grep -qi "AMD" <<< "$gpu_info"; then

        GPU_VENDOR="AMD"

    elif grep -qi "Intel" <<< "$gpu_info"; then

        GPU_VENDOR="Intel"

    fi

    success "GPU vendor: $GPU_VENDOR"

}

# ============================================================

# 5. NVIDIA

# ============================================================

install_nvidia_driver() {

    if [[ "$GPU_VENDOR" != "NVIDIA" ]]; then

        return

    fi

    echo

    info "Checking NVIDIA driver..."

    local needs_driver=false

    if ! pacman -Q nvidia-open-dkms &>/dev/null; then

        needs_driver=true

    fi

    if ! pacman -Q nvidia-utils &>/dev/null; then

        needs_driver=true

    fi

    if [[ "$needs_driver" == true ]]; then

        info "Installing NVIDIA open DKMS driver..."

        sudo pacman -S --needed --noconfirm \
            nvidia-open-dkms \
            nvidia-utils \
            dkms

        local kernel

        for kernel in linux linux-lts linux-zen linux-hardened; do
            if pacman -Q "$kernel" &>/dev/null; then
                sudo pacman -S --needed --noconfirm "${kernel}-headers"
            fi
        done

        success "NVIDIA open DKMS driver installed."

    else

        success "NVIDIA open DKMS driver already installed."

    fi

    if command -v nvidia-smi &>/dev/null; then

        if nvidia-smi &>/dev/null; then

            success "NVIDIA driver is working."

        else

            warning "nvidia-smi exists but the driver is not currently responding."

            warning "A reboot may be required."

        fi

    fi

}

# ============================================================

# 6. BOOTLOADER

# ============================================================

BOOTLOADER="Unknown"

UKI_ENABLED=false

UKI_BOOTED=false

UKI_STATUS="not configured"

UKI_BOOT_ROOT=""

UKI_SPLASH_PATH=""

UKI_CMDLINE_WRITE_ATTEMPTED=false

detect_bootloader() {

    info "Detecting bootloader..."

    BOOTLOADER="Unknown"

    if command -v bootctl &>/dev/null; then

        local loader_path

        # The full status report also inspects boot entries and UKIs. It is not
        # needed to identify the loader and can fail independently of booting.
        if loader_path=$(run_boot_verification_check "Locating the active bootloader" bootctl --print-loader-path) &&
           [[ "$loader_path" == /* ]]; then

            if is_systemd_boot_binary "$loader_path"; then
                BOOTLOADER="systemd-boot"
            elif [[ "${loader_path##*/}" =~ ^grub(x64|ia32|aa64)?\.efi$ ]]; then
                BOOTLOADER="GRUB"
            elif [[ "${loader_path##*/}" =~ ^shim(x64|ia32|aa64)?\.efi$ ]]; then
                if [[ -f /boot/grub/grub.cfg || -f /etc/default/grub ]]; then
                    BOOTLOADER="GRUB"
                else
                    BOOTLOADER="shim"
                fi
            fi

        fi

    fi

    if [[ "$BOOTLOADER" == "Unknown" ]]; then

        if find /boot/EFI -type f \( \
            -iname 'systemd-bootx64.efi' -o \
            -iname 'systemd-bootia32.efi' -o \
            -iname 'systemd-bootaa64.efi' \
        \) -print -quit 2>/dev/null | grep -q .; then

            BOOTLOADER="systemd-boot"

        fi

    fi

    if [[ "$BOOTLOADER" == "Unknown" ]]; then

        if [[ -f /boot/grub/grub.cfg ]] ||

           [[ -f /etc/default/grub ]]; then

            BOOTLOADER="GRUB"

        fi

    fi

    if [[ "$BOOTLOADER" == "Unknown" ]]; then

        warning "Could not automatically identify the bootloader."

    else

        success "Bootloader: $BOOTLOADER"

    fi

}

install_uki_black_splash() {

    local destination_dir="/usr/share/poedeploy/uki"
    local destination="${destination_dir}/poedeploy-black.bmp"
    local local_splash="${SCRIPT_DIR}/assets/uki/poedeploy-black.bmp"
    local temp_dir downloaded_splash

    if [[ -f "$destination" ]]; then
        UKI_SPLASH_PATH="$destination"
        return 0
    fi

    temp_dir=$(mktemp -d -t poedeploy-uki-XXXXXX)
    downloaded_splash="${temp_dir}/poedeploy-black.bmp"

    if [[ -f "$local_splash" ]]; then
        cp "$local_splash" "$downloaded_splash"
    elif ! curl -fL --silent --show-error \
        --output "$downloaded_splash" \
        "$UKI_BLACK_SPLASH_URL"; then
        rm -rf "$temp_dir"
        warning "The plain black UKI splash could not be obtained."
        return 1
    fi

    if [[ "$(head -c 2 "$downloaded_splash" 2>/dev/null)" != "BM" ]]; then
        rm -rf "$temp_dir"
        warning "The UKI splash asset is not a valid BMP file."
        return 1
    fi

    if ! sudo install -Dm644 "$downloaded_splash" "$destination"; then
        rm -rf "$temp_dir"
        warning "The plain black UKI splash could not be installed."
        return 1
    fi

    rm -rf "$temp_dir"
    UKI_SPLASH_PATH="$destination"

    success "Plain black UKI splash installed."
}

detect_uki() {

    UKI_ENABLED=false
    UKI_BOOTED=false
    UKI_STATUS="not configured"
    UKI_SPLASH_PATH=""

    local preset line value

    for preset in /etc/mkinitcpio.d/*.preset; do
        [[ -f "$preset" ]] || continue

        while IFS= read -r line; do
            [[ "$line" =~ ^[[:space:]]*[[:alnum:]_]+_uki[[:space:]]*= ]] || continue

            value="${line#*=}"
            value="${value%%#*}"
            value="${value#"${value%%[![:space:]]*}"}"
            value="${value%"${value##*[![:space:]]}"}"
            value="${value#\"}"
            value="${value%\"}"
            value="${value#\'}"
            value="${value%\'}"

            if [[ "$value" == /* ]]; then
                UKI_ENABLED=true
                break 2
            fi
        done < "$preset"
    done

    if [[ "$UKI_ENABLED" != true ]]; then
        info "Unified kernel images (UKIs): not detected"
        return 0
    fi

    if command -v bootctl >/dev/null 2>&1; then
        local stub_path

        stub_path=$(bootctl --print-stub-path 2>/dev/null || true)

        if [[ -n "$stub_path" && "$stub_path" == /* ]]; then
            UKI_BOOTED=true
        fi
    fi

    if [[ "$UKI_BOOTED" != true ]] &&
       compgen -G '/sys/firmware/efi/efivars/StubInfo-*' >/dev/null; then
        UKI_BOOTED=true
    fi

    if [[ "$UKI_BOOTED" == true ]]; then
        UKI_STATUS="configured and current boot verified"
        success "Unified kernel image is configured and in use for the current boot."
    else
        UKI_STATUS="configured, reboot test pending"
        success "Unified kernel image configuration detected."
        info "The current boot has not been verified as a UKI boot."
    fi

}

get_uki_boot_root() {
    UKI_BOOT_ROOT=""

    if command -v bootctl >/dev/null 2>&1; then
        UKI_BOOT_ROOT=$(bootctl -x 2>/dev/null || true)

        if [[ -z "$UKI_BOOT_ROOT" ]]; then
            UKI_BOOT_ROOT=$(bootctl -p 2>/dev/null || true)
        fi
    fi

    [[ "$UKI_BOOT_ROOT" == /* ]] || return 1
    [[ -d "$UKI_BOOT_ROOT" ]] || return 1
}

get_mkinitcpio_preset_names() {
    local preset="$1"
    local declaration name
    local -a names=()

    declaration=$(sed -nE \
        's/^[[:space:]]*PRESETS[[:space:]]*=[[:space:]]*\((.*)\)[[:space:]]*$/\1/p' \
        "$preset" | head -n 1)

    declaration="${declaration//\'/}"
    declaration="${declaration//\"/}"
    read -r -a names <<< "$declaration"

    for name in "${names[@]}"; do
        if [[ "$name" =~ ^[[:alpha:]_][[:alnum:]_]*$ ]]; then
            printf '%s\n' "$name"
        fi
    done
}

prepare_uki_kernel_cmdline() {
    UKI_CMDLINE_WRITE_ATTEMPTED=false

    local source_file=""
    local source_cmdline=""
    local normalized_source candidate argument
    local -a arguments=()
    local -a filtered_arguments=()

    if [[ -s /etc/kernel/cmdline ]]; then
        source_file="/etc/kernel/cmdline"
    elif [[ -s /usr/lib/kernel/cmdline ]]; then
        source_file="/usr/lib/kernel/cmdline"
    elif [[ -r /proc/cmdline ]]; then
        source_file="/proc/cmdline"
    else
        warning "No safe source for the UKI kernel command line was found."
        return 1
    fi

    source_cmdline=$(<"$source_file")
    read -r -a arguments <<< "$source_cmdline"
    normalized_source="${arguments[*]}"

    for argument in "${arguments[@]}"; do
        case "$argument" in
            BOOT_IMAGE=*|initrd=*)
                ;;
            *)
                filtered_arguments+=("$argument")
                ;;
        esac
    done

    for argument in quiet splash bgrt_disable; do
        if ! printf '%s\n' "${filtered_arguments[@]}" | grep -Fxq "$argument"; then
            filtered_arguments+=("$argument")
        fi
    done

    candidate="${filtered_arguments[*]}"

    if [[ -z "$candidate" ]]; then
        warning "The generated UKI kernel command line is empty."
        return 1
    fi

    if [[ "$source_file" == "/etc/kernel/cmdline" &&
          "$candidate" == "$normalized_source" ]]; then
        success "Keeping the existing persistent kernel command line."
        return 0
    fi

    echo
    info "The following persistent UKI kernel command line was derived from $source_file:"
    echo
    printf '  %s\n' "$candidate"
    echo
    info "Plymouth requires 'quiet splash'. The 'bgrt_disable' option hides the firmware or default Arch logo."
    info "Root and filesystem settings will be kept. Old BOOT_IMAGE and initrd references are not needed in the UKI."
    info "Updating /etc/kernel/cmdline. sudo may request your password."

    if [[ -e /etc/kernel/cmdline ]] && ! sudo test -e /etc/kernel/cmdline.poedeploy.bak; then
        if ! sudo cp -n /etc/kernel/cmdline /etc/kernel/cmdline.poedeploy.bak; then
            warning "Could not preserve the kernel command line backup. The file was left unchanged."
            return 1
        fi
    fi

    UKI_CMDLINE_WRITE_ATTEMPTED=true

    if ! printf '%s\n' "$candidate" | sudo tee /etc/kernel/cmdline >/dev/null ||
       ! sudo chmod 644 /etc/kernel/cmdline; then
        warning "The persistent kernel command line could not be written."
        return 1
    fi

    success "Persistent UKI kernel command line configured."
}

restore_failed_uki_setup() {
    local backup_dir="$1"
    local cmdline_existed="$2"
    shift 2

    local preset backup

    for preset in "$@"; do
        backup="${backup_dir}/$(basename "$preset")"

        if [[ -f "$backup" ]]; then
            if ! sudo cp "$backup" "$preset"; then
                warning "Could not restore $preset from the temporary backup."
            fi
        fi
    done

    if [[ "$cmdline_existed" == true ]]; then
        if ! sudo cp "${backup_dir}/kernel-cmdline" /etc/kernel/cmdline; then
            warning "Could not restore /etc/kernel/cmdline from the temporary backup."
        fi
    else
        if ! sudo rm -f /etc/kernel/cmdline; then
            warning "Could not remove the kernel command line created by the failed setup."
        fi
    fi

    warning "The mkinitcpio presets and kernel command line were restored."
}

remove_failed_uki_files() {
    local uki_path

    for uki_path in "$@"; do
        [[ "$uki_path" == */EFI/Linux/poedeploy-*.efi ]] || continue

        if [[ -e "$uki_path" ]] && ! sudo rm -f "$uki_path"; then
            warning "Could not remove the incomplete UKI: $uki_path"
        fi
    done
}

setup_uki() {
    ui_heading "Unified kernel images (UKI)"

    if [[ "$UKI_ENABLED" == true ]]; then
        if [[ "$UKI_BOOTED" == true ]]; then
            success "UKI setup is already configured and verified for the current boot."
            UKI_ACTION="already configured and verified"
        else
            info "UKI setup already exists, but this boot has not verified it yet."
            info "Select the UKI entry from the systemd-boot menu on the next reboot."
            UKI_ACTION="configured, reboot test pending"
        fi

        return 0
    fi

    local answer
    ui_prompt answer "Create UKIs alongside the existing boot images? [y/N]: " || { UKI_ACTION="cancelled"; return 0; }

    if [[ ! "$answer" =~ ^[Yy]$ ]]; then
        info "UKI setup skipped."
        UKI_ACTION="skipped"
        return 0
    fi

    if [[ ! -d /sys/firmware/efi ]]; then
        warning "The system was not booted in UEFI mode. UKI setup is unavailable."
        UKI_ACTION="not available (non-UEFI boot)"
        return 0
    fi

    if [[ "$BOOTLOADER" != "systemd-boot" ]]; then
        warning "Automated UKI setup currently supports systemd-boot only."
        UKI_ACTION="not available for $BOOTLOADER"
        return 0
    fi

    if ! get_uki_boot_root; then
        warning "The systemd-boot boot partition could not be located safely."
        UKI_ACTION="boot partition not found"
        return 0
    fi

    if ! sudo test -w "$UKI_BOOT_ROOT"; then
        warning "The boot partition is not writable: $UKI_BOOT_ROOT"
        UKI_ACTION="boot partition not writable"
        return 0
    fi

    local -a preset_files=(/etc/mkinitcpio.d/*.preset)

    if [[ ! -e "${preset_files[0]}" ]]; then
        warning "No mkinitcpio preset files were found."
        UKI_ACTION="no mkinitcpio presets"
        return 0
    fi

    info "Boot partition: $UKI_BOOT_ROOT"
    info "Traditional initramfs images and loader entries will be preserved."

    if ! install_uki_black_splash; then
        warning "UKI setup stopped because the persistent splash could not be installed."
        UKI_ACTION="splash installation failed"
        return 0
    fi

    local backup_dir
    local cmdline_existed=false
    local cmdline_backup=""
    local preset kernel_name selected_preset name uki_path
    local configured_count=0
    local -a preset_names=()
    local -a modified_presets=()
    local -a created_uki_paths=()

    backup_dir=$(mktemp -d -t poedeploy-uki-config-XXXXXX)

    if [[ -e /etc/kernel/cmdline ]]; then
        cmdline_existed=true
        cmdline_backup="${backup_dir}/kernel-cmdline"

        if ! sudo cp /etc/kernel/cmdline "$cmdline_backup" ||
           ! sudo chown "$(id -u):$(id -g)" "$cmdline_backup"; then
            warning "The existing kernel command line could not be backed up."
            rm -rf "$backup_dir"
            UKI_ACTION="backup failed"
            return 0
        fi
    fi

    if ! prepare_uki_kernel_cmdline; then
        if [[ "$UKI_CMDLINE_WRITE_ATTEMPTED" == true ]]; then
            restore_failed_uki_setup "$backup_dir" "$cmdline_existed"
        fi

        rm -rf "$backup_dir"
        UKI_ACTION="cancelled before configuration"
        return 0
    fi

    if [[ "$(sudo realpath -m -- "${UKI_BOOT_ROOT}/EFI/Linux")" != "${UKI_BOOT_ROOT}/EFI/Linux" ]] ||
       ! sudo mkdir -p "${UKI_BOOT_ROOT}/EFI/Linux"; then
        restore_failed_uki_setup "$backup_dir" "$cmdline_existed"
        rm -rf "$backup_dir"
        UKI_ACTION="could not create EFI/Linux"
        return 0
    fi

    for preset in "${preset_files[@]}"; do
        [[ -f "$preset" ]] || continue

        mapfile -t preset_names < <(get_mkinitcpio_preset_names "$preset")
        selected_preset=""

        for name in "${preset_names[@]}"; do
            if [[ "$name" == "default" ]]; then
                selected_preset="$name"
                break
            fi

            if [[ -z "$selected_preset" && "$name" != "fallback" ]]; then
                selected_preset="$name"
            fi
        done

        if [[ -z "$selected_preset" ]]; then
            warning "No normal build preset was found in $preset. Skipping it."
            continue
        fi

        if grep -Eq "^[[:space:]]*${selected_preset}_uki[[:space:]]*=" "$preset"; then
            info "A UKI path already exists for $(basename "$preset"). Keeping it."
            continue
        fi

        kernel_name="$(basename "$preset" .preset)"
        kernel_name="${kernel_name//[^[:alnum:]._-]/-}"
        uki_path="${UKI_BOOT_ROOT}/EFI/Linux/poedeploy-${kernel_name}.efi"

        if sudo test -e "$uki_path" || sudo test -L "$uki_path"; then
            warning "A file already exists at the planned UKI path. Keeping it: $uki_path"
            continue
        fi

        if ! sudo cp "$preset" "${backup_dir}/$(basename "$preset")" ||
           ! sudo chown "$(id -u):$(id -g)" "${backup_dir}/$(basename "$preset")" ||
           ! sudo cp -n "$preset" "${preset}.poedeploy.bak"; then
            warning "Could not safely back up $preset. Restoring earlier changes..."
            restore_failed_uki_setup "$backup_dir" "$cmdline_existed" "${modified_presets[@]}"
            rm -rf "$backup_dir"
            UKI_ACTION="preset backup failed"
            return 0
        fi

        modified_presets+=("$preset")

        if ! {
            printf '\n# PoeDeploy UKI configuration\n'
            printf '%s_uki="%s"\n' "$selected_preset" "$uki_path"
        } | sudo tee -a "$preset" >/dev/null; then
            warning "Could not update $preset. Restoring the previous configuration..."
            restore_failed_uki_setup "$backup_dir" "$cmdline_existed" "${modified_presets[@]}"
            rm -rf "$backup_dir"
            UKI_ACTION="preset update failed"
            return 0
        fi

        created_uki_paths+=("$uki_path")
        ((configured_count += 1))
    done

    if (( configured_count == 0 )); then
        restore_failed_uki_setup "$backup_dir" "$cmdline_existed" "${modified_presets[@]}"
        rm -rf "$backup_dir"
        warning "No mkinitcpio preset could be configured for UKI generation."
        UKI_ACTION="no compatible presets"
        return 0
    fi

    UKI_ENABLED=true

    if ! configure_uki_splash; then
        warning "The UKI splash configuration failed. Restoring the previous configuration..."
        restore_failed_uki_setup "$backup_dir" "$cmdline_existed" "${modified_presets[@]}"
        rm -rf "$backup_dir"
        detect_uki
        UKI_ACTION="splash configuration failed, configuration restored"
        return 0
    fi

    info "Building the new UKIs while keeping the existing boot images..."

    if ! sudo mkinitcpio -P; then
        warning "UKI generation failed. Restoring the previous configuration..."
        remove_failed_uki_files "${created_uki_paths[@]}"
        restore_failed_uki_setup "$backup_dir" "$cmdline_existed" "${modified_presets[@]}"
        sudo mkinitcpio -P || warning "The recovery initramfs rebuild also reported a failure."
        rm -rf "$backup_dir"
        detect_uki
        UKI_ACTION="build failed, configuration restored"
        return 0
    fi

    local verification_failed=false

    for uki_path in "${created_uki_paths[@]}"; do
        if [[ ! -s "$uki_path" ]] ||
           [[ "$(sudo head -c 2 "$uki_path" 2>/dev/null)" != "MZ" ]]; then
            warning "Generated UKI could not be verified: $uki_path"
            verification_failed=true
        else
            success "Generated UKI verified: $uki_path"
        fi
    done

    if [[ "$verification_failed" != true ]] && ! verify_uki_plymouth_setup; then
        verification_failed=true
    fi

    if [[ "$verification_failed" != true ]] && ! verify_secure_boot_after_uki_rebuild; then
        verification_failed=true
    fi

    if [[ "$verification_failed" == true ]]; then
        warning "UKI verification failed. Restoring the previous configuration..."
        remove_failed_uki_files "${created_uki_paths[@]}"
        restore_failed_uki_setup "$backup_dir" "$cmdline_existed" "${modified_presets[@]}"
        sudo mkinitcpio -P || warning "The recovery initramfs rebuild also reported a failure."
        rm -rf "$backup_dir"
        detect_uki
        UKI_ACTION="verification failed, configuration restored"
        return 0
    fi

    if sudo install -d -m 755 /var/lib/poedeploy && {
        printf 'created_at=%s\n' "$(date --iso-8601=seconds)"
        printf 'boot_root=%s\n' "$UKI_BOOT_ROOT"

        for uki_path in "${created_uki_paths[@]}"; do
            printf 'uki=%s\n' "$uki_path"
        done
    } | sudo tee /var/lib/poedeploy/uki-pending >/dev/null; then
        success "Recorded the pending UKI reboot test."
    else
        warning "The UKIs were created, but the reboot-test marker could not be written."
    fi

    rm -rf "$backup_dir"
    detect_uki
    UKI_ACTION="created, reboot test pending"

    echo
    success "UKI setup completed without removing the traditional boot images."
    warning "Reboot and select the new UKI entry from the systemd-boot menu."
    warning "Secure Boot will remain unavailable until PoeDeploy verifies that UKI boot."
}

# ============================================================

# 7. NETWORKMANAGER

# ============================================================

check_networkmanager() {

    info "Checking NetworkManager..."

    if ! pacman -Q networkmanager &>/dev/null; then

        info "NetworkManager is not installed."

        sudo pacman -S --needed --noconfirm networkmanager

    fi

    if ! systemctl is-enabled NetworkManager &>/dev/null; then

        sudo systemctl enable NetworkManager

    fi

    if [[ "$POEDEPLOY_IN_CHROOT" != true ]] && ! systemctl is-active NetworkManager &>/dev/null; then

        sudo systemctl start NetworkManager

    fi

    success "NetworkManager is installed and enabled."

}

# ============================================================

# 8. FILESYSTEM

# ============================================================

ROOT_FILESYSTEM="Unknown"

detect_filesystem() {

    info "Detecting root filesystem..."

    ROOT_FILESYSTEM=$(findmnt -n -o FSTYPE /)

    success "Root filesystem: $ROOT_FILESYSTEM"

}

# ============================================================

# 9. PLYMOUTH

# ============================================================

install_plymouth() {

    echo

    info "Checking Plymouth..."

    if poedeploy_package_installed plymouth; then

        success "Plymouth is already installed."

    else

        info "Installing Plymouth..."

        sudo pacman -S --needed --noconfirm plymouth

        success "Plymouth installed."

    fi

}

configure_mkinitcpio_plymouth() {

    local config="/etc/mkinitcpio.conf"

    info "Checking mkinitcpio Plymouth hook..."

    local hooks_line

    hooks_line=$(grep '^HOOKS=' "$config" | head -n 1)

    [[ -n "$hooks_line" ]] ||

        die "Could not find HOOKS in $config."

    local hooks_content="${hooks_line#HOOKS=(}"

    hooks_content="${hooks_content%)}"

    read -r -a hooks <<< "$hooks_content"

    local new_hooks_line
    new_hooks_line="HOOKS=($(order_mkinitcpio_plymouth_hook "${hooks[@]}"))"

    if [[ "$new_hooks_line" == "$hooks_line" ]]; then
        success "Plymouth hook is correctly ordered."
        return 0
    fi

    info "Configuring the Plymouth hook after the active init hook..."

    sudo cp "$config" "${config}.bak"

    sudo sed -i \
        "s|^HOOKS=.*|$new_hooks_line|" \
        "$config"

    success "Plymouth hook added to mkinitcpio."

}

order_mkinitcpio_plymouth_hook() {
    local hook anchor="" inserted=false
    local -a source_hooks=("$@")
    local -a ordered_hooks=()

    if printf '%s\n' "${source_hooks[@]}" | grep -Fxq systemd; then
        anchor=systemd
    elif printf '%s\n' "${source_hooks[@]}" | grep -Fxq udev; then
        anchor=udev
    fi

    for hook in "${source_hooks[@]}"; do
        [[ "$hook" == plymouth ]] && continue
        ordered_hooks+=("$hook")
        if [[ "$hook" == "$anchor" ]]; then
            ordered_hooks+=(plymouth)
            inserted=true
        fi
    done
    if [[ "$inserted" != true ]]; then
        ordered_hooks=(plymouth "${ordered_hooks[@]}")
    fi
    printf '%s ' "${ordered_hooks[@]}"
}

configure_systemd_boot_plymouth() {

    local changed=false

    for entry in /boot/loader/entries/*.conf; do

        [[ -f "$entry" ]] || continue

        if grep -q '^options ' "$entry"; then

            if ! grep -qE '^options .*(^| )quiet( |$)' "$entry"; then

                sudo sed -i '/^options / s/$/ quiet/' "$entry"

                changed=true

            fi

            if ! grep -qE '^options .*(^| )splash( |$)' "$entry"; then

                sudo sed -i '/^options / s/$/ splash/' "$entry"

                changed=true

            fi

        fi

    done

    if [[ "$changed" == true ]]; then

        success "systemd-boot splash parameters configured."

    else

        success "systemd-boot splash parameters already configured."

    fi

}

configure_grub_plymouth() {

    local config="/etc/default/grub"

    local changed=false

    if [[ ! -f "$config" ]]; then

        warning "GRUB configuration file not found."

        return

    fi

    local params

    params=$(grep '^GRUB_CMDLINE_LINUX_DEFAULT=' "$config" || true)

    if [[ -z "$params" ]]; then

        warning "GRUB_CMDLINE_LINUX_DEFAULT not found."

        return

    fi

    if ! echo "$params" | grep -qw quiet; then

        sudo sed -i \
            's/^GRUB_CMDLINE_LINUX_DEFAULT="/GRUB_CMDLINE_LINUX_DEFAULT="quiet /' \
            "$config"

        changed=true

    fi

    if ! grep '^GRUB_CMDLINE_LINUX_DEFAULT=' "$config" |

        grep -qw splash; then

        sudo sed -i \
            's/^GRUB_CMDLINE_LINUX_DEFAULT="/GRUB_CMDLINE_LINUX_DEFAULT="splash /' \
            "$config"

        changed=true

    fi

    if [[ "$changed" == true ]]; then

        sudo grub-mkconfig -o /boot/grub/grub.cfg

        success "GRUB splash parameters configured."

    else

        success "GRUB splash parameters already configured."

    fi

}

configure_bootloader_plymouth() {

    case "$BOOTLOADER" in

        systemd-boot)

            configure_systemd_boot_plymouth

            ;;

        GRUB)

            configure_grub_plymouth

            ;;

        *)

            warning "Unknown bootloader. Kernel parameters were not modified."

            ;;

    esac

}

get_remote_plymouth_themes() {

    {
        local archive theme_name

        while IFS= read -r archive; do
            theme_name=$(basename "$(dirname "$(dirname "$archive")")")

            if [[ "$(basename "$archive")" == "${theme_name}.zip" ]]; then
                printf '%s\n' "$theme_name"
            fi
        done < <(
            find "${SCRIPT_DIR}/themes" -mindepth 3 -maxdepth 3 \
                -type f -path '*/plymouth/*.zip' -print 2>/dev/null || true
        )

        curl -fsSL "$GITHUB_THEMES_API" 2>/dev/null |
            jq -r '.tree[]?.path' 2>/dev/null |
            awk -F/ '
                $1 == "themes" && $3 == "plymouth" && $4 == $2 ".zip" {
                    print $2
                }
            ' || true
    } | sort -u
}

plymouth_theme_display_name() {
    local theme_name="$1"
    printf '%s\n' "${POEDEPLOY_PLYMOUTH_THEME_LABELS[$theme_name]:-$theme_name}"
}

install_remote_plymouth_theme() {

    local theme_name="$1"
    local theme_url="${GITHUB_RAW_BASE}/themes/${theme_name}/plymouth/${theme_name}.zip"
    local local_archive="${SCRIPT_DIR}/themes/${theme_name}/plymouth/${theme_name}.zip"
    local theme_dir="/usr/share/plymouth/themes/${theme_name}"
    local temp_dir archive extracted_dir plymouth_file

    if [[ ! "$theme_name" =~ ^[[:alnum:]_.-]+$ ]]; then
        warning "Invalid repository theme name: $theme_name"
        return 1
    fi

    temp_dir=$(mktemp -d -t poedeploy-theme-XXXXXX)
    archive="${temp_dir}/${theme_name}.zip"
    extracted_dir="${temp_dir}/extracted"
    mkdir -p "$extracted_dir"

    if [[ -f "$local_archive" ]]; then
        cp "$local_archive" "$archive"
    elif ! curl -fL --silent --show-error --output "$archive" "$theme_url"; then
        rm -rf "$temp_dir"
        return 1
    fi

    if ! unzip -t "$archive" >/dev/null 2>&1 ||
       ! unzip -q "$archive" -d "$extracted_dir"; then
        rm -rf "$temp_dir"
        return 1
    fi

    plymouth_file=$(
        find "$extracted_dir" -type f -name "${theme_name}.plymouth" \
            -print -quit 2>/dev/null
    )

    if [[ -z "$plymouth_file" ]]; then
        rm -rf "$temp_dir"
        return 1
    fi

    sudo mkdir -p "$theme_dir"
    sudo cp -rf "$(dirname "$plymouth_file")/." "$theme_dir/"
    rm -rf "$temp_dir"

    if [[ ! -f "${theme_dir}/${theme_name}.plymouth" ]] ||
       ! plymouth_theme_is_available "$theme_name"; then
        warning "Plymouth did not recognise the installed PoeDeploy theme '$theme_name'."
        return 1
    fi

    success "PoeDeploy Plymouth theme '$(plymouth_theme_display_name "$theme_name")' installed."
}

configure_uki_splash() {

    if [[ "$UKI_ENABLED" != true ]]; then
        return 0
    fi

    if [[ -z "$UKI_SPLASH_PATH" || ! -f "$UKI_SPLASH_PATH" ]]; then
        warning "UKI detected, but no compatible BMP splash is available."
        return 0
    fi

    local preset name
    local -a preset_names=()
    local configured=false

    for preset in /etc/mkinitcpio.d/*.preset; do
        [[ -f "$preset" ]] || continue
        if ! sudo cp -n "$preset" "${preset}.poedeploy.bak"; then
            warning "Could not back up $preset before configuring the UKI splash."
            return 1
        fi

        mapfile -t preset_names < <(get_mkinitcpio_preset_names "$preset")
        for name in "${preset_names[@]}"; do
            grep -Eq "^[[:space:]]*${name}_uki[[:space:]]*=" "$preset" || continue
            if ! set_mkinitcpio_preset_splash "$preset" "$name" "$UKI_SPLASH_PATH"; then
                warning "Could not update UKI splash options in $preset."
                return 1
            fi
            configured=true
        done
    done

    if [[ "$configured" == true ]]; then
        success "UKI splash configured: $UKI_SPLASH_PATH"
    fi
}

set_mkinitcpio_preset_splash() {
    local preset="$1" name="$2" splash="$3"
    local line value token skip_next=false
    local -a options=()
    local -a current_options=()
    local native_splash=false
    if grep -Eq "^[[:space:]]*(ALL|${name})_splash[[:space:]]*=" "$preset"; then
        native_splash=true
    fi

    line=$(grep -E "^[[:space:]]*${name}_options[[:space:]]*=" "$preset" | tail -n 1 || true)
    if [[ -n "$line" ]]; then
        value="${line#*=}"
        value="${value#"${value%%[![:space:]]*}"}"
        value="${value%"${value##*[![:space:]]}"}"
        if [[ "$value" == \(* ]]; then
            warning "Array-style options in $preset require manual splash configuration. The preset was left unchanged."
            return 1
        fi
        value="${value#\"}"
        value="${value%\"}"
        value="${value#\'}"
        value="${value%\'}"
        read -r -a current_options <<< "$value"
        for token in "${current_options[@]}"; do
            if [[ "$skip_next" == true ]]; then
                skip_next=false
                continue
            fi
            case "$token" in
                --splash) skip_next=true ;;
                --splash=*) ;;
                *) options+=("$token") ;;
            esac
        done
    fi
    if [[ "$native_splash" != true ]]; then
        options+=(--splash "$splash")
    fi

    local replacement="${name}_options=\"${options[*]}\""
    local staged
    staged=$(mktemp -t poedeploy-preset-XXXXXX)
    if ! awk -v variable="${name}_options" -v replacement="$replacement" \
        -v native="$native_splash" -v splash_variable="${name}_splash" \
        -v splash_replacement="${name}_splash=\"${splash}\"" '
        BEGIN { replaced = 0 }
        $0 ~ "^[[:space:]]*" variable "[[:space:]]*=" {
            if (!replaced) print replacement
            replaced = 1
            next
        }
        native == "true" && $0 ~ "^[[:space:]]*" splash_variable "[[:space:]]*=" {
            if (!splash_replaced) print splash_replacement
            splash_replaced = 1
            next
        }
        { print }
        END {
            if (!replaced) print replacement
            if (native == "true" && !splash_replaced) print splash_replacement
        }
    ' "$preset" > "$staged" || ! sudo cp "$staged" "$preset"; then
        rm -f "$staged"
        return 1
    fi
    rm -f "$staged"
}

get_configured_uki_paths() {
    local preset name line value
    local -a preset_names=()

    for preset in /etc/mkinitcpio.d/*.preset; do
        [[ -f "$preset" ]] || continue

        mapfile -t preset_names < <(get_mkinitcpio_preset_names "$preset")
        for name in "${preset_names[@]}"; do
            line=$(grep -E "^[[:space:]]*${name}_uki[[:space:]]*=" "$preset" | tail -n 1 || true)
            [[ -n "$line" ]] || continue
            value="${line#*=}"
            value="${value%%#*}"
            value="${value#"${value%%[![:space:]]*}"}"
            value="${value%"${value##*[![:space:]]}"}"
            value="${value#\"}"
            value="${value%\"}"
            value="${value#\'}"
            value="${value%\'}"
            [[ "$value" == /* ]] && printf '%s\n' "$value"
        done
    done
}

stage_uki_for_verification() {
    local source="$1" destination="$2"

    sudo install \
        -m 600 \
        -o "$(id -u)" \
        -g "$(id -g)" \
        -- "$source" "$destination"
}

extract_uki_section() {
    local uki="$1" section="$2" destination="$3"
    # objcopy needs a regular output file for PE images, even for --dump-section.
    # /dev/null can report "file truncated" after successfully dumping a section.
    local result=0
    if ! objcopy --dump-section "${section}=${destination}" "$uki" "${destination}.efi" ||
       [[ ! -s "$destination" ]]; then
        result=1
    fi
    rm -f -- "${destination}.efi"
    return "$result"
}

uki_contains_plymouth_theme() {
    local uki="$1" theme="$2"

    # Do not use grep -q here. With pipefail enabled, an early grep exit can
    # give lsinitcpio SIGPIPE and incorrectly turn a successful match into 141.
    lsinitcpio "$uki" 2>/dev/null |
        grep -Fx "usr/share/plymouth/themes/${theme}/${theme}.plymouth" >/dev/null
}

plymouth_theme_is_available() {
    local theme="$1"

    # Consume the complete list so plymouth-set-default-theme cannot be marked
    # as failed by SIGPIPE after grep finds an early match.
    plymouth-set-default-theme -l 2>/dev/null |
        grep -Fx "$theme" >/dev/null
}

is_systemd_boot_binary() {
    local path="$1"
    sudo test -f "$path" || return 1
    [[ "$(sudo head -c 2 -- "$path")" == MZ ]] || return 1
    # systemd embeds this LoaderInfo marker to identify its own EFI binaries.
    # This identifies the product, NOT its signature. sbctl verifies that later.
    LC_ALL=C sudo grep -aE -- \
        '#### LoaderInfo: systemd-boot [^#[:cntrl:]]{1,256} ####' "$path" >/dev/null
}

run_boot_verification_check() {
    local label="$1" status
    shift
    info "$label (timeout: 30 seconds)" >&2
    if sudo timeout --kill-after=5s 30s "$@"; then
        return 0
    else
        status=$?
    fi
    case "$status" in
        124|137)
            warning "$label timed out or was killed (exit $status). Verification is incomplete." >&2
            warning "Do not repeat the installer if kernel faults happen again. Inspect the kernel journal." >&2
            ;;
        *) warning "$label failed (exit $status)." >&2 ;;
    esac
    return "$status"
}

get_present_fallback_boot_paths() {
    local esp="${1:-}" architecture path
    if [[ -z "$esp" ]]; then
        esp=$(run_boot_verification_check "Locating the EFI partition" bootctl --print-esp-path) || return 1
    fi
    [[ "$esp" == /* ]] || return 1
    esp=$(realpath -ms -- "$esp") || return 1
    for architecture in X64 IA32 AA64; do
        path="${esp%/}/EFI/BOOT/BOOT${architecture}.EFI"
        if sudo test -f "$path"; then printf '%s\n' "$path"; fi
    done
    return 0
}

get_systemd_boot_files() {
    local esp="${1:-}" current="${2:-}" path architecture
    local -a paths=()
    if [[ -z "$esp" ]] && ! esp=$(run_boot_verification_check "Locating the EFI partition" bootctl --print-esp-path); then
        warning "Could not read the ESP path (bootctl --print-esp-path)." >&2
        return 1
    fi
    if [[ -z "$current" ]] && ! current=$(run_boot_verification_check "Locating the active bootloader" bootctl --print-loader-path); then
        warning "Could not read the active loader path (bootctl --print-loader-path)." >&2
        return 1
    fi
    if [[ "$esp" != /* || "$current" != /* ]]; then
        warning "bootctl returned an invalid ESP or active loader path." >&2
        return 1
    fi
    esp=$(realpath -ms -- "$esp") || return 1
    current=$(realpath -ms -- "$current") || return 1

    if [[ "$current" != "${esp%/}"/EFI/* ]] || ! is_systemd_boot_binary "$current"; then
        warning "Could not identify the current systemd-boot binary on the ESP." >&2
        return 1
    fi
    paths+=("$current")
    # Inspect only the small loader binaries, never the full bootctl status
    # report. A filename alone must not authorize signing a shim/GRUB fallback.
    for architecture in x64 ia32 aa64; do
        for path in "${esp%/}/EFI/systemd/systemd-boot${architecture}.efi" \
                    "${esp%/}/EFI/BOOT/BOOT${architecture^^}.EFI"; do
            [[ "$path" != "$current" ]] || continue
            if is_systemd_boot_binary "$path"; then
                paths+=("$path")
            fi
        done
    done
    printf '%s\n' "${paths[@]}" | sort -u
}

read_sbctl_signature_report() {
    local report file entry combined='[]'
    local -A seen=()
    if (( $# == 0 )); then
        warning "Refusing an untargeted Secure Boot signature scan." >&2
        return 1
    fi
    for file in "$@"; do
        [[ "$file" == /* ]] || return 1
        file=$(realpath -ms -- "$file") || return 1
        [[ "${seen[$file]:-false}" != true ]] || continue
        seen["$file"]=true
        report=$(run_boot_verification_check "Checking signature: $file" \
            sbctl --json verify "$file") || return 1
        # A zero command exit is not proof of a signature. Require an explicit,
        # well-formed result for this file. Never accept a partial or other report.
        if ! entry=$(jq -ce --arg path "$file" '
            if type != "array" then error("expected array") else . end |
            map(.file_name |= gsub("/+"; "/")) |
            map(select(.file_name == $path)) |
            if length == 1 and
                (.[0].is_signed == 1 or .[0].is_signed == 0 or .[0].is_signed == -1)
            then . else error("missing or invalid per-file result") end' <<< "$report" 2>/dev/null); then
            warning "Invalid signature report for: $file" >&2
            return 1
        fi
        combined=$(jq -cn --argjson old "$combined" --argjson new "$entry" '$old + $new') || return 1
    done
    printf '%s\n' "$combined"
}

sbctl_report_has_signature() {
    local report="$1" path="$2"
    path=$(realpath -ms -- "$path") || return 1
    jq -e --arg path "$path" '[.[] | select(.file_name == $path)] |
        length > 0 and all(.[]; .is_signed == 1)' <<< "$report" >/dev/null
}

verify_secure_boot_files() {
    local report file failed=false
    SECURE_BOOT_VERIFY_STATUS="verification failed"
    SECURE_BOOT_OTHER_FILES_WARNING=false
    if (( $# == 0 )); then
        warning "No required boot files were found for signature verification."
        return 1
    fi
    if ! command -v sbctl >/dev/null 2>&1 || ! command -v jq >/dev/null 2>&1; then
        warning "sbctl and jq are required to inspect boot file signatures."
        return 1
    fi

    # sbctl can exit zero even when files are unsigned or missing.
    # Inspect its structured per-file results instead of trusting that exit code.
    if ! report=$(read_sbctl_signature_report "$@"); then
        warning "Could not read a valid per-file signature report from sbctl."
        return 1
    fi

    for file in "$@"; do
        if sbctl_report_has_signature "$report" "$file"; then
            success "Signature verified: $file"
        else
            warning "Required boot file is unsigned, missing, or unverified: $file"
            failed=true
        fi
    done

    info "Only the listed boot files were checked. Unrelated EFI files were not scanned."
    [[ "$failed" == false ]] || return 1
    SECURE_BOOT_VERIFY_STATUS="selected boot files verified"
}

verify_secure_boot_after_uki_rebuild() {
    info "Verifying Secure Boot configuration..."
    if ! firmware_secure_boot_enabled; then
        SECURE_BOOT_VERIFY_STATUS="not run (Secure Boot not detected as enabled)"
        return 0
    fi
    success "Secure Boot is enabled."
    if [[ "${BOOTLOADER:-}" == systemd-boot && "${UKI_BOOTED:-false}" == true ]]; then
        verify_active_secure_boot_chain
        return $?
    fi
    local -a uki_paths=()
    mapfile -t uki_paths < <(get_configured_uki_paths | sort -u)
    local loader_paths path
    if [[ "${BOOTLOADER:-}" == systemd-boot ]]; then
        if ! loader_paths=$(get_systemd_boot_files); then
            SECURE_BOOT_VERIFY_STATUS="boot loader discovery failed"
            warning "Could not identify the systemd-boot files to verify."
            return 1
        fi
        while IFS= read -r path; do
            [[ -n "$path" ]] && uki_paths+=("$path")
        done <<< "$loader_paths"
    fi
    info "Verifying signatures of the rebuilt UKIs and identified boot loaders..."
    verify_secure_boot_files "${uki_paths[@]}" || return 1
    SECURE_BOOT_VERIFY_STATUS="UKI and identified boot loader signatures verified"
    if [[ "$SECURE_BOOT_OTHER_FILES_WARNING" == true ]]; then
        SECURE_BOOT_VERIFY_STATUS+=", additional boot file warnings"
    fi
    success "UKI and identified boot loader signatures verified. Existing keys were not changed."
}

# A shared fallback pathname and a systemd marker do not establish ownership.
# Restrict repair to files already registered in this installation's sbctl DB.
poedeploy_registered_efi_file() {
    local report
    report=$(run_boot_verification_check "Checking local sbctl registration" sbctl --json list-files) || return 1
    jq -e --arg path "$1" 'any(.[]; .file == $path and .output_file == $path)' <<< "$report" >/dev/null
}

verify_active_secure_boot_chain() {
    SECURE_BOOT_VERIFY_STATUS="verification failed"
    SECURE_BOOT_OTHER_FILES_WARNING=false
    local esp loaders loader uki report path repaired_report fallbacks fallback_report image_type
    local -a uki_paths=()
    if ! esp=$(run_boot_verification_check "Locating the EFI partition" bootctl --print-esp-path); then
        warning "Could not read the ESP path (bootctl --print-esp-path)."
        return 1
    fi
    if ! loader=$(run_boot_verification_check "Locating the active bootloader" bootctl --print-loader-path); then
        warning "Could not read the active loader path (bootctl --print-loader-path)."
        return 1
    fi
    # Reuse this check's discovered paths, not a cache from a previous run.
    if ! loaders=$(get_systemd_boot_files "$esp" "$loader"); then
        warning "Could not identify the active boot chain."
        return 1
    fi
    if ! uki=$(run_boot_verification_check "Locating the current UKI" bootctl --print-stub-path); then
        warning "Could not read the current UKI path (bootctl --print-stub-path)."
        return 1
    fi
    [[ "$loader" == /* && "$uki" == /* ]] || return 1
    loader=$(realpath -ms -- "$loader") || return 1
    uki=$(realpath -ms -- "$uki") || return 1
    if ! grep -Fx "$loader" <<< "$loaders" >/dev/null; then
        warning "The active loader was not identified as systemd-boot."
        return 1
    fi
    if ! image_type=$(run_boot_verification_check "Identifying the current UKI: $uki" bootctl kernel-identify "$uki") ||
       [[ "$image_type" != uki ]]; then
        warning "The current boot image could not be identified as a UKI: $uki"
        return 1
    fi
    mapfile -t uki_paths < <(get_configured_uki_paths | sort -u)
    if ! report=$(read_sbctl_signature_report "$loader" "$uki" "${uki_paths[@]}"); then
        warning "Could not read a valid signature report."
        return 1
    fi

    success "Active bootloader: systemd-boot"
    if ! sbctl_report_has_signature "$report" "$loader"; then
        warning "Active bootloader is unsigned or unverified: $loader"
        return 1
    fi
    success "Active bootloader is signed:"
    printf '       %s\n' "$loader"
    success "Current boot entry uses UKI:"
    printf '       %s\n' "$uki"
    if ! sbctl_report_has_signature "$report" "$uki"; then
        warning "Current UKI is unsigned or unverified: $uki"
        return 1
    fi
    success "Current UKI is signed."
    if [[ "${VERIFIED_PLYMOUTH_UKIS[$uki]:-false}" != true ]]; then
        warning "Current UKI contents have not passed Plymouth verification in this run."
        return 1
    fi
    success "Current UKI contains the required persistent kernel command line."
    success "Plymouth 'splash' kernel option and theme verified in the current UKI."
    for path in "${uki_paths[@]}"; do
        if ! sbctl_report_has_signature "$report" "$path"; then
            warning "Rebuilt UKI is unsigned or unverified: $path"
            return 1
        fi
    done

    # Repair only identified fallback copies after the active loader and UKI
    # verify with the existing key. This never creates or enrolls keys.
    if ! fallbacks=$(get_present_fallback_boot_paths "$esp"); then
        SECURE_BOOT_OTHER_FILES_WARNING=true
        warning "Fallback discovery failed. Fallback protection is unverified."
        fallbacks=""
    fi
    while IFS= read -r path; do
        [[ "$path" == */EFI/BOOT/BOOT*.EFI && "$path" != "$loader" ]] || continue
        if ! grep -Fx "$path" <<< "$loaders" >/dev/null; then
            SECURE_BOOT_OTHER_FILES_WARNING=true
            warning "Fallback is not identified as systemd-boot and was not checked or signed: $path"
            continue
        fi
        if ! fallback_report=$(read_sbctl_signature_report "$path"); then
            SECURE_BOOT_OTHER_FILES_WARNING=true
            warning "Fallback signature check failed. Signing will not be attempted: $path"
            continue
        fi
        if sbctl_report_has_signature "$fallback_report" "$path"; then
            success "Fallback bootloader is signed:"
        elif jq -e '.[0].is_signed == 0' <<< "$fallback_report" >/dev/null; then
            if ! poedeploy_registered_efi_file "$path"; then
                SECURE_BOOT_OTHER_FILES_WARNING=true
                warning "Unsigned shared fallback has no local sbctl registration: $path"
                continue
            fi
            info "Signing and registering the systemd-boot fallback with the existing key:"
            printf '       %s\n' "$path"
            if sudo sbctl sign -s "$path" &&
               repaired_report=$(read_sbctl_signature_report "$path") &&
               sbctl_report_has_signature "$repaired_report" "$path"; then
                SECURE_BOOT_AUTOMATIC_ACTION="systemd-boot fallback signed and registered"
                success "Fallback bootloader is signed:"
            else
                SECURE_BOOT_OTHER_FILES_WARNING=true
                SECURE_BOOT_AUTOMATIC_ACTION="fallback signing or verification failed"
                warning "Fallback bootloader remains unsigned or unverified:"
            fi
        else
            SECURE_BOOT_OTHER_FILES_WARNING=true
            warning "Fallback bootloader is missing. Signing will not be attempted:"
        fi
        printf '       %s\n' "$path"
    done < <(printf '%s\n' "$loaders" "$fallbacks" | sort -u)

    info "Standalone /boot/vmlinuz-* kernels are not checked or signed separately for this UKI boot."
    info "Unrelated EFI files were not scanned."

    SECURE_BOOT_VERIFY_STATUS="active Secure Boot chain verified"
    if [[ "$SECURE_BOOT_OTHER_FILES_WARNING" == true ]]; then
        SECURE_BOOT_VERIFY_STATUS+=", additional boot file warnings"
    fi
    success "Active Secure Boot chain verified."
}

uki_cmdline_matches_file() {
    local embedded="$1" persistent="$2" tokens argument expected
    [[ -s "$embedded" && -r "$persistent" ]] || return 1
    tokens=$(tr '\0[:space:]' '\n' < "$embedded") || return 1
    expected=$(awk '!/^[[:space:]]*#/ && NF' "$persistent") || return 1
    [[ -n "$expected" ]] || return 1
    while IFS= read -r argument; do
        [[ -n "$argument" ]] || continue
        grep -Fx -- "$argument" <<< "$tokens" >/dev/null || return 1
    done < <(printf '%s\n' "$expected" | tr '[:space:]' '\n')
    return 0
}

verify_uki_plymouth_setup() {
    VERIFIED_PLYMOUTH_UKIS=()
    [[ "$UKI_ENABLED" == true ]] || return 0

    local hooks_line hooks_content theme uki_path readable_uki cmdline_file splash_file
    local systemd_index=-1 udev_index=-1 plymouth_index=-1 index hook
    local failed=false
    local -a hooks=()
    local -a uki_paths=()
    local verify_dir

    hooks_line=$(grep '^HOOKS=' /etc/mkinitcpio.conf | head -n 1 || true)
    hooks_content="${hooks_line#HOOKS=(}"
    hooks_content="${hooks_content%)}"
    read -r -a hooks <<< "$hooks_content"
    for index in "${!hooks[@]}"; do
        hook="${hooks[$index]}"
        [[ "$hook" == systemd ]] && systemd_index=$index
        [[ "$hook" == udev ]] && udev_index=$index
        [[ "$hook" == plymouth ]] && plymouth_index=$index
    done
    if ((plymouth_index < 0)); then
        warning "Plymouth is missing from the mkinitcpio hooks."
        failed=true
    elif ((systemd_index >= 0 && plymouth_index < systemd_index)); then
        warning "The Plymouth hook is before systemd. It cannot start correctly in this initramfs."
        failed=true
    elif ((systemd_index < 0 && udev_index >= 0 && plymouth_index < udev_index)); then
        warning "The Plymouth hook is before udev. It cannot start correctly in this initramfs."
        failed=true
    fi

    theme=$(plymouth-set-default-theme 2>/dev/null || true)
    if [[ -z "$theme" ]]; then
        warning "No default Plymouth theme is configured."
        failed=true
    fi

    mapfile -t uki_paths < <(get_configured_uki_paths | sort -u)
    if ((${#uki_paths[@]} == 0)); then
        warning "No configured UKI paths were found for Plymouth verification."
        return 1
    fi

    verify_dir=$(mktemp -d -t poedeploy-uki-verify-XXXXXX)
    for index in "${!uki_paths[@]}"; do
        uki_path="${uki_paths[$index]}"
        if ! sudo test -f "$uki_path"; then
            warning "Configured UKI is missing: $uki_path"
            failed=true
            continue
        fi

        readable_uki="$verify_dir/uki-${index}.efi"
        if ! stage_uki_for_verification "$uki_path" "$readable_uki"; then
            warning "Configured UKI could not be read for verification: $uki_path"
            failed=true
            continue
        fi

        cmdline_file="$verify_dir/cmdline-${index}"
        splash_file="$verify_dir/splash-${index}.bmp"
        if ! extract_uki_section "$readable_uki" .cmdline "$cmdline_file"; then
            warning "Could not extract the UKI kernel command line: $uki_path"
            failed=true
        elif ! tr '\0' ' ' < "$cmdline_file" | grep -E '(^|[[:space:]])splash([[:space:]]|$)' >/dev/null; then
            warning "The generated UKI does not contain the splash kernel option: $uki_path"
            failed=true
        elif ! uki_cmdline_matches_file "$cmdline_file" /etc/kernel/cmdline; then
            warning "Could not verify the persistent kernel arguments in the generated UKI: $uki_path"
            failed=true
        fi
        if [[ -n "$theme" ]] &&
           ! uki_contains_plymouth_theme "$readable_uki" "$theme"; then
            warning "The generated UKI does not contain the selected Plymouth theme '$theme': $uki_path"
            failed=true
        fi
        if ! extract_uki_section "$readable_uki" .splash "$splash_file"; then
            warning "Could not extract the UKI splash image: $uki_path"
            failed=true
        elif [[ -f /usr/share/systemd/bootctl/splash-arch.bmp ]] &&
             cmp -s "$splash_file" /usr/share/systemd/bootctl/splash-arch.bmp; then
            warning "The generated UKI still contains the default Arch firmware splash: $uki_path"
            failed=true
        fi
    done
    rm -rf -- "$verify_dir"

    if [[ "$failed" == true ]]; then
        warning "UKI/Plymouth verification failed. Run the Plymouth section before signing Secure Boot files."
        return 1
    fi
    for uki_path in "${uki_paths[@]}"; do
        uki_path=$(realpath -ms -- "$uki_path") || return 1
        VERIFIED_PLYMOUTH_UKIS["$uki_path"]=true
    done
    success "Verified the Plymouth hook, selected theme, kernel option and generated UKIs."
}

install_poedeploy_plymouth_theme() {
    echo

    info "Checking for the PoeDeploy Plymouth theme..."

    local theme_name="poedeploy"
    local theme_dir="/usr/share/plymouth/themes/$theme_name"
    local temp_dir
    local archive
    local local_archive="${SCRIPT_DIR}/themes/${theme_name}/plymouth/${theme_name}.zip"

    if [[ -d "$theme_dir" ]]; then
        info "Refreshing the installed PoeDeploy theme from the repository archive..."
    fi

    if ! command -v curl >/dev/null 2>&1; then
        warning "curl is unavailable. Skipping the PoeDeploy Plymouth theme download."
        return 1
    fi

    if ! command -v unzip >/dev/null 2>&1; then
        warning "unzip is unavailable. Skipping the PoeDeploy Plymouth theme download."
        return 1
    fi

    temp_dir=$(mktemp -d -t poedeploy-plymouth-XXXXXX)
    archive="$temp_dir/${theme_name}.zip"

    if [[ -f "$local_archive" ]]; then
        cp "$local_archive" "$archive"
    elif ! curl -fL --silent --show-error \
        --output "$archive" \
        "$POEDEPLOY_PLYMOUTH_THEME_URL"; then

        rm -rf "$temp_dir"

        warning "The PoeDeploy Plymouth theme could not be downloaded."
        warning "Built-in Plymouth themes will still be available."
        return 1
    fi

    if ! unzip -t "$archive" >/dev/null 2>&1; then
        rm -rf "$temp_dir"

        warning "The downloaded Plymouth ZIP archive is invalid."
        warning "Built-in Plymouth themes will still be available."
        return 1
    fi

    local extracted_dir="$temp_dir/extracted"

    mkdir -p "$extracted_dir"

    if ! unzip -q "$archive" -d "$extracted_dir"; then
        rm -rf "$temp_dir"

        warning "Failed to extract the PoeDeploy Plymouth theme."
        return 1
    fi

    local plymouth_file

    plymouth_file=$(
        find "$extracted_dir" \
            -type f \
            -name "${theme_name}.plymouth" \
            -print -quit 2>/dev/null
    )

    if [[ -z "$plymouth_file" ]]; then
        rm -rf "$temp_dir"

        warning "The archive does not contain ${theme_name}.plymouth."
        return 1
    fi

    if ! sudo mkdir -p "$theme_dir" ||
       ! sudo cp -rf "$(dirname "$plymouth_file")/." "$theme_dir/"; then
        rm -rf "$temp_dir"
        warning "Failed to copy the PoeDeploy Plymouth theme into $theme_dir."
        return 1
    fi

    rm -rf "$temp_dir"

    if [[ ! -f "${theme_dir}/${theme_name}.plymouth" ]]; then
        warning "The PoeDeploy theme definition is missing after installation."
        return 1
    fi

    if ! plymouth_theme_is_available "$theme_name"; then
        warning "The files were copied, but Plymouth does not recognise the PoeDeploy theme."
        warning "Expected definition: ${theme_dir}/${theme_name}.plymouth"
        return 1
    fi

    success "PoeDeploy was installed and verified in the Plymouth theme list."
    info "Select it in the upcoming theme selector to activate it."
}

select_plymouth_theme() {
    # Dashboard stages redirect stdout/stderr to the log. Restore the terminal
    # before testing for gum support or printing either menu and its context.
    ui_run_interactive choose_and_apply_plymouth_theme
}

choose_and_apply_plymouth_theme() {
    echo

    local themes=()
    local remote_themes=()
    local current_theme
    local remote_theme_output=""

    mapfile -t themes < <(
        plymouth-set-default-theme -l 2>/dev/null || true
    )

    if remote_theme_output=$(get_remote_plymouth_themes); then
        mapfile -t remote_themes <<< "$remote_theme_output"

        local remote_theme
        for remote_theme in "${remote_themes[@]}"; do
            [[ -n "$remote_theme" ]] || continue

            if ! printf '%s\n' "${themes[@]}" | grep -Fxq "$remote_theme"; then
                themes+=("$remote_theme")
            fi
        done
    else
        warning "Repository Plymouth themes could not be retrieved."
    fi

    if [[ ${#themes[@]} -eq 0 ]]; then
        warning "No Plymouth themes were detected."
        return 1
    fi

    current_theme=$(plymouth-set-default-theme 2>/dev/null || true)

    local interactive_picker=false
    if can_use_checklist; then
        interactive_picker=true
    fi

    ui_heading "Choose a boot theme"
    if [[ "$interactive_picker" == true ]]; then
        ui_start_fresh_view
    fi
    echo "Current theme: $(plymouth_theme_display_name "${current_theme:-unknown}")"
    local theme label selection choice="" i
    local -a labels=("Keep current theme")
    for theme in "${themes[@]}"; do
        label=$(plymouth_theme_display_name "$theme")
        if printf '%s\n' "${remote_themes[@]}" | grep -Fxq "$theme"; then
            label+=" (PoeDeploy theme)"
        fi
        labels+=("$label")
    done

    if [[ "$interactive_picker" == true ]]; then
        local picker_height=12 terminal_rows
        terminal_rows=$(tput lines 2>/dev/null || true)
        # Reserve two rows for the context above the picker and two for gum's
        # paging indicator, which is drawn in addition to --height.
        if [[ "$terminal_rows" =~ ^[0-9]+$ ]] && ((terminal_rows > 4)) &&
           ((picker_height > terminal_rows - 4)); then
            picker_height=$((terminal_rows - 4))
        fi
        ((picker_height >= 3)) || picker_height=3

        echo "↑/↓ or j/k move · ←/→ or h/l page · g/G first/last · Enter apply · Esc cancel"
        ui_dashboard_pause || return $?
        if ! selection=$(gum choose --limit=1 --selected="" --height="$picker_height" \
            --cursor='> ' --no-show-help --cursor.foreground='#004FFE' \
            --header.foreground='#004FFE' --header='Select Plymouth theme' \
            "${labels[@]}"); then
            ui_dashboard_resume
            warning "Theme selection cancelled before rebuilding boot images."
            return 1
        fi
        ui_dashboard_resume
        for i in "${!labels[@]}"; do
            if [[ "$selection" == "${labels[$i]}" ]]; then
                choice="$i"
                break
            fi
        done
        if [[ -z "$choice" ]]; then
            warning "No valid Plymouth theme selected."
            return 1
        fi
    else
        # Keep a plain input path for non-interactive terminals and missing gum.
        for i in "${!labels[@]}"; do
            printf '  [%s] %s\n' "$i" "${labels[$i]}"
        done
        while true; do
            if ! ui_prompt choice "Select a theme [0-${#themes[@]}]: "; then
                warning "Theme selection cancelled before rebuilding boot images."
                return 1
            fi
            if [[ "$choice" =~ ^[0-9]+$ ]] && (( choice >= 0 && choice <= ${#themes[@]} )); then
                break
            fi
            warning "Invalid selection."
        done
    fi

    if [[ "$choice" == "0" ]]; then
        info "Keeping current Plymouth theme."
        return 0
    fi
    local selected_theme="${themes[$((choice - 1))]}"
    info "Applying Plymouth theme: $(plymouth_theme_display_name "$selected_theme")"
    if printf '%s\n' "${remote_themes[@]}" | grep -Fxq "$selected_theme" &&
       ! plymouth_theme_is_available "$selected_theme"; then
        if ! install_remote_plymouth_theme "$selected_theme"; then
            warning "Failed to install repository theme '$selected_theme'."
            return 1
        fi
    fi
    if ! sudo plymouth-set-default-theme "$selected_theme"; then
        warning "Failed to set Plymouth theme '$selected_theme'."
        return 1
    fi
}

setup_plymouth() {

    install_plymouth || return 1

    if [[ "$UKI_ENABLED" == true ]]; then
        if ! install_uki_black_splash; then
            warning "Plymouth setup stopped because the UKI splash could not be installed."
            return 1
        fi

        if ! prepare_uki_kernel_cmdline; then
            warning "Plymouth setup stopped because the UKI kernel command line could not be prepared."
            return 1
        fi
    fi

    configure_mkinitcpio_plymouth || return 1

    configure_bootloader_plymouth || return 1

    install_poedeploy_plymouth_theme || return 1

    select_plymouth_theme || return 1
    configure_uki_splash || return 1

    info "Rebuilding initramfs and any configured UKIs with the selected theme..."
    if ! sudo mkinitcpio -P; then
        warning "Plymouth setup failed: boot image rebuild failed. Resolve this before rebooting."
        return 1
    fi
    BOOT_IMAGE_ACTION="rebuilt for Plymouth, signatures checked separately"

    local verification_failed=false
    if ! verify_uki_plymouth_setup; then
        warning "Plymouth setup failed: the rebuilt UKI did not pass theme verification."
        verification_failed=true
    fi
    if ! verify_secure_boot_after_uki_rebuild; then
        warning "Do not reboot with Secure Boot enabled until the UKI signature is verified."
        verification_failed=true
    fi
    [[ "$verification_failed" == false ]] || return 1
    success "Plymouth theme configured and rebuilt boot images verified."

}

# ============================================================

# 10. TIMESHIFT

# ============================================================

check_timeshift() {

    echo

    if poedeploy_package_installed timeshift; then

        success "Timeshift is already installed."

        return

    fi

    info "Installing Timeshift..."

    sudo pacman -S --needed --noconfirm timeshift

    success "Timeshift installed."

    if [[ "$ROOT_FILESYSTEM" == "btrfs" ]]; then

        info "Btrfs detected."

        info "Timeshift can use native Btrfs snapshots when the"

        info "root layout uses @ and @home subvolumes."

    else

        info "Non-Btrfs filesystem detected."

        info "Timeshift can use rsync snapshot mode."

    fi

}

# ============================================================

# 11. SYSTEM SUMMARY

# ============================================================

HYPRLAND_STATUS="not checked"
SDDM_STATUS="not checked"
SDDM_ACTIVE_STATUS="not checked"
SDDM_THEME_STATUS="not checked"

HYPRLAND_INITIAL_STATUS="not checked"
SDDM_INITIAL_STATUS="not checked"
SDDM_ACTIVE_INITIAL_STATUS="not checked"
SDDM_THEME_INITIAL_STATUS="not checked"

ML4W_ACTION="not run"
SDDM_ACTION="not run"
APPLICATIONS_ACTION="not selected"
NETWORK_SHARES_ACTION="not selected"
SMB_ACTION="not selected"
NFS_ACTION="not selected"

check_graphical_environment() {
    info "Checking graphical environment..."

    if poedeploy_package_installed hyprland; then
        HYPRLAND_STATUS="installed"
    else
        HYPRLAND_STATUS="not installed"
    fi

    if poedeploy_package_installed sddm; then
        if systemctl is-enabled --quiet sddm; then
            SDDM_STATUS="enabled for next boot"
        else
            SDDM_STATUS="installed, not enabled"
        fi

        if systemctl is-active --quiet sddm; then
            SDDM_ACTIVE_STATUS="active"
        else
            SDDM_ACTIVE_STATUS="inactive"
        fi
    else
        SDDM_STATUS="not installed"
        SDDM_ACTIVE_STATUS="not installed"
    fi

    if [[ -d /usr/share/sddm/themes/ml4w ]]; then
        SDDM_THEME_STATUS="installed"
    else
        SDDM_THEME_STATUS="not installed"
    fi

    success "Graphical environment checked."
}

save_initial_graphical_status() {
    HYPRLAND_INITIAL_STATUS="$HYPRLAND_STATUS"
    SDDM_INITIAL_STATUS="$SDDM_STATUS"
    SDDM_ACTIVE_INITIAL_STATUS="$SDDM_ACTIVE_STATUS"
    SDDM_THEME_INITIAL_STATUS="$SDDM_THEME_STATUS"
}

format_status_change() {
    local current="$1"
    local initial="$2"

    if [[ "$initial" != "not checked" && "$current" != "$initial" ]]; then
        printf '%s (was %s)' "$current" "$initial"
    else
        printf '%s' "$current"
    fi
}

show_summary() {
    ui_heading "Your system"
    summary_row "OS" "${POE_OS_NAME:-Arch Linux} (${POE_OS_VERSION:-rolling})"
    summary_row "Version" "$SCRIPT_VERSION"
    summary_row "GPU" "$GPU_VENDOR"
    summary_row "GPU model" "$GPU_MODEL"
    summary_row "Bootloader" "$BOOTLOADER"
    summary_row "UKI" "$UKI_STATUS"
    summary_row "Root filesystem" "$ROOT_FILESYSTEM"
    echo
    if [[ "${POE_BACKEND:-pacman}" == pacman ]]; then
        if command -v yay &>/dev/null; then
            summary_row "yay" "installed"
        else
            summary_row "yay" "missing"
        fi
    fi
    if poedeploy_package_installed plymouth; then
        summary_row "Plymouth" "installed"
    else
        summary_row "Plymouth" "missing"
    fi
    if poedeploy_package_installed timeshift; then
        summary_row "Timeshift" "installed"
    else
        summary_row "Timeshift" "not installed"
    fi
    if systemctl is-active NetworkManager &>/dev/null; then
        summary_row "NetworkManager" "active"
    else
        summary_row "NetworkManager" "inactive"
    fi
    summary_row "Hyprland" "$HYPRLAND_STATUS"
    summary_row "SDDM" "$SDDM_STATUS"
    summary_row "SDDM now" "$SDDM_ACTIVE_STATUS"
    summary_row "ML4W SDDM theme" "$SDDM_THEME_STATUS"
    echo
}

# ============================================================

# 12. ML4W

# ============================================================

install_ml4w() {
    local answer installer_file
    ui_heading "ML4W desktop"

    ui_prompt answer "Install ML4W Hyprland? [Y/n]: " || { ML4W_ENABLED=false; ML4W_ACTION="cancelled"; return 0; }

    if [[ -n "$answer" && ! "$answer" =~ ^[Yy]$ ]]; then
        info "ML4W installation skipped."
        ML4W_ENABLED=false
        ML4W_ACTION="skipped"
    else
        ML4W_ENABLED=true

        echo
        info "Downloading the ML4W installer before running it..."
        echo

        if ! installer_file=$(mktemp -t poedeploy-ml4w-XXXXXX); then
            warning "Could not create a temporary file for the ML4W installer."
            ML4W_ENABLED=false
            ML4W_ACTION="download failed"
            return 0
        fi
        if ! curl -fsSL --connect-timeout 15 --max-time 180 --retry 2 \
            --output "$installer_file" "$ML4W_URL"; then
            warning "ML4W download failed. No downloaded code was run. Select ML4W again to retry."
            ML4W_ENABLED=false
            ML4W_ACTION="download failed"
        elif [[ ! -s "$installer_file" ]] || ! bash -n "$installer_file"; then
            warning "ML4W download is empty or has invalid Bash syntax. It was not run."
            ML4W_ENABLED=false
            ML4W_ACTION="invalid download"
        elif ! ui_run_interactive bash "$installer_file"; then
            warning "ML4W installer returned a failure."
            warning "Continuing with the rest of the Arch setup."
            ML4W_ACTION="installation failed"
        else
            if ! python3 "$SCRIPT_DIR/installer/kora-icons.py" --gtk-default; then
                warning "Kora could not be set as the default ML4W icon theme."
            fi
            python3 "$SCRIPT_DIR/installer/ml4w-apt.py" --apply-session-font
            success "ML4W installer finished."
            ML4W_ACTION="installed successfully"
        fi
        rm -f -- "$installer_file"
    fi

}

choose_sddm_setup() {
    local answer
    ui_prompt answer "Install and configure SDDM graphical login? [y/N]: " || { SDDM_ACTION="cancelled"; return 0; }
    if [[ ! "$answer" =~ ^([Yy]|[Yy][Ee][Ss])$ ]]; then
        CONFIGURE_ML4W_SDDM=false
        SDDM_ACTION="skipped"
        return 0
    fi

    CONFIGURE_ML4W_SDDM=true
    ui_prompt answer "Use the ML4W SDDM theme? [Y/n]: " || { CONFIGURE_ML4W_SDDM=false; SDDM_ACTION="cancelled"; return 0; }
    if [[ -z "$answer" || "$answer" =~ ^[Yy]$ ]]; then
        ML4W_ENABLED=true
        ensure_command_dependencies git:git
    else
        ML4W_ENABLED=false
    fi
    setup_sddm
}

# ============================================================

# 13. SDDM / GRAPHICAL LOGIN

# ============================================================

setup_sddm() {
    if [[ "$CONFIGURE_ML4W_SDDM" != true ]]; then
        info "SDDM configuration was skipped by the user."
        return 0
    fi

    ui_heading "Login screen (SDDM)"

    if poedeploy_package_installed sddm; then
        success "SDDM is already installed."
    else
        info "Installing SDDM and required Qt components..."

        if sudo pacman -S --needed --noconfirm \
            sddm \
            qt6-svg \
            qt6-virtualkeyboard \
            qt6-multimedia-ffmpeg; then
            success "SDDM installed successfully."
        else
            warning "Failed to install SDDM."
            SDDM_ACTION="installation failed"
            return 0
        fi
    fi

    local conflicting_dms=(gdm lightdm lxdm xdm mdm slim wdm)

    for dm in "${conflicting_dms[@]}"; do
        if systemctl is-enabled --quiet "$dm" 2>/dev/null; then
            info "Disabling conflicting display manager: $dm"
            sudo systemctl disable "$dm" ||
                warning "Could not disable $dm."
        fi
    done

    if systemctl is-enabled --quiet sddm; then
        success "SDDM service is already enabled."
    else
        info "Enabling SDDM service for the next boot..."

        if sudo systemctl enable sddm; then
            success "SDDM service enabled for the next boot."
        else
            warning "Failed to enable SDDM."
            SDDM_ACTION="enable failed"
            return 0
        fi
    fi

    if [[ "$ML4W_ENABLED" == true ]]; then
        local theme_dir="/usr/share/sddm/themes/ml4w"
        local sddm_config_dir="/etc/sddm.conf.d"
        local sddm_config="${sddm_config_dir}/poedeploy.conf"
        local temp_dir

        if [[ -d "$theme_dir" ]]; then
            success "ML4W SDDM theme is already installed."
        else
            info "ML4W SDDM theme is not installed."
            info "Downloading the official ML4W SDDM theme..."

            temp_dir=$(mktemp -d -t ml4w-sddm-XXXXXX)

            if git clone --depth 1 \
                https://github.com/mylinuxforwork/ml4w-sddm \
                "$temp_dir/ml4w-sddm"; then

                sudo mkdir -p "$theme_dir"
                sudo cp -rf "$temp_dir/ml4w-sddm/." "$theme_dir/"
                rm -rf "$temp_dir"
                success "ML4W SDDM theme installed."
            else
                rm -rf "$temp_dir"
                warning "Failed to download the ML4W SDDM theme."
                SDDM_ACTION="configured without ML4W theme"
            fi
        fi

        if [[ -d "$theme_dir" ]]; then
            info "Checking SDDM configuration..."

            sudo mkdir -p "$sddm_config_dir"

            if [[ -f "$sddm_config" ]]; then
                sudo cp -n "$sddm_config" "${sddm_config}.bak" 2>/dev/null || true
            fi

            if ! printf '%s\n' \
                '[Theme]' \
                'Current=ml4w' \
                '' \
                '[General]' \
                'InputMethod=qtvirtualkeyboard' \
                'GreeterEnvironment=QML2_IMPORT_PATH=/usr/share/sddm/themes/ml4w/components/,QT_IM_MODULE=qtvirtualkeyboard' |
                sudo tee "$sddm_config" >/dev/null; then
                warning "Failed to write the PoeDeploy SDDM configuration."
                SDDM_ACTION="configuration failed"
                return 0
            fi

            success "ML4W SDDM theme configured."
        fi
    fi

    SDDM_ACTION="configured"
}
# ============================================================

# 14. APPLICATION MENU

# ============================================================

declare -A APPLICATIONS=(

    ["Firefox"]="firefox"

    ["LocalSend"]="localsend"

    ["VLC"]="vlc"

    ["Visual Studio Code"]="visual-studio-code-bin"

    ["7-Zip"]="7zip"

    ["Discord"]="discord"

    ["GIMP"]="gimp"

    ["HyprMod (Hyprland settings)"]="hyprmod"

    ["LibreOffice"]="libreoffice-fresh"

    ["PowerTOP"]="powertop"

    ["BlackArch repository (optional)"]="@blackarch"

    ["Security tools (requires BlackArch repository)"]="@security-tools"

    ["Burp Suite (official PortSwigger installer)"]="@burp"

    ["Proton VPN"]="proton-vpn-gtk-app"

    ["Tailscale"]="tailscale"

    ["Thunderbird"]="thunderbird"

    ["Spotify"]="spotify-launcher"

    ["OBS Studio"]="obs-studio"

)

poedeploy_arch_menu_status() {
    local app module package
    local -a available=()
    local base_installed=true
    SECTION_STATUS=()
    APPLICATION_STATUS=()
    command -v yay >/dev/null && SECTION_STATUS[yay]=installed
    poedeploy_package_installed timeshift && SECTION_STATUS[timeshift]=installed
    for package in "${ARCH_BASE_PACKAGES[@]}"; do
        if ! poedeploy_package_installed "$package"; then base_installed=false; break; fi
    done
    [[ "$base_installed" != true ]] || SECTION_STATUS[base]=installed
    poedeploy_poedeck_installed && SECTION_STATUS[poedeck]=installed
    systemctl is-enabled --quiet NetworkManager.service 2>/dev/null &&
        systemctl is-active --quiet NetworkManager.service 2>/dev/null &&
        SECTION_STATUS[network]=present
    mapfile -t SECTION_MENU_IDS < <(section_menu_ids_for_hardware "${ARCH_SETUP_MODULE_IDS[@]}")
    for app in "${!APPLICATIONS[@]}"; do
        case "${APPLICATIONS[$app]}" in
            @blackarch)
                pacman-conf --repo-list 2>/dev/null | grep -qx blackarch && APPLICATION_STATUS[$app]=present ;;
            @*) ;;
            *) poedeploy_package_installed "${APPLICATIONS[$app]}" && APPLICATION_STATUS[$app]=installed ;;
        esac
    done
    for module in "${SECTION_MENU_IDS[@]}"; do
        [[ -n "${SECTION_STATUS[$module]:-}" ]] || available+=("$module")
    done
    SETUP_MODULE_IDS=("${available[@]}")
}

select_applications() {

    if ! command -v gum &>/dev/null; then

        info "Installing gum for the application selector..."

        wait_for_pacman_lock
        sudo pacman -S --needed --noconfirm gum

    fi

    ui_heading "Choose your applications"

    echo "↑/↓ navigate · x toggle · Enter continue · Esc/Ctrl+C skip"

    echo "No applications start selected. Choose only the ones you want to install."

    echo

    local app selection
    local options=()
    SELECTED_APPS=()
    SELECTED_PACKAGES=()

    mapfile -t options < <(application_menu_options)

    SELECTED_APPS=()
    if ! selection=$(printf '%s\n' "${options[@]}" |
        choose_checklist "Select applications" ""); then
        info "Application selection cancelled. Skipping optional applications."
        APPLICATIONS_ACTION="selection cancelled"
        return 0
    fi
    if [[ -n "$selection" ]]; then
        local selected_app
        while IFS= read -r selected_app; do
            if menu_option_selectable "$selected_app"; then SELECTED_APPS+=("$selected_app"); fi
        done <<< "$selection"
    fi

    if [[ ${#SELECTED_APPS[@]} -eq 0 ||
          ( ${#SELECTED_APPS[@]} -eq 1 && -z "${SELECTED_APPS[0]}" ) ]]; then
        info "No optional applications selected."
        SELECTED_APPS=()
        SELECTED_PACKAGES=()
        APPLICATIONS_ACTION="none selected"
        return 0
    fi

    SELECTED_PACKAGES=()

    for app in "${SELECTED_APPS[@]}"; do

        [[ -n "$app" ]] || continue

        SELECTED_PACKAGES+=("${APPLICATIONS[$app]}")

        # Proton's Arch GUI uses NetworkManager and a Secret Service keyring.
        if [[ "${APPLICATIONS[$app]}" == "proton-vpn-gtk-app" ]]; then
            SELECTED_PACKAGES+=(networkmanager gnome-keyring)
        fi

        if [[ "${APPLICATIONS[$app]}" == "vlc" ]]; then

            SELECTED_PACKAGES+=("vlc-plugins-all")

        fi

    done

    echo

    if [[ ${#SELECTED_PACKAGES[@]} -eq 0 ]]; then
        info "No optional applications selected."
        APPLICATIONS_ACTION="none selected"
    else
        info "Selected applications:"
        printf '  - %s\n' "${SELECTED_APPS[@]}"
        APPLICATIONS_ACTION="selected packages processed"
    fi

}

# ============================================================

# 15. APPLICATION INSTALLATION

# ============================================================

package_was_skipped() {
    local skipped
    for skipped in "${SKIPPED_PACKAGES[@]}"; do
        [[ "$skipped" != "$1" ]] || return 0
    done
    return 1
}

install_optional_package() {
    local package="$1"
    shift
    local previous_int_trap interrupted status choice

    while true; do
        wait_for_pacman_lock
        info "Installing $package. Press Ctrl+C to cancel this package and choose what to do next."

        previous_int_trap=$(trap -p INT)
        interrupted=false
        # Keep the package manager in the foreground so it and its build children
        # receive the terminal's Ctrl+C. Bash waits for it to exit before this trap
        # is handled. Never kill -9 a package transaction or unlink its lock here.
        trap 'interrupted=true' INT
        if "$@"; then
            status=0
        else
            status=$?
        fi
        if [[ -n "$previous_int_trap" ]]; then
            eval "$previous_int_trap"
        else
            trap - INT
        fi

        if [[ "$interrupted" == true ]] || ((status == 130)); then
            warning "$package was interrupted. The package command has exited."
            info "Already installed dependencies are kept. Skipping does not uninstall or roll back files."
            while true; do
                if ! ui_prompt choice "[s] Skip this package, [r] Retry, [q] Quit PoeDeploy [s]: "; then
                    exit 130
                fi
                case "${choice,,}" in
                    s|skip|"")
                        SKIPPED_PACKAGES+=("$package")
                        warning "Skipped $package. Select it in Applications on a later run."
                        return 0
                        ;;
                    r|retry) break ;;
                    q|quit) info "PoeDeploy stopped at your request."; exit 130 ;;
                    *) warning "Choose skip, retry or quit." ;;
                esac
            done
            continue
        fi

        if ((status == 0)); then
            INSTALLED_PACKAGES+=("$package")
            success "$package installed successfully."
        else
            FAILED_PACKAGES+=("$package")
            warning "Failed to install $package (exit code $status)."
        fi
        return 0
    done
}

install_selected_applications() {
    local package
    if ((${#SELECTED_PACKAGES[@]} == 0)); then
        return 0
    fi

    for package in "${SELECTED_PACKAGES[@]}"; do
        case "$package" in
            @poedeck)
                install_bundled_dashboard_application PoeDeck poedeck \
                    --non-interactive
                continue
                ;;
            @blackarch|@security-tools|@burp)
                if ui_run_interactive python3 "$SCRIPT_DIR/installer/security-tools.py" "${package#@}"; then
                    INSTALLED_PACKAGES+=("$package")
                else
                    FAILED_PACKAGES+=("$package")
                fi
                continue
                ;;
        esac
        if [[ "$package" == vlc-plugins-all ]] && package_was_skipped vlc; then
            SKIPPED_PACKAGES+=("$package")
            info "Skipping VLC plugins because VLC was skipped."
            continue
        fi
        if pacman -Q "$package" &>/dev/null; then
            INSTALLED_PACKAGES+=("$package")
            success "$package is already installed."
            continue
        fi

        if pacman -Si "$package" &>/dev/null; then
            install_optional_package "$package" sudo pacman -S --needed --noconfirm "$package"
        else
            if ! command -v yay >/dev/null 2>&1; then
                info "$package needs an AUR helper. Installing yay as a dependency."
                install_yay
            fi
            if yay -Si "$package" &>/dev/null; then
                install_optional_package "$package" ui_run_interactive yay -S --needed --noconfirm "$package"
            else
                warning "Package not found: $package"
                FAILED_PACKAGES+=("$package")
            fi
        fi
    done
    if [[ " ${SELECTED_PACKAGES[*]} " == *" tailscale "* ]] && pacman -Q tailscale &>/dev/null; then
        configure_tailscale
    fi
    APPLICATIONS_ACTION="${#INSTALLED_PACKAGES[@]} installed or already present, ${#SKIPPED_PACKAGES[@]} skipped, ${#FAILED_PACKAGES[@]} failed"
}

discover_installed_browsers() {
    # Desktop IDs, not guessed binary names, are used by desktop link handlers.
    local -a data_dirs=() records=()
    local -A seen=()
    local dir file id metadata name exec_line try_exec executable
    IFS=: read -r -a data_dirs <<< "${XDG_DATA_HOME:-$HOME/.local/share}:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
    data_dirs+=("${XDG_DATA_HOME:-$HOME/.local/share}/flatpak/exports/share" /var/lib/flatpak/exports/share /var/lib/snapd/desktop)
    for dir in "${data_dirs[@]}"; do
        [[ "$dir" == /* && -d "$dir/applications" ]] || continue
        while IFS= read -r -d '' file; do
            id="${file#"$dir/applications/"}"
            id="${id//\//-}"
            [[ ! ${seen[$id]+present} ]] || continue
            seen[$id]=1
            metadata=$(awk '
                { sub(/\r$/, "") }
                /^\[/ { active = ($0 == "[Desktop Entry]"); next }
                active && /^[A-Za-z]+=/ {
                    key = substr($0, 1, index($0, "=") - 1)
                    value[key] = substr($0, index($0, "=") + 1)
                }
                END {
                    if (value["Type"] != "Application" || value["Hidden"] == "true" ||
                        value["NoDisplay"] == "true" || value["Name"] == "" || value["Exec"] == "") exit
                    if (value["Categories"] !~ /(^|;)WebBrowser(;|$)/ &&
                        !(value["MimeType"] ~ /(^|;)x-scheme-handler\/http(;|$)/ &&
                          value["MimeType"] ~ /(^|;)x-scheme-handler\/https(;|$)/)) exit
                    print value["Name"]
                    print value["Exec"]
                    print value["TryExec"]
                }
            ' "$file")
            [[ -n "$metadata" ]] || continue
            mapfile -t records <<< "$metadata"
            name="${records[0]}"
            exec_line="${records[1]}"
            try_exec="${records[2]:-}"
            # Inspect the launcher without executing or evaluating desktop-file text.
            if [[ "$exec_line" == \"* ]]; then
                executable="${exec_line#\"}"
                executable="${executable%%\"*}"
            else
                executable="${exec_line%%[[:space:]]*}"
            fi
            command -v "$executable" >/dev/null 2>&1 || continue
            if [[ -n "$try_exec" ]]; then
                command -v "$try_exec" >/dev/null 2>&1 || continue
            fi
            [[ "$name$id" != *[$'\t\r\n\033']* ]] || continue
            printf '%s\t%s\n' "$name" "$id"
        done < <(find "$dir/applications" -name '*.desktop' \( -type f -o -type l \) -print0 2>/dev/null | sort -z)
    done
}

select_default_browser() {

    ui_heading "Default web browser"

    local browser_names=()
    local browser_desktops=()
    local name desktop current_browser current_http current_https
    current_browser=$(xdg-settings get default-web-browser 2>/dev/null) || current_browser=''
    current_http=$(xdg-mime query default x-scheme-handler/http 2>/dev/null) || current_http=''
    current_https=$(xdg-mime query default x-scheme-handler/https 2>/dev/null) || current_https=''
    info "Current default browser: ${current_browser:-not reported by your desktop}"
    info "Web links (HTTP): ${current_http:-not configured}"
    info "Web links (HTTPS): ${current_https:-not configured}"

    while IFS=$'\t' read -r name desktop; do
        [[ -n "$desktop" ]] || continue
        browser_names+=("$name")
        browser_desktops+=("$desktop")
    done < <(discover_installed_browsers | LC_ALL=C sort -f)

    if [[ ${#browser_names[@]} -eq 0 ]]; then
        info "No installed browser desktop entries were found. Keeping your current settings."
        DEFAULT_BROWSER_ACTION="kept current default, no browser launchers found"
        return 0
    fi

    info "Choose a browser for web links, including links opened from email applications."
    echo "  [0] Keep the current default"

    local i
    for i in "${!browser_names[@]}"; do
        printf '  [%s] %s (%s)\n' "$((i + 1))" "${browser_names[$i]}" "${browser_desktops[$i]}"
    done

    local choice
    while true; do
        ui_prompt choice "Select the default browser [0-${#browser_names[@]}]: " || choice=0

        if [[ "$choice" == "0" || -z "$choice" ]]; then
            info "Keeping the current default browser."
            DEFAULT_BROWSER_ACTION="kept current default"
            return 0
        fi

        if [[ "$choice" =~ ^[0-9]+$ ]] &&
           [[ ${#choice} -le 4 ]] &&
           (( 10#$choice >= 1 && 10#$choice <= ${#browser_names[@]} )); then
            break
        fi

        warning "Invalid selection."
    done

    local selected_index=$((10#$choice - 1))
    local selected_name="${browser_names[$selected_index]}"
    local selected_desktop="${browser_desktops[$selected_index]}"

    local configured=true mime actual
    # BROWSER can override xdg-settings. Do not rewrite the user's shell settings.
    (unset BROWSER; xdg-settings set default-web-browser "$selected_desktop") || configured=false
    for mime in x-scheme-handler/http x-scheme-handler/https text/html application/xhtml+xml; do
        xdg-mime default "$selected_desktop" "$mime" || configured=false
        actual=$(xdg-mime query default "$mime" 2>/dev/null) || actual=''
        [[ "$actual" == "$selected_desktop" ]] || configured=false
    done
    actual=$(unset BROWSER; xdg-settings check default-web-browser "$selected_desktop" 2>/dev/null) || actual=''
    [[ "$actual" == true ]] || configured=false
    if [[ "$configured" == true ]]; then
        success "Default browser set to $selected_name."
        success "HTTP, HTTPS and HTML associations verified."
        info "Applications using the system default will use this browser for web links."
        DEFAULT_BROWSER_ACTION="$selected_name"
    else
        warning "The default browser could not be fully configured."
        DEFAULT_BROWSER_ACTION="configuration failed"
    fi
    info "An application with its own browser preference may need that preference changed too."
    if [[ -n "${BROWSER:-}" ]]; then
        warning "Your BROWSER environment variable is set. Some applications may use it instead of the desktop default."
    fi
}

# ============================================================

# 16. SMB / NFS NETWORK SHARES

# ============================================================

validate_fstab_value() {
    local label="$1" value="$2"
    if [[ -z "$value" || "$value" =~ [[:space:][:cntrl:]#\\,] ]]; then
        warning "$label cannot be empty or contain whitespace, control characters, #, backslashes or commas."
        return 1
    fi
}

validate_mountpoint() {
    local mountpoint="$1" resolved
    validate_fstab_value "Mount point" "$mountpoint" || return 1
    case "$mountpoint" in
        /mnt/?*|/media/?*) ;;
        *) warning "Choose a dedicated directory under /mnt or /media (for example /mnt/NAS)."; return 1 ;;
    esac
    resolved=$(realpath -m -- "$mountpoint") || return 1
    if [[ "$resolved" != "$mountpoint" ]]; then
        warning "Use a canonical mount point without symlinks, .., repeated or trailing slashes."
        return 1
    fi
}

validate_share_source() {
    local kind="$1" server="$2" share="$3"
    validate_fstab_value "Server" "$server" &&
        validate_fstab_value "Share/export" "$share" || return 1
    # Hostnames/IPv4 and bracketed IPv6. Never accept a URL, mount option or UNC path here.
    if [[ ! "$server" =~ ^[a-zA-Z0-9][a-zA-Z0-9.-]*$ &&
          ! "$server" =~ ^\[[a-fA-F0-9:]+\]$ ]]; then
        warning "Enter a hostname/IP, not a URL or share path. Enclose IPv6 addresses in brackets."
        return 1
    fi
    if [[ "$kind" == SMB && ( "$share" == */* || "$share" == "." || "$share" == ".." ) ]]; then
        warning "Enter only the SMB share name, not a path or URL."
        return 1
    fi
    if [[ "$kind" == NFS && "$share" != /* ]]; then
        warning "An NFS export must be an absolute server path (for example /exports/data)."
        return 1
    fi
}

fstab_has_mountpoint() {
    # libmount decodes escaped fstab paths.
    findmnt --fstab --tab-file /etc/fstab --nocanonicalize --noheadings --mountpoint "$1" >/dev/null
}

share_mount_record() {
    findmnt --kernel --nocanonicalize --raw --noheadings --output SOURCE,FSTYPE \
        --mountpoint "$1"
}

require_input() {
    local prompt="$1" value retry
    while true; do
        ui_prompt value "$prompt" || return 1
        value="${value#"${value%%[![:space:]]*}"}"
        value="${value%"${value##*[![:space:]]}"}"
        if [[ -n "$value" ]]; then
            REPLY="$value"
            return 0
        fi
        warning "This field cannot be empty."
        ui_prompt retry "Try again? [Y/n]: " || return 1
        [[ -z "$retry" || "$retry" =~ ^[Yy]$ ]] || return 1
    done
}

# Save only an already-tested entry. The optional third argument is for isolated
# Fixture tests use this override. Production callers always use /etc/fstab.
persist_verified_share() {
    sudo bash -s -- "$1" "$2" "${3:-/etc/fstab}" <<'POEDEPLOY_FSTAB'
set -Eeuo pipefail
umask 077
line="$1" target="$2" fstab="$3"
backup="" candidate="" expected="" installed=false
cleanup() {
    status=$?
    trap - EXIT INT TERM
    if ((status != 0)) && [[ "$installed" == true ]]; then
        # Do not undo an unrelated edit made after our replacement.
        if cmp -s -- "$fstab" "$backup"; then
            : # Rename failed before replacing the original file.
        elif cmp -s -- "$fstab" "$expected" &&
            cp --preserve=all -- "$backup" "$candidate" &&
            mv -fT -- "$candidate" "$fstab"; then
            printf '[WARN] New share entry rolled back. Previous fstab restored.\n' >&2
            systemctl daemon-reload || status=2
        else
            printf '[ERROR] Could not safely roll back fstab. Inspect it before rebooting. Backup: %s\n' "$backup" >&2
            status=2
        fi
    fi
    [[ -z "$candidate" ]] || rm -f -- "$candidate"
    [[ -z "$expected" ]] || rm -f -- "$expected"
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
[[ -f "$fstab" && ! -L "$fstab" ]] || { echo "fstab must be a regular, non-symlink file." >&2; exit 1; }
exec 9>"${fstab}.poedeploy.lock"
flock -w 10 9
if findmnt --fstab --tab-file "$fstab" --nocanonicalize --noheadings --mountpoint "$target" >/dev/null; then
    echo "An fstab entry already uses this mount point. It was left unchanged." >&2
    exit 1
fi
backup=$(mktemp "${fstab}.poedeploy-backup.XXXXXX")
candidate=$(mktemp "${fstab}.poedeploy-new.XXXXXX")
expected=$(mktemp "${fstab}.poedeploy-expected.XXXXXX")
cp --preserve=all -- "$fstab" "$backup"
cp --preserve=all -- "$fstab" "$candidate"
printf '\n%s\n' "$line" >> "$candidate"
findmnt --verify --tab-file "$candidate"
cp --preserve=all -- "$candidate" "$expected"
cmp -s -- "$fstab" "$backup" || { echo "fstab changed during setup. It will not be overwritten." >&2; exit 1; }
# Mark intent first so an interrupt immediately after rename still rolls back.
installed=true
mv -fT -- "$candidate" "$fstab"
systemctl daemon-reload
cmp -s -- "$fstab" "$expected" || { echo "fstab changed after saving. Inspect the new entry." >&2; exit 1; }
printf '[ OK ] Tested share saved. fstab backup: %s\n' "$backup"
POEDEPLOY_FSTAB
}

# One isolated attempt. Nothing is persisted until the actual mount and a
# read-only directory listing succeed. Passwords go only to shell builtins/stdin,
# never external command arguments or fstab.
try_network_share() (
    local kind="$1" source="$2" mountpoint="$3" username="${4:-}" password="${5:-}" domain="${6:-}"
    local credentials_file="" trial="" attempted=false committed=false record="" expected_type options line status
    cleanup_share_attempt() {
        local exit_status=$? cleanup_failed=false current=""
        trap - EXIT INT TERM
        if [[ "$committed" != true && "$attempted" == true ]]; then
            if fstab_has_mountpoint "$mountpoint"; then
                warning "An entry now references $mountpoint. Keeping its mount and credentials for inspection."
                cleanup_failed=true
            elif current=$(share_mount_record "$mountpoint") && [[ -n "$current" ]]; then
                if [[ "$current" == "$source $expected_type" ||
                      ( "$kind" == NFS && "$current" == "$source nfs4" ) ]]; then
                    if ! sudo timeout --kill-after=5s 30s umount -- "$mountpoint"; then
                        warning "Could not unmount the temporary share at $mountpoint."
                        cleanup_failed=true
                    fi
                else
                    warning "Mount ownership is uncertain at $mountpoint. It was not unmounted."
                    cleanup_failed=true
                fi
            fi
        fi
        if [[ "$committed" != true && -n "$credentials_file" && "$cleanup_failed" != true ]]; then
            sudo rm -f -- "$credentials_file" || cleanup_failed=true
        fi
        [[ -z "$trial" ]] || rm -f -- "$trial" || cleanup_failed=true
        if [[ "$cleanup_failed" == true ]]; then
            warning "Cleanup needs attention. Stop here and inspect the share before retrying or rebooting."
            exit 2
        fi
        if ((exit_status != 0)); then
            info "No new persistent share was kept. Temporary configuration was removed. Empty mount directories may remain."
        fi
        exit "$exit_status"
    }
    trap cleanup_share_attempt EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM

    [[ -r /etc/fstab && -r /proc/self/mountinfo ]] || {
        warning "PoeDeploy cannot read your existing mount configuration. No share will be added."
        exit 1
    }
    if fstab_has_mountpoint "$mountpoint" || share_mount_record "$mountpoint" >/dev/null; then
        warning "$mountpoint already has an fstab entry or active mount. Existing setup was not changed."
        exit 1
    fi
    if [[ -e "$mountpoint" ]]; then
        [[ -d "$mountpoint" ]] || { warning "Mount point is not a directory."; exit 1; }
        local contents
        contents=$(sudo find "$mountpoint" -mindepth 1 -maxdepth 1 -printf x -quit) || exit 1
        [[ -z "$contents" ]] || { warning "Mount directory is not empty. Existing files will not be hidden."; exit 1; }
    fi
    sudo mkdir -p -- "$mountpoint" || exit 1
    options="_netdev,nofail,x-systemd.automount,x-systemd.mount-timeout=30s,nosuid,nodev"
    if [[ "$kind" == SMB ]]; then
        expected_type=cifs
        sudo mkdir -p -- /etc/samba/credentials || exit 1
        credentials_file=$(sudo mktemp /etc/samba/credentials/poedeploy-XXXXXX) || exit 1
        if ! {
            printf 'username=%s\npassword=%s\n' "$username" "$password"
            [[ -z "$domain" ]] || printf 'domain=%s\n' "$domain"
        } | sudo tee "$credentials_file" >/dev/null; then
            exit 1
        fi
        password=""
        options+=",credentials=${credentials_file},vers=3.1.1,uid=$(id -u),gid=$(id -g),file_mode=0664,dir_mode=0775"
    else
        expected_type=nfs
        # Bound initial connection attempts. Retain NFS hard I/O semantics.
        options+=",fg,retry=0"
    fi
    line="$source $mountpoint $expected_type $options 0 0"
    trial=$(mktemp -t poedeploy-share-XXXXXX) || exit 1
    printf '%s\n' "$line" > "$trial" || exit 1
    info "Checking the $kind connection. This may take up to 30 seconds."
    info "Your saved mount configuration (/etc/fstab) has not been changed."
    attempted=true
    sudo timeout --kill-after=5s 30s mount --fstab "$trial" --target "$mountpoint" || exit 1
    record=$(share_mount_record "$mountpoint") || exit 1
    if [[ "$record" != "$source $expected_type" &&
          !( "$kind" == NFS && "$record" == "$source nfs4" ) ]]; then
        warning "The expected remote filesystem was not mounted."
        exit 1
    fi
    # Use the invoking user so root-only access is not mistaken for usable access.
    timeout --kill-after=5s 15s ls -A -- "$mountpoint" >/dev/null || {
        warning "The share mounted, but your user could not list it."
        exit 1
    }
    info "The share connected successfully, and your user account can list its files."
    info "Saving the share so it can reconnect automatically when you open its folder."
    if persist_verified_share "$line" "$mountpoint"; then
        committed=true
    else
        status=$?
        warning "The tested share could not be saved safely."
        exit "$status"
    fi
)

setup_network_share() {
    local kind="$1" server share mountpoint username password domain source status answer
    local -n action="${kind}_ACTION"
    while true; do
        action="cancelled"
        echo
        info "$kind share setup"
        info "PoeDeploy will save this share for future use only after confirming that it connects and you can list its files."
        require_input "$kind server IP/hostname: " || return 0
        server="$REPLY"
        if [[ "$kind" == SMB ]]; then
            require_input "SMB share name: " || return 0
        else
            require_input "NFS export path (for example /exports/data): " || return 0
        fi
        share="$REPLY"
        require_input "Local mount point (for example /mnt/NAS): " || return 0
        mountpoint="$REPLY"
        username="" password="" domain=""
        status=1
        if validate_share_source "$kind" "$server" "$share" && validate_mountpoint "$mountpoint"; then
            if [[ "$kind" == SMB ]]; then
                require_input "SMB username: " || return 0
                username="$REPLY"
                ui_prompt password "SMB password: " true || return 0
                ui_prompt domain "SMB domain/workgroup (optional): " || return 0
                source="//$server/$share"
            else
                source="$server:$share"
            fi
            if [[ "$kind" == SMB && ( -z "$password" ||
                  "$username$password$domain" =~ [[:cntrl:]] ) ]]; then
                warning "SMB credentials require a non-empty password and cannot contain control characters."
            elif try_network_share "$kind" "$source" "$mountpoint" "$username" "$password" "$domain"; then
                password=""
                action="configured and mount verified"
                success "$kind share mounted and saved at $mountpoint."
                return 0
            else
                status=$?
            fi
        fi
        password=""
        action="failed, not saved"
        if ((status == 2)); then
            action="cleanup needs attention"
            die "$kind cleanup could not be verified. Resolve the warning before retrying or rebooting."
        elif ((status == 130 || status == 143)); then
            action="cancelled"
            return 0
        fi
        warning "$kind setup failed. Check the address, share/export, access permissions and network."
        while true; do
            if ! ui_prompt answer "[r] Retry with corrected details, [s] Skip this share [s]: "; then
                action="skipped after failed attempt"
                return 0
            fi
            case "${answer,,}" in
                r|retry) break ;;
                s|skip|"") action="skipped after failed attempt"; return 0 ;;
                *) warning "Choose retry or skip." ;;
            esac
        done
    done
}

setup_smb_share() { setup_network_share SMB; }
setup_nfs_share() { setup_network_share NFS; }

configure_network_shares() {
    local nfs_package=nfs-utils
    [[ "${POE_BACKEND:-pacman}" != apt ]] || nfs_package=nfs-common
    ui_heading "Network shares"

    echo "Choose which network shares to configure:"
    echo
    echo "  [0] None"
    echo "  [1] SMB only"
    echo "  [2] NFS only"
    echo "  [3] SMB and NFS"
    echo

    local choice

    SMB_ACTION="not selected"
    NFS_ACTION="not selected"
    NETWORK_SHARES_ACTION="not selected"

    while true; do
        ui_prompt choice "Select an option [0-3]: " || { NETWORK_SHARES_ACTION="cancelled"; return 0; }

        case "$choice" in
            0|"")
                info "Network share setup skipped."
                NETWORK_SHARES_ACTION="skipped"
                return 0
                ;;
            1)
                ensure_command_dependencies mount.cifs:cifs-utils findmnt:util-linux timeout:coreutils
                setup_smb_share
                NETWORK_SHARES_ACTION="completed"
                return 0
                ;;
            2)
                ensure_command_dependencies "mount.nfs:$nfs_package" findmnt:util-linux timeout:coreutils
                setup_nfs_share
                NETWORK_SHARES_ACTION="completed"
                return 0
                ;;
            3)
                ensure_command_dependencies mount.cifs:cifs-utils "mount.nfs:$nfs_package" findmnt:util-linux timeout:coreutils
                setup_smb_share
                setup_nfs_share
                NETWORK_SHARES_ACTION="completed"
                return 0
                ;;
            *)
                warning "Invalid choice. Please select 0, 1, 2 or 3."
                ;;
        esac
    done
}

# ============================================================

# 17. TAILSCALE

# ============================================================

configure_tailscale() {

    if package_was_skipped tailscale; then
        info "Tailscale service setup skipped because its app installation was cancelled."
        return 0
    fi

    echo

    info "Configuring Tailscale..."

    if pacman -Q tailscale &>/dev/null; then

        success "Tailscale package is installed."

    else

        info "Installing Tailscale..."

        if sudo pacman -S --needed --noconfirm tailscale; then

            success "Tailscale installed."

        else

            warning "Failed to install Tailscale."

            FAILED_PACKAGES+=("tailscale")

            return

        fi

    fi

    if systemctl is-enabled tailscaled &>/dev/null; then

        success "Tailscale service is already enabled."

    else

        info "Enabling Tailscale service..."

        if sudo systemctl enable tailscaled; then

            success "Tailscale service enabled."

        else

            warning "Failed to enable tailscaled."

            FAILED_PACKAGES+=("tailscaled-service")

            return

        fi

    fi

    if [[ "$POEDEPLOY_IN_CHROOT" == true ]]; then

        info "Chroot detected. tailscaled will start after reboot."

    elif systemctl is-active tailscaled &>/dev/null; then

        success "Tailscale service is already running."

    else

        info "Starting Tailscale service..."

        if sudo systemctl start tailscaled; then

            success "Tailscale service started."

        else

            warning "Failed to start tailscaled."

            FAILED_PACKAGES+=("tailscaled-service")

            return

        fi

    fi

    echo

    configure_tailscale_desktop

    info "Tailscale is installed and running."

    info "Login is managed by the user. If this machine is not authenticated, run:"

    echo

    echo "Run the following command when you are ready:"

    echo

    echo "    sudo tailscale up"

    echo

}

# ============================================================

# 18. OPTIONAL SECURE BOOT

# ============================================================

setup_secure_boot() {

    ui_heading "Secure Boot"

    ui_prompt answer "Configure Secure Boot with sbctl? [y/N]: " || { SECURE_BOOT_ACTION="cancelled"; return 0; }

    if [[ -z "$answer" || ! "$answer" =~ ^[Yy]$ ]]; then
        info "Secure Boot configuration skipped."
        SECURE_BOOT_ACTION="skipped"
        return 0
    fi

    if [[ ! -d /sys/firmware/efi ]]; then
        info "The system was not booted in UEFI mode. Secure Boot setup is unavailable."
        SECURE_BOOT_ACTION="not available (non-UEFI boot)"
        return 0
    fi

    if [[ "$BOOTLOADER" != "systemd-boot" ]]; then
        warning "Automated Secure Boot setup currently supports systemd-boot only."
        SECURE_BOOT_ACTION="not available for $BOOTLOADER"
        return 0
    fi

    if [[ "$UKI_ENABLED" != true ]]; then
        warning "No mkinitcpio UKI preset was detected. Secure Boot setup will not continue."
        SECURE_BOOT_ACTION="unavailable (UKI not configured)"
        return 0
    fi

    if [[ "$UKI_BOOTED" != true ]]; then
        warning "The configured UKI has not been verified as the current boot."
        warning "Reboot through the UKI entry and run PoeDeploy again before configuring Secure Boot."
        SECURE_BOOT_ACTION="waiting for verified UKI boot"
        return 0
    fi

    ensure_command_dependencies mkinitcpio:mkinitcpio

    if ! pacman -Q sbctl &>/dev/null; then
        info "Installing sbctl..."

        if [[ "${POE_BACKEND:-}" == pacman && "${POE_REPO_PREFLIGHT_DONE:-false}" != true ]]; then
            poedeploy_pacman_preflight sbctl || return 1
        fi
        if ! sudo pacman -S --needed --noconfirm sbctl; then
            warning "sbctl could not be installed."
            SECURE_BOOT_ACTION="sbctl installation failed"
            return 0
        fi
    fi

    local status_output
    status_output=$(LC_ALL=C sudo sbctl status 2>&1 || true)
    printf '%s\n' "$status_output"

    local setup_mode=false
    local keys_exist=false
    local created_keys=false

    if grep -Eq 'Setup Mode:.*Enabled' <<< "$status_output"; then
        setup_mode=true
    fi

    if sudo test -d /var/lib/sbctl/keys ||
       sudo test -d /usr/share/secureboot/keys; then
        keys_exist=true
    fi

    if [[ "$keys_exist" != true ]]; then
        echo
        warning "Creating Secure Boot keys changes the trust configuration used by this machine."
        warning "Do not continue unless you understand how to recover through the firmware setup."
        ui_prompt create_confirmation "Type CREATE to create new Secure Boot keys: " || return 0

        if [[ "$create_confirmation" != "CREATE" ]]; then
            info "Secure Boot key creation cancelled."
            SECURE_BOOT_ACTION="cancelled before key creation"
            return 0
        fi

        if ! sudo sbctl create-keys; then
            warning "Secure Boot key creation failed."
            SECURE_BOOT_ACTION="key creation failed"
            return 0
        fi

        keys_exist=true
        created_keys=true
    else
        success "Existing sbctl keys detected. No new keys will be created."
    fi

    status_output=$(LC_ALL=C sudo sbctl status 2>&1 || true)

    if grep -Eq 'Setup Mode:.*Enabled' <<< "$status_output"; then
        setup_mode=true
    else
        setup_mode=false
    fi

    if [[ "$setup_mode" == true ]]; then
        echo
        warning "The next step writes Secure Boot keys to firmware variables."
        warning "Microsoft certificates will be retained for Windows and signed option ROM compatibility."
        ui_prompt enroll_confirmation "Type ENROLL to enrol the keys with Microsoft certificates: " || return 0

        if [[ "$enroll_confirmation" != "ENROLL" ]]; then
            info "Firmware key enrollment cancelled. No EFI files will be signed."
            SECURE_BOOT_ACTION="cancelled before enrollment"
            return 0
        fi

        if ! sudo sbctl enroll-keys --microsoft; then
            warning "Secure Boot key enrollment failed."
            SECURE_BOOT_ACTION="key enrollment failed"
            return 0
        fi
    else
        warning "Firmware Setup Mode is not enabled. PoeDeploy will not attempt key enrollment."

        if [[ "$created_keys" == true ]]; then
            warning "The new keys are not enrolled, so PoeDeploy will not sign the boot chain with them."
            SECURE_BOOT_ACTION="keys created but not enrolled"
            return 0
        fi

        warning "Existing key files alone do not prove that these keys are enrolled in firmware."
        local enrolled_confirmation
        ui_prompt enrolled_confirmation "Have these exact sbctl keys already been enrolled in this machine? [y/N]: " || return 0
        if [[ ! "$enrolled_confirmation" =~ ^[Yy]$ ]]; then
            SECURE_BOOT_ACTION="keys created but not enrolled"
            return 0
        fi
    fi

    echo
    warning "Signing replaces or adds signatures on the systemd-boot and UKI files listed below."
    ui_prompt sign_confirmation "Type SIGN to build and sign the boot chain: " || return 0

    if [[ "$sign_confirmation" != "SIGN" ]]; then
        info "Secure Boot signing cancelled."
        SECURE_BOOT_ACTION="cancelled before signing"
        return 0
    fi

    info "Building all configured initramfs images and UKIs before signing..."

    if ! sudo mkinitcpio -P; then
        warning "UKI generation failed. Secure Boot signing was stopped."
        SECURE_BOOT_ACTION="UKI build failed"
        return 0
    fi

    if ! verify_uki_plymouth_setup; then
        warning "Secure Boot signing stopped because Plymouth is not correctly embedded in the UKI."
        warning "Rerun PoeDeploy and select Plymouth and Secure Boot together."
        SECURE_BOOT_ACTION="Plymouth/UKI verification failed"
        return 0
    fi

    local efi_files=()
    local -A seen_efi_files=()
    local efi_file active_loader esp

    if ! active_loader=$(run_boot_verification_check "Locating the active bootloader" bootctl --print-loader-path) ||
       ! esp=$(run_boot_verification_check "Locating the EFI partition" bootctl --print-esp-path) ||
       [[ "$esp" != /* || "$active_loader" != "${esp%/}"/EFI/* ]] ||
       [[ "$(sudo realpath -e -- "$active_loader")" != "$active_loader" ]] ||
       ! is_systemd_boot_binary "$active_loader"; then
        warning "Secure Boot signing stopped: the active systemd-boot loader could not be identified."
        SECURE_BOOT_ACTION="boot loader discovery failed"
        return 1
    fi
    efi_files+=("$active_loader")
    seen_efi_files["$active_loader"]=1

    while IFS= read -r efi_file; do
        if [[ "$efi_file" == */EFI/Linux/*.efi && ! -v "seen_efi_files[$efi_file]" ]] &&
           [[ "$(sudo realpath -e -- "$efi_file")" == "$efi_file" ]]; then
            efi_files+=("$efi_file")
            seen_efi_files["$efi_file"]=1
        fi
    done < <(get_configured_uki_paths)

    while IFS= read -r efi_file; do
        if [[ -n "$efi_file" && ! -v "seen_efi_files[$efi_file]" ]]; then
            efi_files+=("$efi_file")
            seen_efi_files["$efi_file"]=1
        fi
    done < <(
        find /usr/lib/systemd/boot/efi -maxdepth 1 -type f \
            -iname 'systemd-boot*.efi' -print 2>/dev/null || true
    )

    if [[ ${#efi_files[@]} -eq 0 ]]; then
        warning "No systemd-boot binaries or UKIs were found to sign."
        SECURE_BOOT_ACTION="no EFI files found"
        return 0
    fi

    local signing_failed=false

    for efi_file in "${efi_files[@]}"; do
        info "Registering and signing: $efi_file"

        if ! sudo sbctl sign -s -o "$efi_file" "$efi_file"; then
            warning "Failed to sign: $efi_file"
            signing_failed=true
        fi
    done

    echo
    info "Verifying Secure Boot signatures..."

    if verify_secure_boot_files "${efi_files[@]}"; then
        if [[ "$signing_failed" == true ]]; then
            SECURE_BOOT_ACTION="verification passed with earlier signing warnings"
        else
            SECURE_BOOT_ACTION="configured and verified"
        fi
        success "Secure Boot verification completed."
    else
        warning "sbctl verification reported unsigned or invalid EFI files."
        SECURE_BOOT_ACTION="verification failed"
        return 1
    fi
}

# ============================================================

# 19. FINAL SUMMARY

# ============================================================

summary_row() {
    printf '  %-18s %b\n' "${1}:" "$2"
}

show_final_summary() {
    check_graphical_environment

    ui_heading "Setup results"

    if [[ "${SELECTED_SETUP_MODULES[applications]:-false}" != true ]]; then
        info "Optional application installation was not selected."
    elif [[ ${#FAILED_PACKAGES[@]} -eq 0 && ${#SKIPPED_PACKAGES[@]} -eq 0 && ${#SELECTED_PACKAGES[@]} -gt 0 ]]; then
        success "All selected packages were installed successfully."
    elif [[ ${#FAILED_PACKAGES[@]} -gt 0 ]]; then
        warning "Some packages could not be installed:"
        echo
        for package in "${FAILED_PACKAGES[@]}"; do
            echo -e "  ${RED}✗${NC} $package"
        done
        echo
        warning "The failed packages can be installed manually later."
    fi

    if ((${#SKIPPED_PACKAGES[@]} > 0)); then
        warning "Packages skipped at your request:"
        printf '  - %s\n' "${SKIPPED_PACKAGES[@]}"
        info "Run PoeDeploy again, choose Choose sections, and select Optional applications to retry them."
    fi

    echo
    printf '%bYour system%b\n' "$UI_BOLD" "$NC"
    summary_row "Version" "$SCRIPT_VERSION"
    summary_row "GPU" "$GPU_VENDOR"
    summary_row "Bootloader" "$BOOTLOADER"
    summary_row "UKI" "$UKI_STATUS"
    summary_row "Root filesystem" "$ROOT_FILESYSTEM"
    echo

    if poedeploy_package_installed plymouth; then
        summary_row "Plymouth" "${GREEN}installed${NC}"
    else
        summary_row "Plymouth" "${RED}not installed${NC}"
    fi

    if poedeploy_package_installed timeshift; then
        summary_row "Timeshift" "${GREEN}installed${NC}"
    else
        summary_row "Timeshift" "${YELLOW}not installed${NC}"
    fi

    if [[ "${POE_BACKEND:-pacman}" == pacman ]]; then
        if command -v yay &>/dev/null; then
            summary_row "yay" "${GREEN}installed${NC}"
        else
            summary_row "yay" "${RED}not installed${NC}"
        fi
    fi

    summary_row "Hyprland" "$(format_status_change "$HYPRLAND_STATUS" "$HYPRLAND_INITIAL_STATUS")"
    summary_row "SDDM" "$(format_status_change "$SDDM_STATUS" "$SDDM_INITIAL_STATUS")"
    summary_row "SDDM now" "$SDDM_ACTIVE_STATUS"
    summary_row "ML4W SDDM theme" "$(format_status_change "$SDDM_THEME_STATUS" "$SDDM_THEME_INITIAL_STATUS")"

    echo
    printf '%bThis run%b\n' "$UI_BOLD" "$NC"
    summary_row "Mode" "$RUN_MODE"
    local module
    for module in "${PROCESSED_SETUP_MODULES[@]}"; do
        summary_row "Section visited" "${SETUP_MODULE_LABELS[$module]}"
    done
    summary_row "ML4W" "$ML4W_ACTION"
    summary_row "SDDM setup" "$SDDM_ACTION"
    summary_row "Applications" "$APPLICATIONS_ACTION"
    summary_row "Default browser" "$DEFAULT_BROWSER_ACTION"
    summary_row "UKI setup" "$UKI_ACTION"
    summary_row "SMB" "$SMB_ACTION"
    summary_row "NFS" "$NFS_ACTION"
    summary_row "Secure Boot setup" "$SECURE_BOOT_ACTION"
    summary_row "Signature check" "$SECURE_BOOT_VERIFY_STATUS"
    summary_row "Boot images" "$BOOT_IMAGE_ACTION"
    summary_row "Automatic signing" "$SECURE_BOOT_AUTOMATIC_ACTION"
    echo
}

show_secure_boot_next_steps() {
    case "$SECURE_BOOT_ACTION" in
        "keys created but not enrolled")
            warning "Secure Boot is not ready: the new keys have not been enrolled."
            info "Use your firmware's documented procedure to enter Secure Boot Setup Mode."
            info "Custom mode alone may not enable Setup Mode. Check with: sudo sbctl status"
            info "Boot Arch again, rerun PoeDeploy, choose Choose sections, and select only Secure Boot."
            info "Complete ENROLL and SIGN before enabling Secure Boot enforcement."
            ;;
        "waiting for verified UKI boot")
            info "Reboot through the UKI entry first, then rerun only the Secure Boot section."
            ;;
        "configured and verified")
            info "The listed boot files have been signed and individually verified. No full ESP scan is needed."
            info "With your keys enrolled and boot files verified, enable Secure Boot in firmware if needed."
            info "Boot the signed UKI and confirm that sudo sbctl status reports Secure Boot: Enabled."
            ;;
    esac
}

# ============================================================

# 20. MAIN

# ============================================================

run_setup_module() {
    if [[ "${POE_BACKEND:-pacman}" == apt ]]; then
        poedeploy_apt_stage "$1"
        return $?
    fi
    case "$1" in
        update) update_system ;;
        yay) wait_for_pacman_lock; install_yay ;;
        base) wait_for_pacman_lock; install_base_tools ;;
        gpu)
            ensure_command_dependencies lspci:pciutils
            detect_gpu
            wait_for_pacman_lock
            install_nvidia_driver
            ;;
        network) wait_for_pacman_lock; check_networkmanager ;;
        plymouth)
            ensure_command_dependencies gum:gum curl:curl jq:jq unzip:unzip file:file mkinitcpio:mkinitcpio objcopy:binutils
            wait_for_pacman_lock
            setup_plymouth
            ;;
        uki)
            ensure_command_dependencies curl:curl file:file mkinitcpio:mkinitcpio jq:jq
            setup_uki
            ;;
        timeshift) wait_for_pacman_lock; check_timeshift ;;
        ml4w) ensure_command_dependencies curl:curl; install_ml4w ;;
        sddm) wait_for_pacman_lock; choose_sddm_setup ;;
        fingerprint) setup_fingerprint ;;
        poedeck)
            wait_for_pacman_lock
            poedeploy_poedeck_flags
            install_bundled_dashboard_application PoeDeck poedeck --non-interactive \
                "${POEDECK_FLAGS[@]}"
            ;;
        applications)
            wait_for_pacman_lock
            install_selected_applications
            ;;
        browser) ensure_command_dependencies xdg-settings:xdg-utils xdg-mime:xdg-utils; select_default_browser ;;
        shares) configure_network_shares ;;
        tailscale) wait_for_pacman_lock; configure_tailscale ;;
        matebook_audio) setup_matebook_audio ;;
        secure_boot) ensure_command_dependencies objcopy:binutils jq:jq; wait_for_pacman_lock; setup_secure_boot ;;
        *) die "Unknown setup section: $1" ;;
    esac
}

PD_PERSIST_VARIABLES=(
    FAILED_PACKAGES SKIPPED_PACKAGES INSTALLED_PACKAGES SELECTED_PACKAGES SELECTED_APPS
    ML4W_ENABLED CONFIGURE_ML4W_SDDM DEFAULT_BROWSER_ACTION SECURE_BOOT_ACTION
    SECURE_BOOT_VERIFY_STATUS SECURE_BOOT_OTHER_FILES_WARNING SECURE_BOOT_AUTOMATIC_ACTION
    BOOT_IMAGE_ACTION VERIFIED_PLYMOUTH_UKIS UKI_ACTION GPU_VENDOR GPU_MODEL BOOTLOADER
    UKI_ENABLED UKI_BOOTED UKI_STATUS UKI_BOOT_ROOT UKI_SPLASH_PATH UKI_CMDLINE_WRITE_ATTEMPTED
    ROOT_FILESYSTEM HYPRLAND_STATUS SDDM_STATUS SDDM_ACTIVE_STATUS SDDM_THEME_STATUS
    HYPRLAND_INITIAL_STATUS SDDM_INITIAL_STATUS SDDM_ACTIVE_INITIAL_STATUS
    SDDM_THEME_INITIAL_STATUS ML4W_ACTION SDDM_ACTION APPLICATIONS_ACTION
    NETWORK_SHARES_ACTION SMB_ACTION NFS_ACTION PD_WARNING_COUNT PD_ERROR_COUNT
)

pd_save_child_state() {
    local destination="$1" name declaration temporary
    temporary="${destination}.new.$$"
    : >"$temporary"
    for name in "${PD_PERSIST_VARIABLES[@]}"; do
        declaration=$(declare -p "$name" 2>/dev/null) || continue
        declaration=${declaration/#declare -a /declare -ga }
        declaration=${declaration/#declare -A /declare -gA }
        declaration=${declaration/#declare -- /declare -g -- }
        printf '%s\n' "$declaration" >>"$temporary"
    done
    mv -f -- "$temporary" "$destination"
}

setup_module_needs_terminal() {
    # Keep every menu's context and confirmations together. Package-only stages
    # remain on the dashboard; their sudo and external tools use the same handoff.
    case "$1" in plymouth|uki|ml4w|sddm|sddm_theme|fingerprint|browser|shares|matebook_audio|poedeck|poedeck_power|secure_boot|nvidia) return 0 ;; *) return 1 ;; esac
}

run_dashboard_stage() {
    local module="$1" index="$2" label="$3" state_file="$PD_UI_DIR/module-state" status decision safe_skip=false
    case "$module" in fingerprint|applications|browser|shares|tailscale|matebook_audio) safe_skip=true ;; esac

    while true; do
        rm -f -- "$state_file" "$PD_UI_DIR/abort"
        ui_step_start "$index" "$label"
        (
            trap - EXIT INT TERM
            set -Eeuo pipefail
            if setup_module_needs_terminal "$module"; then
                ui_dashboard_pause
                PD_TERMINAL_OWNED=true
                # Do not call the stage as an if-condition: that disables Bash's
                # errexit throughout its functions and can hide real failures.
                run_setup_module "$module" </dev/tty >/dev/tty 2>&1
            else
                run_setup_module "$module"
            fi
            pd_save_child_state "$state_file"
        ) >>"$POEDEPLOY_LOG" 2>&1 </dev/tty &
        PD_TASK_PID=$!
        printf '%s\n' "$PD_TASK_PID" >"$PD_UI_DIR/task_pid"
        if wait "$PD_TASK_PID"; then status=0; else status=$?; fi
        PD_TASK_PID=""
        rm -f -- "$PD_UI_DIR/task_pid"
        # The worker may exit during a question, command failure, or Ctrl+C.
        # Its parent always completes the handoff before showing results.
        ui_dashboard_resume

        if [[ -r "$state_file" ]]; then
            # Contains only declare statements generated by this PoeDeploy process.
            # shellcheck source=/dev/null
            source "$state_file"
        fi
        if ((status == 0)); then
            ui_step_complete "$index"
            return 0
        fi
        ui_step_failed "$index" "$label failed with exit code $status"
        pd_log ERROR "$label failed with exit code $status"
        if [[ -e "$PD_UI_DIR/abort" ]]; then return 130; fi
        if ui_error_screen "$label" "$status" "$safe_skip"; then decision=0; else decision=$?; fi
        case "$decision" in
            10) continue ;;
            30) PD_STAGE_STATUS[$((index - 1))]=warning; PD_COMPLETED_STAGES="$index"; _pd_state_write; return 0 ;;
            *) return "$status" ;;
        esac
    done
}

run_selected_setup_modules() {
    local module current=0 total=0
    for module in "${SETUP_MODULE_IDS[@]}"; do
        if [[ "${SELECTED_SETUP_MODULES[$module]:-false}" == true ]]; then
            total=$((total + 1))
        fi
    done
    # Always use dependency order, even when the user selects in another order.
    for module in "${SETUP_MODULE_IDS[@]}"; do
        if [[ "${SELECTED_SETUP_MODULES[$module]:-false}" == true ]]; then
            current=$((current + 1))
            if [[ "${PD_UI_ACTIVE:-false}" == true ]]; then
                run_dashboard_stage "$module" "$current" "${SETUP_MODULE_LABELS[$module]}"
            else
                show_task_progress "$current" "$total" "${SETUP_MODULE_LABELS[$module]}"
                run_setup_module "$module"
            fi
            PROCESSED_SETUP_MODULES+=("$module")
        fi
    done
}

preview_interface() {
    local SCRIPT_VERSION="$SCRIPT_VERSION" RUN_MODE=selected
    local example_module=plymouth example_action='checking the installed boot theme'
    if [[ "${POE_BACKEND:-pacman}" == apt ]]; then
        example_module=timeshift
        example_action='checking the Timeshift package'
    fi
    local -A SELECTED_SETUP_MODULES=(["$example_module"]=true [applications]=true [shares]=true)
    if [[ -f "$SCRIPT_DIR/VERSION" ]]; then
        SCRIPT_VERSION=$(tr -d '[:space:]' < "$SCRIPT_DIR/VERSION")
    fi
    show_header
    ui_heading "Interface preview" "These are example screens. No setup tasks will run."
    printf '%s\n' \
        'What would you like to do?' \
        '' \
        '  1. Choose sections (Select specific setup tasks)' \
        '  2. Full setup (Go through all setup, with optional choices.)' \
        '  3. Exit'
    show_selected_setup_modules
    show_task_progress 1 3 "${SETUP_MODULE_LABELS[$example_module]}"
    info "Example: $example_action."
    printf '  Command output is written to the PoeDeploy log during a real run.\n'
    show_task_progress 2 3 'Optional applications'
    info "Example: installing an application you selected."
    show_task_progress 3 3 'SMB / NFS shares'
    info "Example: testing a share before saving it."
    ui_heading "Setup results"
    printf '  After a real run, this screen shows what finished, failed, or was skipped.\n'
    printf '  Preview finished. Your system has not been changed.\n\n'
}

poedeploy_prepare_arch_repositories() {
    if [[ "$RUN_MODE" == full ]]; then
        check_internet
    fi
    # Check mirrors without refreshing the live Pacman sync database. Keep the
    # existing full-upgrade and optional AUR workflows unchanged.
    local -a repo_packages=(bash)
    if [[ "${SELECTED_SETUP_MODULES[base]:-false}" == true ]]; then
        repo_packages+=("${ARCH_BASE_PACKAGES[@]}")
    fi
    if [[ "${SELECTED_SETUP_MODULES[yay]:-false}" == true ]] && ! command -v yay >/dev/null; then
        repo_packages+=(git base-devel)
    fi
    if [[ "${SELECTED_SETUP_MODULES[network]:-false}" == true ]] && ! pacman -Q networkmanager &>/dev/null; then
        repo_packages+=(networkmanager)
    fi
    if [[ "${SELECTED_SETUP_MODULES[timeshift]:-false}" == true ]] && ! pacman -Q timeshift &>/dev/null; then
        repo_packages+=(timeshift)
    fi
    if [[ "${SELECTED_SETUP_MODULES[plymouth]:-false}" == true ]] && ! pacman -Q plymouth &>/dev/null; then
        repo_packages+=(plymouth)
    fi
    # Keep local-only repair and verification runs usable without a network.
    # Package-heavy stages get a repository preflight before any work starts.
    local repo_stage needs_repo_check=false
    for repo_stage in update yay base gpu network plymouth timeshift ml4w sddm fingerprint poedeck applications tailscale matebook_audio; do
        if [[ "${SELECTED_SETUP_MODULES[$repo_stage]:-false}" == true ]]; then
            needs_repo_check=true
            break
        fi
    done
    if [[ "$needs_repo_check" == true ]]; then
        poedeploy_package_preflight "${repo_packages[@]}" || return 1
        POE_REPO_PREFLIGHT_DONE=true
    fi
}

main() {
    if [[ "${1:-}" == --install-dashboard ]]; then
        [[ -n "${2:-}" ]] || die "--install-dashboard requires poedeck."
        load_version
        check_not_root
        [[ "${POE_BACKEND:-pacman}" != pacman ]] || check_arch
        local dashboard_target="$2"
        validate_dashboard_update_target "$dashboard_target" || return $?
        pd_logger_init
        local dashboard_failures=${#FAILED_PACKAGES[@]}
        case "$dashboard_target" in
            poedeck)
                local -a flags=(--skip-deps --non-interactive)
                poedeploy_poedeck_flags
                flags+=("${POEDECK_FLAGS[@]}")
                install_bundled_dashboard_application "PoeDeck update" poedeck "${flags[@]}"
                ;;
            *) die "Unknown dashboard: $2" ;;
        esac
        (( ${#FAILED_PACKAGES[@]} == dashboard_failures ))
        return $?
    fi
    if [[ "${1:-}" == --preview ]]; then
        preview_interface
        return 0
    fi
    if [[ "${POE_BACKEND:-pacman}" == apt && "${1:-}" =~ ^(--plan|--help)$ ]]; then
        printf 'Detected %s (%s), package manager APT.\n' "$POE_OS_NAME" "$POE_OS_VERSION"
        printf '%s\n' 'Availability below uses the local package cache. Interactive setup refreshes it first.'
        poedeploy_apt_profile
        poedeploy_apt_show_capabilities
        return 0
    fi
    if [[ "${POE_BACKEND:-pacman}" == apt && $# != 0 ]]; then
        poedeploy_support_message "Unknown APT setup option: $1"
        return 1
    fi
    load_version
    show_header
    detect_chroot
    if [[ "${POE_BACKEND:-pacman}" == apt && ( $EUID == 0 || ! -t 0 ) ]]; then
        poedeploy_support_message 'Run interactively as a regular user.'
        return 1
    fi
    check_not_root
    if [[ "${POE_BACKEND:-pacman}" == apt ]]; then
        local refresh_answer
        ui_prompt refresh_answer "Refresh APT package indexes to discover available sections? [Y/n]: " || return 1
        [[ -z "$refresh_answer" || "$refresh_answer" =~ ^([Yy]|[Yy][Ee][Ss])$ ]] || return 0
        pd_logger_init
        poedeploy_package_preflight 2>&1 | tee -a "$POEDEPLOY_LOG" || return 1
        POE_REPO_PREFLIGHT_DONE=true
        poedeploy_apt_profile
        if (( ! ${#SETUP_MODULE_IDS[@]} )); then
            poedeploy_apt_show_capabilities
            poedeploy_support_message 'No compatible setup sections were found.'
            return 1
        fi
    else
        check_arch
        poedeploy_arch_menu_status
    fi

    local planning_complete=false planning_status
    if can_use_navigation_menu; then
        if interactive_plan; then
            planning_complete=true
        else
            planning_status=$?
            info "Setup cancelled before making system changes."
            [[ "$planning_status" != 130 ]] || return 130
            return 0
        fi
    else
        if ! choose_setup_modules; then
            info "Setup cancelled before making system changes."
            return 0
        fi
        show_selected_setup_modules
        confirm_start
    fi

    # Read-only assessment: no packages, services, splash files or presets change.
    ui_heading "Checking your system" "These checks help PoeDeploy understand your current setup."
    detect_gpu
    detect_bootloader
    if [[ "${POE_BACKEND:-pacman}" == apt ]]; then
        UKI_STATUS='APT boot integration unavailable'
        poedeploy_apt_show_capabilities
    else
        detect_uki
    fi
    detect_filesystem
    check_graphical_environment
    save_initial_graphical_status
    show_summary

    # Collect optional application choices before the static installation view
    # starts, so interactive planning never competes with background tasks.
    if [[ "$planning_complete" != true && "${SELECTED_SETUP_MODULES[applications]:-false}" == true ]]; then
        if [[ "${POE_BACKEND:-pacman}" == apt ]]; then
            poedeploy_apt_choose_applications
        else
            select_applications
        fi
    fi

    if poedeploy_poedeck_selected; then
        # Prepare in the parent shell so the APT pipeline and stage workers share the checkout.
        if ! command -v git >/dev/null; then
            poedeploy_package_install git || return 1
        fi
        trap poedeck_checkout_cleanup EXIT
        [[ -n "${POEDEPLOY_LOG:-}" ]] || pd_logger_init
        poedeck_prepare_checkout 2> >(tee -a "$POEDEPLOY_LOG" >&2) || return 1
    fi
    if [[ "${POE_BACKEND:-pacman}" == apt ]]; then
        poedeploy_apt_prepare_selection apply 2>&1 | tee -a "$POEDEPLOY_LOG" || return 1
    else
        poedeploy_prepare_arch_repositories || return 1
        [[ -n "${POEDEPLOY_LOG:-}" ]] || pd_logger_init
    fi
    local -a selected_stage_names=()
    local module
    for module in "${SETUP_MODULE_IDS[@]}"; do
        [[ "${SELECTED_SETUP_MODULES[$module]:-false}" != true ]] ||
            selected_stage_names+=("${SETUP_MODULE_LABELS[$module]}")
    done
    ui_progress_init "${selected_stage_names[@]}"
    ui_dashboard_start
    trap 'status=$?; ui_cleanup "$status"; exit "$status"' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    run_selected_setup_modules
    ui_complete
    ui_cleanup 0
    trap - EXIT INT TERM

    # Final result

    show_final_summary
    show_secure_boot_next_steps

    ui_heading "Finished"

    if [[ "$SECURE_BOOT_OTHER_FILES_WARNING" == true ]]; then

        warning "Setup completed with additional boot file signature warnings. Review the paths reported above."

    elif [[ ${#FAILED_PACKAGES[@]} -gt 0 ]]; then

        warning "Setup completed with some package failures."

    elif [[ ${#SKIPPED_PACKAGES[@]} -gt 0 ]]; then

        warning "Selected setup sections finished with some applications skipped."

    else

        success "PoeDeploy completed successfully."

    fi

    echo

    warning "A reboot is recommended."

    if [[ "$SDDM_ACTION" == "configured" ]]; then
        echo "SDDM is enabled and will start automatically after reboot."
    elif [[ "$SDDM_ACTION" == "skipped" ]]; then
        echo "SDDM configuration was skipped."
    fi

    echo

}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    # Keep Arch preview available for existing CI and development workflows.
    if poedeploy_detect_os; then
        main "$@"
    elif [[ "${1:-}" == --preview ]]; then
        preview_interface
    else
        poedeploy_support_message
        exit 1
    fi
fi
