#!/usr/bin/env bash
# Theme source and greeter settings match the Arch ML4W setup.
APT_ML4W_SDDM_PACKAGES='git ca-certificates libqt6svg6 qt6-svg-plugins qt6-image-formats-plugins qml6-module-qtquick qml6-module-qtquick-controls qml6-module-qtquick-layouts qml6-module-qtquick-effects qml6-module-qtquick-window qml6-module-qtquick-virtualkeyboard qml6-module-qtmultimedia'

poedeploy_apt_sddm_theme_ready() {
    poedeploy_package_installed sddm && command -v sddm-greeter-qt6 >/dev/null
}

poedeploy_apt_sddm_theme_assets() {
    local source="$1"
    [[ -f "$source/Main.qml" && -f "$source/configs/ml4w.conf" &&
       -d "$source/components" && -r "$source/metadata.desktop" ]] || return 1
    grep -Fxq 'QtVersion=6' "$source/metadata.desktop" &&
        grep -Fxq 'ConfigFile=configs/ml4w.conf' "$source/metadata.desktop"
}

poedeploy_apt_sddm_theme_config() {
    cat <<'CONFIG'
[Theme]
Current=ml4w

[General]
InputMethod=qtvirtualkeyboard
GreeterEnvironment=QML2_IMPORT_PATH=/usr/share/sddm/themes/ml4w/components/,QT_IM_MODULE=qtvirtualkeyboard
CONFIG
}

poedeploy_apt_sddm_theme_conflict() {
    local config="$1"
    [[ -f "$config" ]] || return 1
    awk '
        /^[[:space:]]*\[/ { theme = ($0 ~ /^[[:space:]]*\[Theme\][[:space:]]*$/) }
        theme && /^[[:space:]]*(Current|ThemeDir)[[:space:]]*=/ {
            split($0, field, "=")
            gsub(/^[[:space:]]+|[[:space:]]+$/, "", field[1])
            gsub(/^[[:space:]]+|[[:space:]]+$/, "", field[2])
            if ((field[1] == "Current" && field[2] != "ml4w") ||
                (field[1] == "ThemeDir" && field[2] != "/usr/share/sddm/themes"))
                conflict = 1
        }
        END {exit !conflict}
    ' "$config"
}

poedeploy_apt_install_sddm_theme() (
    local answer temporary source theme_stage='' config_stage='' backup
    local theme_parent=/usr/share/sddm/themes theme=/usr/share/sddm/themes/ml4w
    local config_dir=/etc/sddm.conf.d config=/etc/sddm.conf.d/zz-poedeploy-ml4w.conf
    local -a packages
    poedeploy_apt_sddm_theme_ready || { warning 'The ML4W theme requires an installed Qt 6 SDDM greeter.'; return 1; }
    if poedeploy_apt_sddm_theme_conflict /etc/sddm.conf; then
        warning 'An explicit Theme setting in /etc/sddm.conf overrides the PoeDeploy drop-in. Resolve it before applying the ML4W theme.'
        return 1
    fi
    ui_prompt answer 'Apply the ML4W theme for the next SDDM login? [Y/n]: ' || return 1
    [[ -z "$answer" || "$answer" =~ ^([Yy]|[Yy][Ee][Ss])$ ]] || return 0

    temporary=$(mktemp -d -t poedeploy-sddm-theme-XXXXXXXX) || return 1
    trap 'rm -rf -- "$temporary"; if [[ -n "$theme_stage" ]]; then sudo rm -rf -- "$theme_stage"; fi; if [[ -n "$config_stage" ]]; then sudo rm -f -- "$config_stage"; fi' EXIT
    read -ra packages <<< "$APT_ML4W_SDDM_PACKAGES"
    poedeploy_package_install "${packages[@]}" || return 1
    if [[ -L "$theme" || -L "$config" ]]; then
        warning 'A symbolic link occupies the ML4W theme or configuration path.'
        return 1
    fi

    if [[ -e "$theme" ]]; then
        poedeploy_apt_sddm_theme_assets "$theme" ||
            { warning 'The existing ML4W theme is incomplete. Move it aside before retrying.'; return 1; }
    else
        ui_set_operation 'Downloading the upstream ML4W SDDM theme'
        source="$temporary/checkout"
        GIT_TERMINAL_PROMPT=0 timeout 120 git clone --depth=1 \
            https://github.com/mylinuxforwork/ml4w-sddm "$source" || return 1
        poedeploy_apt_sddm_theme_assets "$source" ||
            { warning 'The upstream ML4W archive is missing required Qt 6 theme files.'; return 1; }
        if [[ -n "$(find "$source" -name .git -prune -o -type l -print -quit)" ]]; then
            warning 'The downloaded theme contains an unexpected symbolic link.'
            return 1
        fi
        git -C "$source" archive HEAD > "$temporary/theme.tar" || return 1
        sudo install -d -m 0755 -- "$theme_parent" || return 1
        theme_stage=$(sudo mktemp -d -- "$theme_parent/.poedeploy-ml4w-XXXXXXXX") || return 1
        sudo tar --extract --no-same-owner --no-same-permissions -f "$temporary/theme.tar" -C "$theme_stage" || return 1
        sudo chmod -R a+rX -- "$theme_stage" || return 1
        sudo mv -nT -- "$theme_stage" "$theme" || return 1
        if sudo test -e "$theme_stage"; then
            warning 'The ML4W theme directory appeared during setup. Retry to validate it.'
            return 1
        fi
        theme_stage=''
    fi

    poedeploy_apt_sddm_theme_config > "$temporary/sddm.conf" || return 1
    sudo install -d -m 0755 -- "$config_dir" || return 1
    if [[ -e "$config" ]] && ! cmp -s -- "$config" "$temporary/sddm.conf"; then
        backup=$(sudo mktemp -- "$config.bak.XXXXXXXX") || return 1
        sudo cp -p -- "$config" "$backup" || return 1
        info "Previous PoeDeploy theme settings saved at $backup"
    fi
    config_stage=$(sudo mktemp -- "$config_dir/.poedeploy-ml4w-XXXXXXXX") || return 1
    sudo install -m 0644 -- "$temporary/sddm.conf" "$config_stage" || return 1
    sudo mv -T -- "$config_stage" "$config" || return 1
    config_stage=''
    success 'The ML4W theme is configured for the next SDDM login.'
    info "To preview: sddm-greeter-qt6 --test-mode --theme $theme"
)
