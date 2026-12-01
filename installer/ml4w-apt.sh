#!/usr/bin/env bash
# ML4W stable desktop configuration and native APT dependencies.
ML4W_APT_PROFILE=https://raw.githubusercontent.com/mylinuxforwork/dotfiles/main/hyprland-dotfiles-stable.dotinst
ML4W_APT_REPO=https://github.com/mylinuxforwork/dotfiles.git
ML4W_APT_AWWW=https://codeberg.org/LGFae/awww

poedeploy_ml4w_apt_packages() {
    local version network_applet=network-manager-applet walker_packages=""
    case "${POE_OS_ID:-}" in
        kali|debian) ;;
        *) return 1 ;;
    esac
    if ! poedeploy_package_installed "$network_applet" &&
       ! poedeploy_apt_packages_available "$network_applet" >/dev/null 2>&1; then
        network_applet=network-manager-gnome
    fi
    # ML4W's Lua configuration uses Hyprland 0.57 APIs.
    if command -v Hyprland >/dev/null; then
        version=$(Hyprland --version 2>/dev/null) || return 1
        [[ "$version" =~ Hyprland[[:space:]]+v?([0-9]+\.[0-9]+\.[0-9]+) ]] || return 1
        version=${BASH_REMATCH[1]}
    else
        version=$(LC_ALL=C apt-cache policy hyprland | awk '/Candidate:/ && !found {print $2; found=1}')
    fi
    [[ "$version" =~ ^[0-9] ]] && dpkg --compare-versions "$version" ge 0.57.0 || return 1
    if poedeploy_ml4w_walker_supported; then
        walker_packages='libgtk-4-1 libgtk4-layer-shell0 libpoppler-glib8t64'
    fi
    printf '%s\n' "hyprland hyprland-guiutils hypridle hyprlock hyprpicker hyprsunset hyprpolkitagent xdg-desktop-portal-hyprland xdg-desktop-portal-gtk kitty gum jq rsync nwg-look nwg-displays fastfetch pipx python3-gi python3-cairo python3-gi-cairo gir1.2-gtk-4.0 gir1.2-adw-1 libglib2.0-bin gsettings-desktop-schemas fontconfig fonts-jetbrains-mono waybar quickshell rofi sway-notification-center $network_applet wl-clipboard cliphist grim slurp xdg-user-dirs brightnessctl pavucontrol imagemagick libnotify-bin fonts-font-awesome qml6-module-qt5compat-graphicaleffects qml6-module-qt-labs-folderlistmodel qml6-module-qtquick-controls qml6-module-qtquick-layouts qml6-module-qtquick-effects qml6-module-qtquick-shapes git curl ca-certificates python3 lua5.4 cargo build-essential pkg-config libssl-dev liblz4-dev libwayland-dev ${walker_packages}"
}

poedeploy_ml4w_apt_install_plan() {
    local missing
    missing=$(poedeploy_apt_missing_packages "$@") || return 1
    [[ -n "$missing" ]] || return 0
    local -a packages
    mapfile -t packages <<< "$missing"
    poedeploy_apt_plan_with_removals "${packages[@]}"
}

poedeploy_ml4w_apt_install_packages() {
    local plan
    plan=$(poedeploy_ml4w_apt_install_plan "$@") || return 1
    if ! grep -Eq '^(Remv|Purg) ' <<< "$plan"; then
        poedeploy_package_install "$@"
        return $?
    fi
    if [[ ! -t 0 ]]; then
        poedeploy_repo_error 'ML4W requires an interactive terminal to confirm APT removals.'
        return 1
    fi

    local missing
    local -a packages
    missing=$(poedeploy_apt_missing_packages "$@") || return 1
    [[ -n "$missing" ]] || return 0
    mapfile -t packages <<< "$missing"
    info 'APT needs to remove packages to install ML4W. Review the changes and confirm in APT to proceed.'
    sudo apt-get -o APT::Get::Assume-Yes=false -o APT::Get::Trivial-Only=false \
        --no-install-recommends install -- "${packages[@]}" </dev/tty >/dev/tty 2>&1
}

poedeploy_ml4w_apt_selected_packages() {
    local theme_package
    printf '%s\n' "$@"
    for theme_package in unzip bibata-cursor-theme breeze-icon-theme papirus-icon-theme adwaita-icon-theme-legacy arc-theme; do
        if poedeploy_apt_packages_available "$theme_package" >/dev/null 2>&1; then
            printf '%s\n' "$theme_package"
        fi
    done
    if [[ "${POE_OS_ID:-}" == kali ]] &&
       poedeploy_apt_packages_available adw-gtk3-kali >/dev/null 2>&1; then
        printf '%s\n' adw-gtk3-kali
    fi
}

poedeploy_setup_ml4w_apt() {
    local answer package_list
    [[ -r "$SCRIPT_DIR/installer/ml4w-apt.py" ]] ||
        { warning 'The ML4W deploy helper is missing from this checkout. Restart from a complete checkout.'; return 1; }
    local -a packages base_packages
    package_list=$(poedeploy_ml4w_apt_packages) || return 1
    read -ra base_packages <<< "$package_list"
    mapfile -t packages < <(poedeploy_ml4w_apt_selected_packages "${base_packages[@]}")
    [[ "${XDG_CONFIG_HOME:-$HOME/.config}" == "$HOME/.config" ]] ||
        { warning 'This ML4W release requires the default ~/.config location.'; return 1; }
    info 'Install the current stable ML4W desktop configuration and build Matugen and awww from upstream sources.'
    info 'This setup includes ML4W Settings, HyprMod, the Dock, Overview and App Switcher.'
    info 'Walker is used when supported. Rofi is available as a fallback.'
    info 'Existing desktop configuration will be backed up. The login manager and APT sources are untouched.'
    ui_prompt answer 'Apply current stable ML4W for this user? [Y/n]: ' || return 1
    if [[ -n "$answer" && ! "$answer" =~ ^([Yy]|[Yy][Ee][Ss])$ ]]; then
        ML4W_ACTION=skipped
        return 0
    fi
    if [[ -n "${POEDEPLOY_LOG:-}" ]]; then
        poedeploy_deploy_ml4w_apt "${packages[@]}" 2>&1 | tee -a -- "$POEDEPLOY_LOG" || return 1
    else
        poedeploy_deploy_ml4w_apt "${packages[@]}" || return 1
    fi
    ML4W_ENABLED=true
    ML4W_ACTION='Stable ML4W APT desktop preview installed'
}

poedeploy_deploy_ml4w_apt() (
    local workspace tag refs commit ref object
    workspace=$(mktemp -d -t poedeploy-ml4w-apt-XXXXXXXX) || return 1
    trap 'rm -rf -- "$workspace"' EXIT

    ui_set_operation 'Resolving the current ML4W stable release'
    poedeploy_ml4w_download "$ML4W_APT_PROFILE" "$workspace/profile.json" || return 1
    tag=$(poedeploy_ml4w_profile_tag "$workspace/profile.json") || return 1
    info "ML4W upstream stable release: $tag"
    if ! command -v git >/dev/null; then
        poedeploy_package_install git || return 1
    fi
    refs=$(GIT_TERMINAL_PROMPT=0 timeout 30 git ls-remote --exit-code --tags "$ML4W_APT_REPO" \
        "refs/tags/$tag" "refs/tags/$tag^{}") || return 1
    while read -r object ref; do
        case "$ref" in
            "refs/tags/$tag^{}") commit=$object; break ;;
            "refs/tags/$tag") commit=$object ;;
        esac
    done <<< "$refs"
    [[ "${commit:-}" =~ ^[0-9a-f]{40}$ ]] || return 1
    ui_set_operation "Downloading ML4W $tag ($commit)"
    poedeploy_ml4w_download "https://codeload.github.com/mylinuxforwork/dotfiles/tar.gz/$commit" \
        "$workspace/ml4w.tar.gz" || return 1

    local tools="$HOME/.config/ml4w/poedeploy-bin"
    poedeploy_ml4w_apt_install_packages "$@" || return 1
    if ! poedeploy_ml4w_install_nerd_font "$workspace"; then
        warning 'JetBrainsMono Nerd Font could not be installed. Kitty can use the APT JetBrains Mono font.'
    fi
    if poedeploy_ml4w_tools_match "$tools"; then
        info 'Reusing the installed ML4W Matugen and awww tools.'
    else
        local source_tag
        source_tag=$(GIT_TERMINAL_PROMPT=0 timeout 30 git ls-remote --exit-code "$ML4W_APT_AWWW" refs/tags/v0.12.1) || return 1
        [[ "${source_tag%%[[:space:]]*}" == f66e12a76dbc4c669b2f1375f78bce49f5b19d66 ]] ||
            { warning 'The awww upstream tag differs from the reviewed version.'; return 1; }
        ui_set_operation 'Building Matugen 4.2.0'
        cargo install --locked --root "$workspace/tools" --version '=4.2.0' matugen || return 1
        ui_set_operation 'Building awww 0.12.1'
        cargo install --locked --root "$workspace/tools" --git "$ML4W_APT_AWWW" --tag v0.12.1 awww awww-daemon || return 1
        tools="$workspace/tools/bin"
        poedeploy_ml4w_tools_match "$tools" || return 1
    fi

    ui_set_operation 'Installing ML4W Dotfiles Settings'
    GIT_TERMINAL_PROMPT=0 timeout 90 git clone --depth=1 \
        https://github.com/mylinuxforwork/ml4w-dotfiles-settings.git "$workspace/settings" || return 1
    [[ -f "$workspace/settings/lib/quickshell/shell.qml" ]] ||
        { warning 'The upstream ML4W Settings profile is missing shell.qml.'; return 1; }
    make -C "$workspace/settings" install || return 1
    [[ -r "$HOME/.local/share/ml4w-dotfiles-settings/quickshell/shell.qml" ]] || return 1

    ui_set_operation 'Installing HyprMod for this user'
    if ! poedeploy_ml4w_install_hyprmod; then
        warning 'HyprMod installation failed. Continuing with the ML4W desktop. Review the installer output to retry HyprMod.'
    fi

    ui_set_operation 'Installing ML4W desktop add-ons'
    poedeploy_ml4w_install_addon quickshell-overview Shanu-Kumawat/quickshell-overview shell.qml || return 1
    poedeploy_ml4w_install_addon hypr-app-switcher anshifmonz/hypr-app-switcher shell.qml || return 1
    poedeploy_ml4w_install_addon ml4w-dock mylinuxforwork/ml4w-dock bin/ml4w-dock ml4w-dock || return 1
    poedeploy_ml4w_install_addon ml4w-powermenu mylinuxforwork/ml4w-powermenu bin/ml4w-powermenu ml4w-powermenu || return 1

    local walker_ready=false
    if poedeploy_ml4w_walker_supported; then
        ui_set_operation 'Installing Walker and Elephant for this user'
        if poedeploy_ml4w_download https://raw.githubusercontent.com/mylinuxforwork/ml4w-walker/main/install.sh \
                "$workspace/walker-install.sh" &&
           bash -n "$workspace/walker-install.sh" &&
           bash "$workspace/walker-install.sh" --no-deps --binaries --providers desktopapplications,menus,clipboard &&
           [[ -x "$HOME/.local/bin/walker" && -x "$HOME/.local/bin/elephant" &&
              -x "$HOME/.local/bin/ml4w-walker" ]]; then
            walker_ready=true
        else
            warning 'Walker installation failed. ML4W will use Rofi.'
        fi
    else
        info 'Walker release binaries or their runtime libraries are unavailable. ML4W will use Rofi.'
    fi

    local kora_ready=false
    if /usr/bin/python3 "$SCRIPT_DIR/installer/kora-icons.py"; then
        kora_ready=true
    fi
    ui_set_operation 'Backing up and applying ML4W desktop configuration'
    POEDEPLOY_KORA_READY="$kora_ready" /usr/bin/python3 "$SCRIPT_DIR/installer/ml4w-apt.py" "$workspace/ml4w.tar.gz" "$tools" "$tag" "$commit" "$walker_ready" || return 1
    local dashboard_root="${XDG_CONFIG_HOME:-$HOME/.config}/poedeck"
    if [[ -f "$dashboard_root/scripts/dashboard-control.py" && -f "$dashboard_root/scripts/start.sh" ]]; then
        /usr/bin/python3 "$dashboard_root/scripts/dashboard-control.py" \
            --root "$dashboard_root" quickshell ||
            warning 'Could not restore the PoeDeck control in the ML4W QuickShell bar.'
    fi
    printf '%s\n' 'ML4W configuration installed. Select Hyprland at your next login.'
)

poedeploy_ml4w_install_nerd_font() {
    local workspace="$1" archive="$1/JetBrainsMono.zip"
    local destination="${XDG_DATA_HOME:-$HOME/.local/share}/fonts/poedeploy-jetbrains-mono"
    if [[ "$(fc-match -f '%{family}' 'JetBrainsMono Nerd Font')" == 'JetBrainsMono Nerd Font' ]]; then
        return 0
    fi
    command -v unzip >/dev/null || return 1
    ui_set_operation 'Installing the ML4W Kitty font'
    poedeploy_ml4w_download 'https://github.com/ryanoasis/nerd-fonts/releases/download/v3.4.0/JetBrainsMono.zip' "$archive" || return 1
    unzip -joq "$archive" 'JetBrainsMonoNerdFont-*.ttf' -d "$workspace/nerd-font" || return 1
    install -d -- "$destination" || return 1
    install -m 0644 -- "$workspace"/nerd-font/JetBrainsMonoNerdFont-*.ttf "$destination/" || return 1
    fc-cache -f "$destination"
}

poedeploy_ml4w_install_hyprmod() {
    local launcher="${PIPX_BIN_DIR:-$HOME/.local/bin}/hyprmod"
    command -v hyprmod >/dev/null && return 0
    if [[ ! -x "$launcher" ]]; then
        # pip reuses the APT-provided PyGObject and Pycairo in this environment.
        # Older pipx releases only have the pip backend and lack this flag.
        local help
        local -a backend=()
        help=$(pipx install --help) || return 1
        [[ "$help" != *--backend* ]] || backend=(--backend pip)
        pipx install "${backend[@]}" --python /usr/bin/python3 --system-site-packages \
            git+https://github.com/BlueManCZ/hyprmod.git || return 1
    fi
    "$launcher" --install
}

poedeploy_ml4w_walker_supported() {
    local glibc
    [[ "$(uname -m)" == x86_64 ]] || return 1
    glibc=$(getconf GNU_LIBC_VERSION) || return 1
    dpkg --compare-versions "${glibc#glibc }" ge 2.39 || return 1
    poedeploy_apt_missing_packages libgtk-4-1 libgtk4-layer-shell0 libpoppler-glib8t64 >/dev/null 2>&1
}

poedeploy_ml4w_install_addon() (
    local name="$1" repo="$2" entry="$3" launcher="${4:-}"
    local share="$HOME/.local/share" bin="$HOME/.local/bin" destination incoming backup
    destination="$share/$name"
    if [[ ! -f "$destination/$entry" ]]; then
        mkdir -p -- "$share" || return 1
        incoming=$(mktemp -d -- "$share/.poedeploy-$name-XXXXXXXX") || return 1
        trap 'rm -rf -- "$incoming"' EXIT
        GIT_TERMINAL_PROMPT=0 timeout 90 git clone --depth=1 "https://github.com/$repo.git" "$incoming" || return 1
        [[ -f "$incoming/$entry" ]] || { warning "Missing $name entry: $entry"; return 1; }
        if [[ -e "$destination" || -L "$destination" ]]; then
            backup=$(mktemp -d -- "$share/.poedeploy-$name-backup-XXXXXXXX") || return 1
            mv -T -- "$destination" "$backup/$name" || return 1
        fi
        if ! mv -T -- "$incoming" "$destination"; then
            if [[ -n "${backup:-}" ]]; then mv -T -- "$backup/$name" "$destination"; fi
            return 1
        fi
    fi
    if [[ -n "$launcher" ]]; then
        [[ -x "$destination/$entry" ]] || return 1
        mkdir -p -- "$bin" || return 1
        if [[ ! -e "$bin/$launcher" && ! -L "$bin/$launcher" ]]; then
            ln -sT -- "$destination/$entry" "$bin/$launcher" || return 1
        elif [[ ! -x "$bin/$launcher" ]]; then
            warning "Existing launcher $bin/$launcher blocks $name installation."
            return 1
        fi
    fi
    info "$name is available."
)

poedeploy_ml4w_tools_match() {
    local directory="$1" tool expected version
    for tool in matugen awww awww-daemon; do
        expected=0.12.1
        [[ "$tool" != matugen ]] || expected=4.2.0
        [[ -f "$directory/$tool" && -O "$directory/$tool" && -x "$directory/$tool" ]] || return 1
        version=$(timeout 5 "$directory/$tool" --version) || return 1
        [[ "$version" == "$tool $expected" ]] || return 1
    done
}

poedeploy_ml4w_download() {
    curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
        --connect-timeout 15 --max-time 180 --retry 2 -o "$2" "$1"
}

poedeploy_ml4w_profile_tag() {
    /usr/bin/python3 "$SCRIPT_DIR/installer/ml4w-apt.py" --profile "$1"
}
