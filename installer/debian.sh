#!/usr/bin/env bash
# APT profile. Package names are native to the enabled distribution archives.
declare -A APT_STAGE_PACKAGES=(
    [base]='git curl wget ca-certificates jq rsync unzip zip nano htop iproute2 bind9-dnsutils'
    [hyprland]='hyprland xdg-desktop-portal-hyprland xdg-desktop-portal-gtk kitty pipewire pipewire-pulse wireplumber'
    [timeshift]='timeshift'
    [zram]='zram-tools'
    [gpu]='libgl1-mesa-dri mesa-vulkan-drivers'
    [network]='network-manager'
    [sddm]='sddm'
    [shares]='cifs-utils nfs-common'
    [browser]='xdg-utils'
    [matebook_audio]='python3 alsa-tools'
)
declare -A APT_APPLICATIONS=(
    [VLC]=vlc [GIMP]=gimp [Audacity]=audacity [LibreOffice]=libreoffice
    [KeePassXC]=keepassxc [Thunderbird]=thunderbird [Krita]=krita
    [Firefox]=firefox-esr [OBS\ Studio]=obs-studio
    [7-Zip]=7zip [PowerTOP]=powertop [LocalSend]=localsend [Discord]=discord [Spotify]=spotify-client
    [Visual\ Studio\ Code]=code [Proton\ VPN]=proton-vpn-gtk-app
)
declare -A APT_FLATPAK_APPS=(
    [VLC]=org.videolan.VLC [GIMP]=org.gimp.GIMP [Audacity]=org.audacityteam.Audacity
    [LibreOffice]=org.libreoffice.LibreOffice [KeePassXC]=org.keepassxc.KeePassXC
    [Thunderbird]=org.mozilla.Thunderbird [Krita]=org.kde.krita
    [Firefox]=org.mozilla.firefox [OBS\ Studio]=com.obsproject.Studio
    [LocalSend]=org.localsend.localsend_app [Discord]=com.discordapp.Discord [Spotify]=com.spotify.Client
)
declare -A APT_APP_SNAPS=(
    [Firefox]=firefox [Spotify]=spotify [Visual\ Studio\ Code]=code [Proton\ VPN]=proton-vpn
)
declare -A APT_APP_SNAP_IDS=(
    [firefox]=3wdHCAVyZEmYsCMFDE9qt92UV8rC8Wdk [spotify]=pOBIoZ2LrCB3rDohMxoYGnbN14EHOgD7
    [code]=Ht0aUHi7ofh9Fbwh6m7jUN2pAy6kzBiu [proton-vpn]=NoX8G8xrkzhLxmilafpVl3RCJNsqOQiM
)
APT_UNAVAILABLE=()
APT_NVIDIA_DKMS_PACKAGES=(nvidia-driver nvidia-kernel-dkms nvidia-smi libnvidia-egl-wayland1 libnvidia-egl-gbm1)

poedeploy_apt_btrfs_root() {
    [[ "$(findmnt -n -o FSTYPE --target /)" == btrfs ]]
}

poedeploy_apt_initramfs_has_btrfs_tools() {
    lsinitramfs "/boot/initrd.img-$1" | awk '/(^|\/)fsck\.btrfs$/ { found = 1 } END { exit !found }'
}

poedeploy_apt_nvidia_has_modeset() {
    modinfo -k "$1" -p nvidia-current-drm | awk '/^modeset:/ { found = 1 } END { exit !found }'
}

poedeploy_apt_nvidia_kms_ready() {
    local kernel="$1" config="$2"
    [[ "$(cat /sys/module/nvidia_drm/parameters/modeset 2>/dev/null)" == Y ]] && return 0
    [[ -f "$config" && ! -L "$config" && "$(< "$config")" == 'options nvidia-current-drm modeset=1' ]] &&
        lsinitramfs "/boot/initrd.img-$kernel" |
        awk -v path="${config#/}" '$0 == path { found = 1 } END { exit !found }'
}

poedeploy_apt_repair_nvidia_initramfs() {
    local kernel config="${1:-/etc/modprobe.d/poedeploy-nvidia-kms.conf}"
    local btrfs=false kms=false
    [[ "${POE_OS_ID:-}" == kali || "${POE_OS_ID:-}" == debian ]] &&
        poedeploy_package_installed nvidia-driver &&
        command -v update-initramfs >/dev/null && command -v lsinitramfs >/dev/null || return 1
    kernel=$(uname -r) || return 1
    if poedeploy_apt_btrfs_root; then
        poedeploy_package_install btrfs-progs || return 1
        if ! poedeploy_apt_initramfs_has_btrfs_tools "$kernel"; then btrfs=true; fi
    fi
    if poedeploy_apt_nvidia_has_modeset "$kernel" 2>/dev/null &&
       ! poedeploy_apt_nvidia_kms_ready "$kernel" "$config"; then
        if [[ -e "$config" || -L "$config" ]]; then
            if [[ ! -f "$config" || -L "$config" || "$(< "$config")" != 'options nvidia-current-drm modeset=1' ]]; then
                warning "Review the existing NVIDIA configuration at $config before enabling modesetting."
                return 1
            fi
        else
            printf '%s\n' 'options nvidia-current-drm modeset=1' | sudo tee "$config" >/dev/null || return 1
        fi
        kms=true
    fi
    if [[ "$btrfs" == true || "$kms" == true ]]; then
        ui_set_operation "Rebuilding the initramfs for $kernel"
        sudo update-initramfs -u -k "$kernel" || return 1
        [[ "$btrfs" != true ]] || poedeploy_apt_initramfs_has_btrfs_tools "$kernel" ||
            { warning "The initramfs for $kernel is still missing fsck.btrfs. Review the log before rebooting."; return 1; }
        [[ "$kms" != true ]] || poedeploy_apt_nvidia_kms_ready "$kernel" "$config" ||
            { warning "The initramfs for $kernel is missing the NVIDIA modesetting configuration."; return 1; }
        if [[ "$kms" == true ]]; then info 'NVIDIA modesetting is configured for the next boot.'; fi
    fi
}

poedeploy_apt_nvidia_present() {
    lspci -Dn | awk '$2 ~ /^03[0-9a-f][0-9a-f]:$/ && $3 ~ /^10de:/ { found = 1 } END { exit !found }'
}

poedeploy_apt_install_nvidia() {
    local answer kernel driver recommendation
    local -a packages
    poedeploy_apt_nvidia_present || return 1
    if firmware_secure_boot_enabled; then
        warning 'Use your distribution’s NVIDIA installation and signing workflow with Secure Boot enabled.'
        return 1
    fi
    ui_prompt answer 'Install the distribution NVIDIA driver and switch from Nouveau at the next boot? [y/N]: ' || return 1
    [[ "$answer" =~ ^([Yy]|[Yy][Ee][Ss])$ ]] || return 0
    kernel=$(uname -r) || return 1
    packages=("linux-headers-$kernel")
    case "$POE_OS_ID" in
        kali|debian)
            if ! command -v update-initramfs >/dev/null || ! command -v lsinitramfs >/dev/null; then
                warning 'NVIDIA setup for this distribution requires initramfs-tools.'
                return 1
            fi
            poedeploy_package_install nvidia-detect || return 1
            recommendation=$(LC_ALL=C nvidia-detect) || return 1
            printf '%s\n' "$recommendation"
            if ! grep -Eq '^[[:space:]]*nvidia-driver[[:space:]]*$' <<< "$recommendation"; then
                warning 'The distribution did not recommend nvidia-driver for this GPU. Check its driver guidance.'
                return 1
            fi
            packages+=("${APT_NVIDIA_DKMS_PACKAGES[@]}")
            ;;
        ubuntu)
            poedeploy_package_install ubuntu-drivers-common || return 1
            recommendation=$(LC_ALL=C ubuntu-drivers devices) || return 1
            driver=$(awk '$1 == "driver" && $3 ~ /^nvidia-driver-[0-9]+(-open)?$/ && $NF == "recommended" { print $3 }' <<< "$recommendation" | sort -u)
            if [[ ! "$driver" =~ ^nvidia-driver-[0-9]+(-open)?$ ]]; then
                warning 'Ubuntu did not recommend one NVIDIA desktop driver for this GPU.'
                return 1
            fi
            packages+=("$driver")
            ;;
        *) return 1 ;;
    esac
    if poedeploy_apt_btrfs_root; then packages+=(btrfs-progs); fi
    poedeploy_package_install "${packages[@]}" || return 1
    if [[ "$POE_OS_ID" == ubuntu ]]; then
        modinfo -k "$kernel" -F filename nvidia_drm >/dev/null ||
            { warning "NVIDIA DRM module missing for $kernel. Review the log before rebooting."; return 1; }
    else
        poedeploy_apt_nvidia_has_modeset "$kernel" ||
            { warning "NVIDIA DRM module missing for $kernel. Review the log before rebooting."; return 1; }
        poedeploy_apt_repair_nvidia_initramfs || return 1
    fi
    if ! modprobe -c | awk '$1 == "blacklist" && $2 == "nouveau" { found = 1 } END { exit !found }'; then
        warning 'The installed driver did not provide a Nouveau blacklist. Review the log before rebooting.'
        return 1
    fi
    info 'NVIDIA is installed. Reboot when ready, then verify the loaded driver with nvidia-smi.'
}

poedeploy_apt_profile() {
    local module app package missing manager kernel
    local -a packages
    SETUP_MODULE_IDS=()
    APPLICATIONS=()
    APT_UNAVAILABLE=(
        'AUR is specific to Pacman. Fingerprint setup currently uses Arch packages.'
        'Plymouth theme changes, UKIs and Secure Boot are unavailable on APT while boot integration is unvalidated.'
        'System upgrades and third-party repositories are managed through your distribution.'
    )
    SETUP_MODULE_LABELS[hyprland]='Hyprland desktop packages'
    SETUP_MODULE_LABELS[zram]='Zram swap packages'
    SETUP_MODULE_LABELS[gpu]='Mesa graphics drivers'
    SETUP_MODULE_LABELS[nvidia]='Install the distribution NVIDIA driver'
    APT_STAGE_PACKAGES[nvidia]=''
    SETUP_MODULE_LABELS[nvidia_initramfs]='Repair NVIDIA modesetting and initramfs'
    APT_STAGE_PACKAGES[nvidia_initramfs]=''
    APT_STAGE_PACKAGES[timeshift]=timeshift
    if poedeploy_apt_btrfs_root; then
        APT_STAGE_PACKAGES[timeshift]+=' btrfs-progs'
        APT_STAGE_PACKAGES[nvidia_initramfs]='btrfs-progs'
    fi
    manager=$(poedeploy_apt_display_manager) || manager=unknown
    SETUP_MODULE_LABELS[sddm]='Use SDDM as the default login screen'
    [[ "$manager" == none ]] || SETUP_MODULE_LABELS[sddm]="Switch login screen from $manager to SDDM"
    SETUP_MODULE_LABELS[sddm_theme]='ML4W SDDM login theme'
    APT_STAGE_PACKAGES[sddm_theme]=$APT_ML4W_SDDM_PACKAGES
    SETUP_MODULE_LABELS[poedash]='PoeDeck desktop dashboard'
    SETUP_MODULE_LABELS[poedash_power]='PoeDeck automatic battery power profiles'
    APT_STAGE_PACKAGES[poedash]='' # Resolved from a pinned release only after selection.
    APT_STAGE_PACKAGES[poedash_power]=''
    if APT_STAGE_PACKAGES[ml4w]=$(poedeploy_ml4w_apt_packages) &&
       [[ "${XDG_CONFIG_HOME:-$HOME/.config}" == "$HOME/.config" ]]; then
        SETUP_MODULE_LABELS[ml4w]='ML4W stable desktop (APT preview)'
    else
        APT_STAGE_PACKAGES[ml4w]=''
        APT_UNAVAILABLE+=('ML4W preview requires Debian or Kali, Hyprland 0.57 or newer, and the default ~/.config location.')
    fi
    for module in base gpu nvidia nvidia_initramfs network ml4w hyprland timeshift zram sddm sddm_theme matebook_audio poedash poedash_power applications browser shares; do
        case "$module" in
            ml4w) [[ -n "${APT_STAGE_PACKAGES[ml4w]}" ]] || continue ;;
            nvidia)
                poedeploy_apt_nvidia_present 2>/dev/null || continue
                if firmware_secure_boot_enabled; then
                    APT_UNAVAILABLE+=('NVIDIA installation with Secure Boot enabled requires your distribution’s signing workflow.')
                    continue
                fi
                case "${POE_OS_ID:-}" in
                    kali|debian)
                        poedeploy_package_installed nvidia-driver && continue
                        if ! command -v update-initramfs >/dev/null || ! command -v lsinitramfs >/dev/null; then
                            APT_UNAVAILABLE+=('NVIDIA setup requires initramfs-tools.')
                            continue
                        fi
                        APT_STAGE_PACKAGES[nvidia]="nvidia-detect ${APT_NVIDIA_DKMS_PACKAGES[*]} linux-headers-$(uname -r)"
                        ;;
                    ubuntu)
                        if modinfo -k "$(uname -r)" -F filename nvidia_drm >/dev/null 2>&1; then continue; fi
                        APT_STAGE_PACKAGES[nvidia]="ubuntu-drivers-common linux-headers-$(uname -r)"
                        ;;
                    *) continue ;;
                esac
                if [[ -n "${APT_STAGE_PACKAGES[nvidia_initramfs]}" ]]; then
                    APT_STAGE_PACKAGES[nvidia]+=' btrfs-progs'
                fi ;;
            nvidia_initramfs)
                [[ "${POE_OS_ID:-}" == kali || "${POE_OS_ID:-}" == debian ]] &&
                    poedeploy_package_installed nvidia-driver || continue
                if ! command -v update-initramfs >/dev/null || ! command -v lsinitramfs >/dev/null; then
                    APT_UNAVAILABLE+=('NVIDIA initramfs repair requires initramfs-tools.')
                    continue
                fi
                kernel=$(uname -r) || continue
                if poedeploy_apt_nvidia_has_modeset "$kernel" 2>/dev/null &&
                   ! poedeploy_apt_nvidia_kms_ready "$kernel" /etc/modprobe.d/poedeploy-nvidia-kms.conf 2>/dev/null; then
                    :
                elif [[ -z "${APT_STAGE_PACKAGES[nvidia_initramfs]}" ]] ||
                    { poedeploy_package_installed btrfs-progs &&
                      poedeploy_apt_initramfs_has_btrfs_tools "$kernel" 2>/dev/null; }; then
                    continue
                fi ;;
            sddm_theme)
                if ! poedeploy_apt_sddm_theme_ready; then
                    APT_UNAVAILABLE+=('The ML4W login theme requires an installed Qt 6 SDDM greeter.')
                    continue
                fi ;;
            matebook_audio)
                if ! matebook_audio_product_matches || ! matebook_audio_subsystem_matches; then
                    APT_UNAVAILABLE+=('MateBook audio requires HKF-WXX with codec subsystem 0x19e53285.')
                    continue
                fi ;;
            poedash_power)
                poedeploy_apt_battery_present || continue
                if ! poedeploy_apt_power_backend; then
                    APT_UNAVAILABLE+=('PoeDeck battery policy needs a supported power manager without conflicts.')
                    continue
                fi ;;
        esac
        if [[ "$module" == sddm ]]; then
            case "$manager" in
                sddm) continue ;;
                unknown) APT_UNAVAILABLE+=('Cannot determine the current display manager.'); continue ;;
            esac
        fi
        if [[ "$module" == hyprland ]] && command -v Hyprland >/dev/null; then
            if poedeploy_apt_can_seed_hyprland; then
                SETUP_MODULE_LABELS[hyprland]='Create the default Hyprland configuration'
                SETUP_MODULE_IDS+=("$module")
            fi
            continue
        fi
        read -ra packages <<< "${APT_STAGE_PACKAGES[$module]:-}"
        if missing=$(poedeploy_apt_missing_packages "${packages[@]}" 2>/dev/null); then
            case "$module" in
                base|gpu|hyprland|timeshift|zram|network) [[ -n "$missing" ]] || continue ;;
            esac
            SETUP_MODULE_IDS+=("$module")
        else
            APT_UNAVAILABLE+=("${SETUP_MODULE_LABELS[$module]} requires packages absent from your enabled APT repositories.")
        fi
    done
    for app in "${!APT_APPLICATIONS[@]}"; do
        package=${APT_APPLICATIONS[$app]}
        if [[ "$package" == @poedash ]]; then
            packages=() # Optional release dependencies are checked after selection.
        else
            local app_id="${APT_FLATPAK_APPS[$app]:-}" snap_name="${APT_APP_SNAPS[$app]:-}" label
            poedeploy_package_installed "$package" && continue
            if [[ -n "$app_id" ]] && command -v flatpak >/dev/null &&
               flatpak info "$app_id" >/dev/null 2>&1; then
                continue
            fi
            if [[ -n "$snap_name" ]] && command -v snap >/dev/null &&
               timeout 10 snap list "$snap_name" >/dev/null 2>&1; then
                continue
            fi
            mapfile -t packages < <(poedeploy_apt_app_packages "$package")
            if poedeploy_apt_app_source_allowed "$package" &&
               poedeploy_apt_missing_packages "${packages[@]}" >/dev/null 2>&1; then
                label="$app (APT)"
                APPLICATIONS[$label]=$package
            elif [[ -n "$app_id" ]] && poedeploy_flatpak_available "$app_id"; then
                label="$app (Flathub)"
                APPLICATIONS[$label]="flatpak:$app_id"
            elif [[ -n "$snap_name" ]] && poedeploy_app_snap_available "$snap_name"; then
                label="$app (Snap)"
                if [[ "$snap_name" == code ]]; then label="$app (Snap, classic)"; fi
                APPLICATIONS[$label]="snap:$snap_name"
            elif poedeploy_apt_vendor_spec "$package" >/dev/null &&
                 poedeploy_apt_missing_packages curl ca-certificates gpg >/dev/null 2>&1; then
                APPLICATIONS["$app (enable vendor APT repository)"]="vendor:$package"
            elif [[ "$package" == localsend ]] &&
                 poedeploy_apt_missing_packages flatpak >/dev/null 2>&1; then
                APPLICATIONS['LocalSend (enable Flathub)']='enable-flathub:org.localsend.localsend_app'
            elif [[ "$package" == code ]]; then
                APT_UNAVAILABLE+=('Visual Studio Code requires the official Microsoft APT repository or a working Snap service. Setup: https://code.visualstudio.com/docs/setup/linux')
            elif [[ "$package" == spotify-client ]]; then
                APT_UNAVAILABLE+=('Spotify requires its APT repository, a user-level Flathub remote, or a working Snap service. Setup: https://www.spotify.com/download/linux/')
            else
                APT_UNAVAILABLE+=("$app has no available package from its supported sources.")
            fi
            continue
        fi
        if poedeploy_apt_missing_packages "${packages[@]}" >/dev/null 2>&1; then
            APPLICATIONS[$app]=$package
        else
            APT_UNAVAILABLE+=("$app requires packages absent from your enabled APT repositories.")
        fi
    done
    if (( ! ${#APPLICATIONS[@]} )); then
        local -a filtered=()
        for module in "${SETUP_MODULE_IDS[@]}"; do
            [[ "$module" == applications ]] || filtered+=("$module")
        done
        SETUP_MODULE_IDS=("${filtered[@]}")
    fi
}

poedeploy_flatpak_available() {
    local app_id="$1" remotes
    command -v flatpak >/dev/null || return 1
    remotes=$(timeout 10 flatpak remotes --user --columns=name,url) || return 1
    awk '$1 == "flathub" && $2 ~ /^https:\/\/(dl\.)?flathub\.org\/repo\/?$/ { found=1 } END { exit !found }' <<< "$remotes" ||
        return 1
    timeout 15 flatpak remote-info --user flathub "$app_id//stable" >/dev/null 2>&1
}

poedeploy_app_snap_available() {
    local name="$1" metadata id="${APT_APP_SNAP_IDS[$1]:-}"
    [[ -n "$id" ]] || return 1
    command -v snap >/dev/null && [[ -S /run/snapd.socket ]] || return 1
    metadata=$(LC_ALL=C timeout 15 snap info "$name") || return 1
    awk -v id="$id" -v name="$name" '
        $1 == "snap-id:" && $2 == id { trusted=1 }
        $1 == "latest/stable:" && NF >= 3 && $2 != "–" && $2 != "-" && $2 != "↑" &&
            (name != "code" || $NF == "classic") { stable=1 }
        END { exit !(trusted && stable) }
    ' <<< "$metadata"
}

poedeploy_apt_app_packages() {
    printf '%s\n' "$1"
    if [[ "$1" == proton-vpn-gtk-app ]]; then
        printf '%s\n' network-manager gnome-keyring
    fi
}

poedeploy_apt_app_source_allowed() {
    [[ "$1" == code ]] || return 0
    poedeploy_apt_candidate_from code https://packages.microsoft.com/repos/code main
}

poedeploy_apt_candidate_from() {
    local package="$1" expected_uri="$2" component="$3" candidate sources
    candidate=$(LC_ALL=C apt-cache policy "$package" | awk '$1 == "Candidate:" { print $2; exit }') || return 1
    [[ -n "$candidate" && "$candidate" != '(none)' ]] || return 1
    sources=$(LC_ALL=C apt-cache madison "$package") || return 1
    awk -F '|' -v candidate="$candidate" -v uri="$expected_uri" -v suite="stable/$component" '
        {
            gsub(/^[ \t]+|[ \t]+$/, "", $2)
            if ($2 != candidate) next
            gsub(/^[ \t]+|[ \t]+$/, "", $3)
            split($3, source, /[ \t]+/)
            sub(/\/$/, "", source[1])
            if (source[1] == uri && source[2] == suite && source[4] == "Packages")
                official = 1
            else
                other = 1
        }
        END { exit !(official && !other) }
    ' <<< "$sources"
}

poedeploy_apt_vendor_spec() {
    local arch
    case "$1" in code|spotify-client|proton-vpn-gtk-app) ;; *) return 1 ;; esac
    arch=$(dpkg --print-architecture) || return 1
    case "$1:$arch" in
        code:amd64|code:arm64|code:armhf)
            printf '%s\n' 'https://packages.microsoft.com/repos/code main https://packages.microsoft.com/keys/microsoft.asc BC528686B50D79E339D3721CEB3E94ADBE1229CF' ;;
        spotify-client:amd64)
            printf '%s\n' 'https://repository.spotify.com non-free https://download.spotify.com/debian/pubkey_5384CE82BA52C83A.asc E1096BCBFF6D418796DE78515384CE82BA52C83A' ;;
        proton-vpn-gtk-app:amd64|proton-vpn-gtk-app:arm64)
            printf '%s\n' 'https://repo.protonvpn.com/debian main https://repo.protonvpn.com/debian/public_key.asc 84B0D3492C76C9C6F5873C18EDA3E22630349F1C' ;;
        *) return 1 ;;
    esac
}

poedeploy_apt_install_vendor_app() (
    local package="$1" answer arch spec uri component key_url fingerprint actual existing workspace
    local apt_root="${2:-/etc/apt}"
    local source keyring added_source=false added_key=false keep=false
    local -a packages
    spec=$(poedeploy_apt_vendor_spec "$package") || return 1
    read -r uri component key_url fingerprint <<< "$spec"
    arch=$(dpkg --print-architecture) || return 1
    ui_prompt answer "Enable $uri to install $package? [y/N]: " || return 1
    [[ "$answer" =~ ^([Yy]|[Yy][Ee][Ss])$ ]] || return 10
    existing=$(LC_ALL=C apt-get --print-uris update) || return 1
    if grep -Fq "${uri#https://}/dists/" <<< "$existing"; then
        poedeploy_repo_error "The $uri repository is already configured. Review its package availability before retrying."
        return 1
    fi
    source="$apt_root/sources.list.d/poedeploy-$package.list"
    keyring="$apt_root/keyrings/poedeploy-$package.gpg"
    if [[ -e "$source" || -L "$source" || -e "$keyring" || -L "$keyring" ]]; then
        poedeploy_repo_error "Review existing PoeDeploy repository files for $package before retrying."
        return 1
    fi
    poedeploy_package_install curl ca-certificates gpg || return 1
    workspace=$(mktemp -d -t poedeploy-app-repository-XXXXXXXX) || return 1
    trap '
        if [[ "$keep" == false ]]; then
            if [[ "$added_source" == true ]]; then sudo rm -f -- "$source"; fi
            if [[ "$added_key" == true ]]; then sudo rm -f -- "$keyring"; fi
        fi
        rm -rf -- "$workspace"
    ' EXIT
    curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
        --connect-timeout 10 --max-time 30 -o "$workspace/key.asc" "$key_url" || return 1
    actual=$(gpg --homedir "$workspace" --batch --show-keys --with-colons "$workspace/key.asc" |
        awk -F: '$1 == "pub" { primary=1 } $1 == "fpr" && primary { print $10; primary=0 }') || return 1
    if [[ "$actual" != "$fingerprint" ]]; then
        poedeploy_repo_error "The repository key fingerprint for $package did not match."
        return 1
    fi
    gpg --homedir "$workspace" --batch --dearmor -o "$workspace/key.gpg" "$workspace/key.asc" || return 1
    sudo mkdir -p "$apt_root/keyrings" || return 1
    sudo sh -c 'set -C; umask 022; cat > "$1"' sh "$keyring" < "$workspace/key.gpg" || return 1
    added_key=true
    printf 'deb [arch=%s signed-by=%s] %s stable %s\n' "$arch" "$keyring" "$uri" "$component" |
        sudo sh -c 'set -C; umask 022; cat > "$1"' sh "$source" || return 1
    added_source=true
    poedeploy_apt_refresh_indexes || return 1
    poedeploy_apt_candidate_from "$package" "$uri" "$component" ||
        { poedeploy_repo_error "The verified repository did not provide the selected candidate for $package."; return 1; }
    mapfile -t packages < <(poedeploy_apt_app_packages "$package")
    keep=true
    poedeploy_package_install "${packages[@]}"
)

poedeploy_apt_enable_localsend_flathub() {
    local answer
    ui_prompt answer 'Enable user-level Flathub and install LocalSend? [y/N]: ' || return 1
    [[ "$answer" =~ ^([Yy]|[Yy][Ee][Ss])$ ]] || return 10
    poedeploy_package_install flatpak || return 1
    flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo ||
        return 1
    poedeploy_flatpak_available org.localsend.localsend_app ||
        { poedeploy_repo_error 'The user-level Flathub remote could not resolve LocalSend.'; return 1; }
    flatpak install --user --noninteractive flathub org.localsend.localsend_app//stable
}

poedeploy_apt_poedash_flags() {
    local config="${XDG_CONFIG_HOME:-$HOME/.config}/hypr/hyprland.lua" version
    APT_POEDASH_FLAGS=(--no-start)
    if [[ -f "$config" && -O "$config" ]] &&
       version=$(Hyprland --version 2>/dev/null) &&
       [[ "$version" =~ Hyprland[[:space:]]+v?([0-9]+)\.([0-9]+) ]] &&
       (( 10#${BASH_REMATCH[1]} > 0 || 10#${BASH_REMATCH[2]} >= 55 )); then
        APT_POEDASH_FLAGS+=(--hyprland-config "$config")
    else
        APT_POEDASH_FLAGS+=(--no-integrate)
    fi
}

poedeploy_apt_can_seed_hyprland() {
    local config_dir="${1:-${XDG_CONFIG_HOME:-$HOME/.config}/hypr}"
    local example="${2:-/usr/share/hypr/hyprland.lua}"
    [[ -f "$example" && ! -L "$config_dir" &&
       ! -e "$config_dir/hyprland.lua" && ! -L "$config_dir/hyprland.lua" &&
       ! -e "$config_dir/hyprland.conf" && ! -L "$config_dir/hyprland.conf" ]]
}

poedeploy_apt_seed_hyprland() (
    local config_dir="${1:-${XDG_CONFIG_HOME:-$HOME/.config}/hypr}"
    local example="${2:-/usr/share/hypr/hyprland.lua}" staged
    poedeploy_apt_can_seed_hyprland "$config_dir" "$example" || return 0
    mkdir -p -- "$config_dir" || return 1
    staged=$(mktemp -- "$config_dir/.poedeploy-hyprland.XXXXXXXX") || return 1
    trap 'rm -f -- "$staged"' EXIT
    cat -- "$example" > "$staged" || return 1
    if ! ln -- "$staged" "$config_dir/hyprland.lua"; then return 1; fi
    info 'Created the distribution default Hyprland Lua configuration.'
)

poedeploy_apt_battery_present() {
    local supply
    for supply in "${1:-/sys/class/power_supply}"/*; do
        [[ -r "$supply/type" && "$(< "$supply/type")" == Battery ]] || continue
        [[ ! -r "$supply/scope" || "$(< "$supply/scope")" != Device ]] || continue
        [[ ! -r "$supply/present" || "$(< "$supply/present")" == 1 ]] && return 0
    done
    return 1
}

poedeploy_apt_power_backend() {
    local package
    for package in tlp auto-cpufreq; do
        if poedeploy_package_installed "$package" || systemctl is-active --quiet "$package.service"; then
            return 1
        fi
    done
    APT_STAGE_PACKAGES[poedash_power]=''
    if command -v powerprofilesctl >/dev/null || command -v tuned-adm >/dev/null ||
       poedeploy_package_installed tuned; then
        return 0
    fi
    APT_STAGE_PACKAGES[poedash_power]='power-profiles-daemon'
}

poedeploy_apt_install_poedash() {
    local -a packages name_flags=()
    local manifest
    poedeck_prepare_release || return 1
    manifest=$(poedeploy_poedash_apt_packages) || return 1
    mapfile -t packages <<< "$manifest"
    poedeploy_package_install "${packages[@]}" || return 1
    poedeploy_apt_poedash_flags
    [[ "$POEDASH_NAME" == PoeDeck ]] || name_flags=(--name "$POEDASH_NAME")
    install_bundled_dashboard_application PoeDeck poedash --skip-deps --non-interactive \
        "${name_flags[@]}" "${APT_POEDASH_FLAGS[@]}"
    [[ "${FAILED_PACKAGES[*]}" != *PoeDeck* ]] || return 1
    if [[ " ${APT_POEDASH_FLAGS[*]} " == *' --no-integrate '* ]]; then
        info 'Automatic startup requires Hyprland 0.55+ and a user-owned Lua configuration.'
        info 'Start PoeDeck from a Wayland session with ~/.local/bin/poedeck start.'
    else
        info 'PoeDeck is configured to start at the next Hyprland login.'
    fi
}

poedeploy_apt_enable_poedash_power() {
    local answer script="${XDG_CONFIG_HOME:-$HOME/.config}/poedeck/scripts/power-control.py"
    if [[ ! -r "$script" ]]; then
        warning 'Select the PoeDeck desktop dashboard section before enabling battery profiles.'
        return 1
    fi
    poedeploy_apt_battery_present && poedeploy_apt_power_backend || return 1
    ui_prompt answer 'Enable PoeDeck automatic battery power profiles? [y/N]: ' || return 1
    [[ "$answer" =~ ^([Yy]|[Yy][Ee][Ss])$ ]] || return 0
    if [[ -n "${APT_STAGE_PACKAGES[poedash_power]}" ]]; then
        poedeploy_package_install power-profiles-daemon || return 1
    fi
    /usr/bin/python3 "$script" enable
}

poedeploy_apt_display_manager() {
    local config="${1:-/etc/X11/default-display-manager}"
    local service="${2:-/etc/systemd/system/display-manager.service}" manager target
    if [[ -L "$service" ]]; then
        target=$(readlink -f -- "$service") || return 1
        [[ -f "$target" && "${target##*/}" =~ ^[a-zA-Z0-9_.-]+\.service$ ]] || return 1
        manager=${target##*/}
        printf '%s\n' "${manager%.service}"
        return 0
    fi
    [[ ! -e "$service" ]] || return 1
    if [[ ! -e "$config" && ! -L "$config" ]]; then
        printf '%s\n' none
        return 0
    fi
    [[ -r "$config" ]] || return 1
    manager=$(< "$config")
    [[ "$manager" =~ ^/[a-zA-Z0-9._/-]+$ ]] || return 1
    printf '%s\n' "${manager##*/}"
}

# Simulate an APT transaction that may require explicit removal consent.
poedeploy_apt_plan_with_removals() {
    local plan
    (( $# )) || return 0
    poedeploy_apt_packages_available "$@" || return 1
    plan=$(LC_ALL=C sudo apt-get -s --no-install-recommends install -- "$@") || return 1
    if grep -Eq '^(Remv|Purg) (lightdm|sddm)([ :]|$)' <<< "$plan"; then
        poedeploy_repo_error 'The APT transaction would remove an installed login manager.'
        return 1
    fi
    if grep -Eq '^(Inst|Conf|Remv|Purg) (grub[^ :]*|shim[^ :]*|systemd-boot[^ :]*|linux-image[^ :]*|linux-base|mokutil|efibootmgr|fwupd[^ :]*|initramfs-tools[^ :]*|dracut[^ :]*)([ :]|$)' <<< "$plan"; then
        poedeploy_repo_error 'The APT transaction includes boot packages. Resolve that transaction separately before using PoeDeploy.'
        return 1
    fi
    printf '%s\n' "$plan"
}

poedeploy_apt_sddm_install_plan() {
    poedeploy_apt_plan_with_removals sddm
}

poedeploy_apt_setup_sddm() {
    local manager answer
    manager=$(poedeploy_apt_display_manager) || return 1
    [[ "$manager" != sddm ]] || return 0
    info "Current default login screen: $manager"
    ui_prompt answer 'Use SDDM as the default login screen? [y/N]: ' || return 1
    if [[ ! "$answer" =~ ^([Yy]|[Yy][Ee][Ss])$ ]]; then
        SDDM_ACTION=skipped
        return 0
    fi
    if ! poedeploy_package_installed sddm; then
        local plan
        plan=$(poedeploy_apt_sddm_install_plan) || return 1
        if grep -Eq '^(Remv|Purg) ' <<< "$plan"; then
            info 'APT needs to remove packages to install SDDM. Review the changes and confirm in APT to proceed.'
            # APT displays the actual transaction before asking for confirmation.
            sudo apt-get -o APT::Get::Assume-Yes=false -o APT::Get::Trivial-Only=false \
                --no-install-recommends install -- sddm || return 1
        else
            poedeploy_package_install sddm || return 1
        fi
    fi
    if [[ "$(poedeploy_apt_display_manager)" == lightdm ]]; then
        info 'Setting SDDM as the default login screen for the next boot.'
        sudo systemctl enable --force sddm.service || return 1
        printf '%s\n' /usr/bin/sddm | sudo tee /etc/X11/default-display-manager >/dev/null || return 1
        printf '%s\n' 'sddm shared/default-x-display-manager select sddm' |
            sudo debconf-set-selections || return 1
    elif [[ "$(poedeploy_apt_display_manager)" != sddm ]]; then
        info 'Select sddm in the distribution dialog.'
        sudo dpkg-reconfigure --frontend=dialog sddm || return 1
    fi
    if [[ "$(poedeploy_apt_display_manager)" != sddm ]]; then
        warning 'SDDM is installed, but the boot-time display manager did not change.'
        SDDM_ACTION='default login screen unchanged'
        return 0
    fi
    SDDM_ACTION='SDDM selected as default'
}

# Print the requested packages that still need to be installed. A missing
# downloadable candidate makes the entire component unavailable.
poedeploy_apt_missing_packages() {
    local package
    for package in "$@"; do
        poedeploy_package_installed "$package" && continue
        poedeploy_apt_packages_available "$package" || return 1
        printf '%s\n' "$package"
    done
    return 0
}

poedeploy_apt_prepare_selection() {
    local action="${1:-check}" module package missing
    local -a packages=() stage_packages=() transaction=()
    local -A seen=()
    if [[ "${SELECTED_SETUP_MODULES[poedash]:-false}" == true || " ${SELECTED_PACKAGES[*]} " == *' @poedash '* ]]; then
        poedeck_prepare_release || return 1
        local manifest
        manifest=$(poedeploy_poedash_apt_packages) || return 1
        APT_STAGE_PACKAGES[poedash]=$(paste -sd ' ' <<< "$manifest")
    fi
    if [[ "${SELECTED_SETUP_MODULES[poedash_power]:-false}" == true &&
          "${SELECTED_SETUP_MODULES[poedash]:-false}" != true &&
          ! -r "${XDG_CONFIG_HOME:-$HOME/.config}/poedeck/scripts/power-control.py" ]]; then
        poedeploy_repo_error 'Select the PoeDeck desktop dashboard together with automatic battery profiles.'
        return 1
    fi
    for module in "${SETUP_MODULE_IDS[@]}"; do
        [[ "${SELECTED_SETUP_MODULES[$module]:-false}" == true ]] || continue
        if [[ "$module" == hyprland ]] && command -v Hyprland >/dev/null; then continue; fi
        read -ra stage_packages <<< "${APT_STAGE_PACKAGES[$module]:-}"
        if [[ "$module" == ml4w ]]; then
            mapfile -t stage_packages < <(poedeploy_ml4w_apt_selected_packages "${stage_packages[@]}")
        fi
        packages+=("${stage_packages[@]}")
    done
    if [[ "${SELECTED_SETUP_MODULES[applications]:-false}" == true ]]; then
        for package in "${SELECTED_PACKAGES[@]}"; do
            if [[ "$package" == @poedash ]]; then
                read -ra stage_packages <<< "${APT_STAGE_PACKAGES[poedash]}"
                packages+=("${stage_packages[@]}")
            elif [[ "$package" == flatpak:* ]]; then
                poedeploy_flatpak_available "${package#flatpak:}" ||
                    { poedeploy_repo_error "Flathub cannot resolve ${package#flatpak:}."; return 1; }
            elif [[ "$package" == snap:* ]]; then
                poedeploy_app_snap_available "${package#snap:}" ||
                    { poedeploy_repo_error "The verified ${package#snap:} snap is unavailable."; return 1; }
            elif [[ "$package" == vendor:* ]]; then
                poedeploy_apt_vendor_spec "${package#vendor:}" >/dev/null || return 1
                packages+=(curl ca-certificates gpg)
            elif [[ "$package" == enable-flathub:org.localsend.localsend_app ]]; then
                packages+=(flatpak)
            else
                poedeploy_apt_app_source_allowed "$package" ||
                    { poedeploy_repo_error 'The VS Code candidate no longer comes solely from Microsoft’s APT repository.'; return 1; }
                mapfile -t stage_packages < <(poedeploy_apt_app_packages "$package")
                packages+=("${stage_packages[@]}")
            fi
        done
    fi
    missing=$(poedeploy_apt_missing_packages "${packages[@]}") || return 1
    if [[ -n "$missing" ]]; then
        while IFS= read -r package; do
            [[ -z "${seen[$package]:-}" ]] || continue
            seen[$package]=1
            transaction+=("$package")
        done <<< "$missing"
    fi
    if [[ "$action" == apply ]]; then
        poedeploy_apt_apply_selection "${transaction[@]}"
    else
        poedeploy_apt_plan_with_removals "${transaction[@]}"
    fi
}

poedeploy_apt_apply_selection() {
    local plan manager
    local -a options=(-y --no-remove)
    (( $# )) || return 0
    printf 'Shared APT selection: %s\n' "$*"
    plan=$(poedeploy_apt_plan_with_removals "$@") || return 1
    if grep -Eq '^(Remv|Purg) ' <<< "$plan"; then
        if [[ ! -t 0 ]]; then
            poedeploy_repo_error 'An interactive terminal is required to confirm APT removals.'
            return 1
        fi
        info 'Review the shared APT changes and confirm any removals to proceed.'
        options=(-o APT::Get::Assume-Yes=false -o APT::Get::Trivial-Only=false)
    fi
    if [[ " $* " == *' sddm '* ]]; then
        manager=$(poedeploy_apt_display_manager) || return 1
        if [[ "$manager" != none && "$manager" != sddm ]]; then
            printf 'sddm shared/default-x-display-manager select %s\n' "$manager" |
                sudo debconf-set-selections || return 1
        fi
    fi
    if [[ " $* " == *' code '* ]]; then
        printf '%s\n' 'code code/add-microsoft-repo boolean false' |
            sudo debconf-set-selections || return 1
    fi
    sudo env DEBIAN_FRONTEND=noninteractive apt-get "${options[@]}" --no-install-recommends install -- "$@"
}

poedeploy_apt_enable_xfce_tap_to_click() {
    local event name safe_name property desktop="${XDG_CURRENT_DESKTOP:-}"
    [[ "${XDG_SESSION_TYPE:-}" == x11 && ":${desktop,,}:" == *:xfce:* ]] || return 0
    command -v xfconf-query >/dev/null && command -v udevadm >/dev/null || return 0

    for event in /sys/class/input/event*; do
        [[ -r "$event/device/name" ]] || continue
        udevadm info --query=property --path="$event" 2>/dev/null |
            grep -Fx 'ID_INPUT_TOUCHPAD=1' >/dev/null || continue
        IFS= read -r name <"$event/device/name" || continue
        # Match XFCE’s device key and X Input property naming.
        safe_name=$(printf '%s' "$name" | LC_ALL=C tr ' ' '_' | LC_ALL=C tr -cd 'a-zA-Z0-9_-')
        [[ -n "$safe_name" ]] || continue
        property="/$safe_name/Properties/libinput_Tapping_Enabled"
        xfconf-query -c pointers -p "$property" >/dev/null 2>&1 && continue
        if xfconf-query -c pointers -p "$property" -n -t int -s 1; then
            info "Enabled tap-to-click for $name."
        else
            warning "Could not enable tap-to-click for $name."
        fi
    done
}

poedeploy_apt_stage() {
    local module="$1" package status
    local -a packages
    case "$module" in
        applications)
            if (( ! ${#SELECTED_PACKAGES[@]} )); then
                APPLICATIONS_ACTION='none selected'
                return 0
            fi
            for package in "${SELECTED_PACKAGES[@]}"; do
                if [[ "$package" == @poedash ]]; then
                    poedeploy_apt_install_poedash || return 1
                elif [[ "$package" == flatpak:* ]]; then
                    poedeploy_flatpak_available "${package#flatpak:}" || return 1
                    flatpak install --user --noninteractive flathub "${package#flatpak:}//stable" || return 1
                    INSTALLED_PACKAGES+=("${package#flatpak:}")
                elif [[ "$package" == snap:* ]]; then
                    local snap_name="${package#snap:}"
                    local -a snap_options=(--channel=latest/stable)
                    poedeploy_app_snap_available "$snap_name" || return 1
                    if [[ "$snap_name" == code ]]; then snap_options+=(--classic); fi
                    sudo snap install "${snap_options[@]}" "$snap_name" || return 1
                    INSTALLED_PACKAGES+=("$snap_name")
                elif [[ "$package" == vendor:* ]]; then
                    if poedeploy_apt_install_vendor_app "${package#vendor:}"; then
                        INSTALLED_PACKAGES+=("${package#vendor:}")
                    else
                        status=$?
                        [[ "$status" == 10 ]] || return "$status"
                    fi
                elif [[ "$package" == enable-flathub:org.localsend.localsend_app ]]; then
                    if poedeploy_apt_enable_localsend_flathub; then
                        INSTALLED_PACKAGES+=(org.localsend.localsend_app)
                    else
                        status=$?
                        [[ "$status" == 10 ]] || return "$status"
                    fi
                else
                    poedeploy_apt_app_source_allowed "$package" ||
                        { poedeploy_repo_error 'The VS Code candidate no longer comes solely from Microsoft’s APT repository.'; return 1; }
                    mapfile -t packages < <(poedeploy_apt_app_packages "$package")
                    poedeploy_package_install "${packages[@]}" || return 1
                    INSTALLED_PACKAGES+=("$package")
                fi
            done
            APPLICATIONS_ACTION="${#INSTALLED_PACKAGES[@]} installed or already present"
            ;;
        sddm) poedeploy_apt_setup_sddm ;;
        sddm_theme) poedeploy_apt_install_sddm_theme ;;
        nvidia) poedeploy_apt_install_nvidia ;;
        nvidia_initramfs) poedeploy_apt_repair_nvidia_initramfs ;;
        hyprland)
            if ! command -v Hyprland >/dev/null; then
                read -ra packages <<< "${APT_STAGE_PACKAGES[hyprland]}"
                poedeploy_package_install "${packages[@]}" || return 1
            fi
            poedeploy_apt_seed_hyprland
            ;;
        ml4w) poedeploy_setup_ml4w_apt ;;
        matebook_audio) setup_matebook_audio ;;
        poedash) poedeploy_apt_install_poedash ;;
        poedash_power) poedeploy_apt_enable_poedash_power ;;
        browser) ensure_command_dependencies xdg-settings:xdg-utils && select_default_browser ;;
        shares) configure_network_shares ;;
        *)
            read -ra packages <<< "${APT_STAGE_PACKAGES[$module]:-}"
            (( ${#packages[@]} )) || return 1
            poedeploy_package_install "${packages[@]}" || return 1
            case "$module" in
                base) poedeploy_apt_enable_xfce_tap_to_click ;;
                timeshift) info 'Open Timeshift to choose a snapshot filesystem and mode.' ;;
                gpu) info 'Mesa packages are installed. Kernel drivers and firmware remain managed by your distribution.' ;;
                network) info 'Review NetworkManager connections before moving interfaces from an existing network service.' ;;
            esac
            ;;
    esac
}

poedeploy_poedash_apt_packages() {
    [[ -n "${POEDECK_RELEASE_DIR:-}" && -r "$POEDECK_RELEASE_DIR/apt-packages.txt" ]] || {
        poedeploy_repo_error 'Prepare the PoeDeck release before checking dependencies.'; return 1;
    }
    cat "$POEDECK_RELEASE_DIR/apt-packages.txt"
}

poedeploy_apt_show_capabilities() {
    local module
    printf '\nAvailable APT sections\n'
    for module in "${SETUP_MODULE_IDS[@]}"; do
        printf '  - %s\n' "${SETUP_MODULE_LABELS[$module]}"
    done
    if (( ${#APPLICATIONS[@]} )); then
        printf '\nAvailable optional applications\n'
        printf '  - %s\n' "${!APPLICATIONS[@]}" | LC_ALL=C sort
    fi
    printf '\nUnavailable on this system\n'
    printf '  - %s\n' "${APT_UNAVAILABLE[@]}"
}

poedeploy_apt_choose_applications() {
    local app answer
    local -a names=()
    mapfile -t names < <(printf '%s\n' "${!APPLICATIONS[@]}" | sort)
    for app in "${names[@]}"; do
        ui_prompt answer "Install $app? [y/N]: " || return 1
        if [[ "$answer" =~ ^([Yy]|[Yy][Ee][Ss])$ ]]; then
            SELECTED_APPS+=("$app")
            SELECTED_PACKAGES+=("${APPLICATIONS[$app]}")
        fi
    done
}
