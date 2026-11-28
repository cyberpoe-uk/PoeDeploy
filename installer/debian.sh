#!/usr/bin/env bash
# Called only after automatic distribution detection in poedeploy.sh.
poedeploy_debian_main() {
    local option="${1:-}" answer stage package
    local -a selected=() packages=()
    local -A seen=()
    case "$option" in
        --plan|--preview|--help)
            printf '%s\n' 'Debian-family preview (APT): base utilities, Hyprland, Timeshift, zram.' 'No bootloader, EFI, Secure Boot or partition operations. PoeDash and ML4W automation are not yet enabled.'
            return 0 ;;
        '') ;;
        *) poedeploy_support_message "Option $option is not supported on the APT backend."; return 1 ;;
    esac
    [[ $# == 0 && $EUID != 0 && -t 0 ]] ||
        { poedeploy_support_message 'Run interactively as a regular user.'; return 1; }
    command -v sudo >/dev/null ||
        { poedeploy_support_message 'sudo is required.'; return 1; }
    printf 'Detected: %s (APT preview)\n' "$POE_OS_NAME"
    printf '%s\n' 'Keep the existing desktop as a fallback. No explicit EFI changes are made.' 'PoeDash, ML4W, GPU and boot automation are not yet supported.'
    for stage in base hyprland timeshift zram; do
        read -r -p "Install $stage? [y/N] " answer || return 1
        [[ "$answer" =~ ^([Yy]|[Yy][Ee][Ss])$ ]] || continue
        selected+=("$stage")
        case "$stage" in
            base) packages+=(git curl wget ca-certificates jq rsync unzip zip nano htop network-manager iproute2 dnsutils cifs-utils nfs-common) ;;
            hyprland) packages+=(hyprland xdg-desktop-portal-hyprland xdg-desktop-portal-gtk kitty pipewire pipewire-pulse wireplumber) ;;
            timeshift) packages+=(timeshift btrfs-progs) ;;
            zram) packages+=(zram-tools) ;;
        esac
    done
    (( ${#selected[@]} )) || { echo 'No changes selected.'; return 0; }
    local -a unique=()
    for package in "${packages[@]}"; do
        [[ -z "${seen[$package]:-}" ]] || continue
        unique+=("$package")
        seen[$package]=1
    done
    printf 'Selected packages: %s\n' "${unique[*]}"
    read -r -p 'Refresh repository metadata and validate all selected packages? [y/N] ' answer || return 1
    [[ "$answer" =~ ^([Yy]|[Yy][Ee][Ss])$ ]] || return 0
    poedeploy_apt_preflight "${unique[@]}" || return 1
    read -r -p 'Apply the validated package transaction? [y/N] ' answer || return 1
    [[ "$answer" =~ ^([Yy]|[Yy][Ee][Ss])$ ]] || return 0
    sudo apt-get --no-remove install "${unique[@]}" ||
        { poedeploy_support_message 'APT installation failed. See the transaction output.'; return 1; }
    printf '%s\n' 'Selected packages installed. Review desktop and service configuration manually.'
    if [[ -n "${seen[timeshift]:-}" ]]; then
        findmnt -n -o FSTYPE,FSROOT / || true
        echo 'Verify Btrfs subvolumes and select only this OS filesystem before enabling Timeshift.'
    fi
    if [[ -n "${seen[zram-tools]:-}" ]]; then
        echo 'Check zram with swapon --show. Hibernation is not configured.'
    fi
}
