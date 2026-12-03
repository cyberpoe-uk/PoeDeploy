"""Exercise detection, APT section gating and transactions without host writes."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class DistributionTests(unittest.TestCase):
    def shell(self, body, **env):
        result = subprocess.run(
            ["bash", "-Eeuo", "pipefail", "-c", 'source ./poedeploy.sh\n' + body],
            cwd=ROOT, env={**os.environ, **env}, capture_output=True, text=True, timeout=20,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        return result.stdout + result.stderr

    def test_detection_selects_manager_without_id_like_fallback(self):
        with tempfile.TemporaryDirectory() as tmp:
            release = Path(tmp) / "os-release"
            marker = Path(tmp) / "arch-release"
            for distro, version, manager in (
                ("arch", "", "pacman"), ("debian", "13", "apt"),
                ("kali", "2026.3", "apt"), ("ubuntu", "24.04", "apt"),
                ("fedora", "44", "unsupported"),
            ):
                with self.subTest(distro=distro):
                    release.write_text(f'ID={distro}\nVERSION_ID="{version}"\nID_LIKE=debian\n')
                    output = self.shell(r'''
pacman() { return 99; }; apt-get() { return 99; }
apt-cache() { return 99; }; dpkg-query() { return 99; }
if ! poedeploy_detect_os "$RELEASE" "$MARKER"; then poedeploy_support_message; fi
printf '%s %s %s\n' "$POE_OS_ID" "$POE_OS_VERSION" "$POE_BACKEND"
''', RELEASE=str(release), MARKER=str(marker))
                    self.assertIn(f'{distro} {version or "rolling/unknown"} {manager}', output)
                    if manager == "unsupported":
                        self.assertIn("https://github.com/cyberpoe-uk/PoeDeploy/issues", output)

    def test_apt_profile_filters_packages_and_never_dispatches_arch_stages(self):
        output = self.shell(r'''
POE_BACKEND=apt
command() {
    [[ "$*" != '-v Hyprland' ]] || return 1
    builtin command "$@"
}
poedeploy_package_installed() { return 1; }
poedeploy_apt_packages_available() { [[ "$1" != hyprland && "$1" != gimp ]]; }
poedeploy_apt_profile
[[ " ${SETUP_MODULE_IDS[*]} " == *" timeshift "* ]]
[[ " ${SETUP_MODULE_IDS[*]} " != *" hyprland "* ]]
[[ " ${SETUP_MODULE_IDS[*]} " != *" secure_boot "* ]]
[[ -z "${APPLICATIONS[GIMP]:-}" && "${APPLICATIONS[VLC\ (APT)]}" == vlc ]]
if run_setup_module secure_boot; then exit 99; fi
poedeploy_apt_show_capabilities
''')
        self.assertIn("Hyprland desktop packages requires packages absent", output)
        self.assertIn("GIMP has no available package", output)
        self.assertIn("boot integration is unvalidated", output)

    def test_apt_btrfs_timeshift_and_nvidia_initramfs_repair(self):
        self.shell(r'''
POE_OS_ID=kali
POE_BACKEND=apt
findmnt() { printf '%s\n' "$filesystem"; }
uname() { printf '%s\n' test-kernel; }
modinfo() {
    [[ "$*" == '-k test-kernel -p nvidia-current-drm' && "$modeset_supported" == yes ]] || return 1
    printf '%s\n' 'modeset:Enable atomic kernel modesetting'
}
poedeploy_package_installed() { [[ "$1" == nvidia-driver ]]; }
poedeploy_apt_packages_available() { return 0; }
poedeploy_package_install() { [[ "$*" == btrfs-progs ]]; }
update-initramfs() { return 99; }
lsinitramfs() {
    [[ "$1" == /boot/initrd.img-test-kernel ]] || return 99
    if [[ "$rebuilt" == yes ]]; then printf '%s\n' usr/sbin/fsck.btrfs; fi
}
sudo() {
    [[ "$*" == 'update-initramfs -u -k test-kernel' ]] || return 99
    rebuilt=yes
}
ui_set_operation() { :; }
filesystem=btrfs
rebuilt=no
modeset_supported=no
poedeploy_apt_profile
[[ "${APT_STAGE_PACKAGES[timeshift]}" == 'timeshift btrfs-progs' ]]
[[ " ${SETUP_MODULE_IDS[*]} " == *' nvidia_initramfs '* ]]
run_setup_module nvidia_initramfs
[[ "$rebuilt" == yes ]]
sudo() { exit 99; }
run_setup_module nvidia_initramfs
filesystem=ext4
poedeploy_apt_profile
[[ "${APT_STAGE_PACKAGES[timeshift]}" == timeshift ]]
[[ " ${SETUP_MODULE_IDS[*]} " != *' nvidia_initramfs '* ]]

config=$(mktemp -d)/poedeploy-nvidia-kms.conf
modeset_supported=yes
rebuilt=no
lsinitramfs() {
    if [[ "$rebuilt" == yes ]]; then printf '%s\n' "${config#/}"; fi
}
sudo() {
    case "$1" in
        tee) command tee "$2" ;;
        update-initramfs) [[ "$*" == 'update-initramfs -u -k test-kernel' ]] || return 99; rebuilt=yes ;;
        *) return 99 ;;
    esac
}
poedeploy_package_install() { exit 99; }
poedeploy_apt_repair_nvidia_initramfs "$config"
[[ "$rebuilt" == yes && "$(< "$config")" == 'options nvidia-current-drm modeset=1' ]]
sudo() { exit 99; }
poedeploy_apt_repair_nvidia_initramfs "$config"
printf '%s\n' '# operator-owned configuration' > "$config"
if poedeploy_apt_repair_nvidia_initramfs "$config"; then exit 99; fi
[[ "$(< "$config")" == '# operator-owned configuration' ]]
''')

    def test_apt_nvidia_uses_distro_recommendation_and_keeps_nouveau_fallback(self):
        self.shell(r'''
POE_BACKEND=apt
lspci() { echo '0000:01:00.0 0300: 10de:2216 (rev a1)'; }
firmware_secure_boot_enabled() { return 1; }
ui_prompt() { printf -v "$1" '%s' "$choice"; }
uname() { echo test-kernel; }
findmnt() { echo btrfs; }
update-initramfs() { exit 99; }
lsinitramfs() { exit 99; }
modinfo() { [[ "$*" == '-k test-kernel -F filename nvidia_drm' ]]; }
modprobe() { [[ "$*" == -c ]] && echo 'blacklist nouveau'; }
nvidia-detect() { printf '%s\n' "$detected_package"; }
ubuntu-drivers() { [[ "$*" == devices ]] && echo 'driver : nvidia-driver-580-open - distro non-free recommended'; }
poedeploy_package_install() { installed+=("$*"); }
poedeploy_apt_nvidia_has_modeset() { [[ "$1" == test-kernel ]]; }
poedeploy_apt_repair_nvidia_initramfs() { repaired=yes; }
sudo() { exit 99; }
installed=()
repaired=no
POE_OS_ID=kali
choice=n
poedeploy_apt_install_nvidia
[[ "${#installed[@]}" == 0 ]]
choice=y
detected_package=nvidia-legacy-driver
if poedeploy_apt_install_nvidia; then exit 99; fi
[[ "${installed[*]}" == nvidia-detect && "$repaired" == no ]]
for POE_OS_ID in kali debian; do
    installed=()
    detected_package=nvidia-driver
    poedeploy_apt_install_nvidia
    [[ "${installed[1]}" == 'linux-headers-test-kernel nvidia-driver nvidia-kernel-dkms nvidia-smi libnvidia-egl-wayland1 libnvidia-egl-gbm1 btrfs-progs' ]]
    [[ "$repaired" == yes ]]
done
POE_OS_ID=ubuntu
installed=()
poedeploy_apt_install_nvidia
[[ "${installed[0]}" == ubuntu-drivers-common ]]
[[ "${installed[1]}" == 'linux-headers-test-kernel nvidia-driver-580-open btrfs-progs' ]]
''')

    def test_apt_preview_uses_an_apt_example_without_refresh(self):
        output = self.shell(r'''
POE_BACKEND=apt
apt-get() { exit 90; }
pacman() { exit 91; }
sudo() { exit 92; }
main --preview
''')
        self.assertIn("Example: checking the Timeshift package.", output)
        self.assertNotIn("Plymouth boot theme", output)

    def test_apt_display_manager_reads_effective_service_before_debconf_file(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / 'default-display-manager').write_text('/usr/bin/sddm\n')
            (root / 'lightdm.service').touch()
            alias = root / 'display-manager.service'
            alias.symlink_to('lightdm.service')
            self.shell(r'''
[[ $(poedeploy_apt_display_manager "$FIXTURE/default-display-manager" "$FIXTURE/display-manager.service") == lightdm ]]
[[ $(poedeploy_apt_display_manager "$FIXTURE/default-display-manager" "$FIXTURE/absent.service") == sddm ]]
''', FIXTURE=tmp)

    def test_apt_ml4w_defaults_to_yes_but_respects_no(self):
        self.shell(r'''
poedeploy_ml4w_apt_packages() { echo git; }
poedeploy_deploy_ml4w_apt() { echo "deploy $*"; }
XDG_CONFIG_HOME="$HOME/.config"
ui_prompt() {
    [[ "$2" == *'[Y/n]'* ]] || return 99
    printf -v "$1" '%s' "$choice"
}
choice=n
poedeploy_setup_ml4w_apt
[[ "$ML4W_ACTION" == skipped ]]
choice=''
poedeploy_setup_ml4w_apt
[[ "$ML4W_ACTION" == 'Stable ML4W APT desktop preview installed' ]]
''')

    def test_arch_sddm_defaults_to_no(self):
        self.shell(r'''
ui_prompt() {
    [[ "$2" == *'[y/N]'* ]] || return 99
    printf -v "$1" '%s' ''
}
setup_sddm() { exit 98; }
choose_sddm_setup
[[ "$SDDM_ACTION" == skipped ]]
''')

    def test_sddm_theme_validates_qt6_assets_and_explicit_config_overrides(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / 'Main.qml').touch()
            (root / 'components').mkdir()
            (root / 'configs').mkdir()
            (root / 'configs/ml4w.conf').touch()
            (root / 'metadata.desktop').write_text('QtVersion=6\nConfigFile=configs/ml4w.conf\n')
            (root / 'sddm.conf').write_text('[Theme]\nCurrent=breeze\n')
            self.shell(r'''
poedeploy_apt_sddm_theme_assets "$FIXTURE"
poedeploy_apt_sddm_theme_conflict "$FIXTURE/sddm.conf"
poedeploy_apt_sddm_theme_config >"$FIXTURE/generated.conf"
grep -Fx 'Current=ml4w' "$FIXTURE/generated.conf"
if poedeploy_apt_sddm_theme_conflict "$FIXTURE/generated.conf"; then exit 91; fi
printf 'QtVersion=5\nConfigFile=configs/ml4w.conf\n' >"$FIXTURE/metadata.desktop"
if poedeploy_apt_sddm_theme_assets "$FIXTURE"; then exit 92; fi
''', FIXTURE=tmp)

    def test_sddm_switch_requires_consent_and_sets_boot_default(self):
        output = self.shell(r'''
POE_BACKEND=apt
mock_manager=lightdm
remove_qt=no
choice=n
poedeploy_apt_display_manager() { echo "$mock_manager"; }
ui_prompt() { printf -v "$1" '%s' "$choice"; }
poedeploy_package_installed() { return 1; }
poedeploy_apt_sddm_install_plan() {
    [[ "$remove_qt" != yes ]] || echo 'Remv example-qt-old [1]'
}
poedeploy_package_install() { echo "install $*"; }
sudo() {
    if [[ "$1" == apt-get ]]; then
        [[ "$*" == 'apt-get -o APT::Get::Assume-Yes=false -o APT::Get::Trivial-Only=false --no-install-recommends install -- sddm' ]] || exit 91
        echo 'interactive SDDM installation'
        return 0
    fi
    case "$*" in
        'systemctl enable --force sddm.service')
            mock_manager=sddm
            echo selected
            ;;
        'tee /etc/X11/default-display-manager')
            IFS= read -r setting
            [[ "$setting" == /usr/bin/sddm ]] || exit 92
            ;;
        'debconf-set-selections')
            IFS= read -r setting
            [[ "$setting" == 'sddm shared/default-x-display-manager select sddm' ]] || exit 93
            ;;
        *) exit 90 ;;
    esac
}
run_setup_module sddm
[[ "$SDDM_ACTION" == skipped && "$mock_manager" == lightdm ]]
choice=y
run_setup_module sddm
[[ "$SDDM_ACTION" == 'SDDM selected as default' && "$mock_manager" == sddm ]]
run_setup_module sddm
mock_manager=lightdm
remove_qt=yes
run_setup_module sddm
[[ "$SDDM_ACTION" == 'SDDM selected as default' && "$mock_manager" == sddm ]]
''')
        self.assertEqual(output.count("install sddm"), 1)
        self.assertEqual(output.count("interactive SDDM installation"), 1)
        self.assertIn("selected", output)

    def test_selected_packages_combine_before_individual_stage_execution(self):
        output = self.shell(r'''
POE_BACKEND=apt
POE_REPO_PREFLIGHT_DONE=true
SETUP_MODULE_IDS=(timeshift applications)
SELECTED_SETUP_MODULES=([timeshift]=true [applications]=true)
SELECTED_PACKAGES=(vlc vlc)
poedeploy_package_installed() { return 1; }
poedeploy_apt_packages_available() { return 0; }
poedeploy_apt_plan_with_removals() { printf 'simulate %s\n' "$*"; }
poedeploy_apt_validate_transaction() { printf 'simulate %s\n' "$*"; }
sudo() { printf 'apply %s\n' "$*"; }
poedeploy_apt_prepare_selection
SELECTED_PACKAGES=(vlc)
run_setup_module applications
[[ "${INSTALLED_PACKAGES[*]}" == vlc ]]
''')
        self.assertEqual(output.splitlines(), [
            "simulate timeshift vlc", "simulate vlc",
            "apply apt-get -y --no-remove --no-install-recommends install -- vlc",
        ])

    def test_shared_apt_install_combines_desktop_and_app_before_applying(self):
        output = self.shell(r'''
POE_BACKEND=apt
POE_OS_ID=kali
SETUP_MODULE_IDS=(ml4w sddm applications)
SELECTED_SETUP_MODULES=([ml4w]=true [sddm]=true [applications]=true)
APT_STAGE_PACKAGES[ml4w]='hyprland'
SELECTED_PACKAGES=(vlc)
poedeploy_package_installed() { return 1; }
poedeploy_apt_packages_available() { return 0; }
poedeploy_ml4w_apt_selected_packages() { printf '%s\n' "$@" unzip; }
poedeploy_apt_display_manager() { echo lightdm; }
sudo() {
    case "$1" in
        apt-get)
            [[ "$*" == 'apt-get -s --no-install-recommends install -- hyprland unzip sddm vlc' ]] || exit 91
            if [[ "$remove_qt" == yes ]]; then echo 'Remv old-qt [1]'; fi
            ;;
        debconf-set-selections)
            IFS= read -r setting
            [[ "$setting" == 'sddm shared/default-x-display-manager select lightdm' ]] || exit 92
            ;;
        env)
            [[ "$remove_qt" == no ]] || exit 93
            [[ "$*" == 'env DEBIAN_FRONTEND=noninteractive apt-get -y --no-remove --no-install-recommends install -- hyprland unzip sddm vlc' ]] || exit 94
            echo 'applied shared transaction'
            ;;
        *) exit 95 ;;
    esac
}
remove_qt=no
poedeploy_apt_prepare_selection apply
remove_qt=yes
if poedeploy_apt_prepare_selection apply </dev/null; then exit 96; fi
''')
        self.assertEqual(output.count("applied shared transaction"), 1)
        self.assertIn("An interactive terminal is required", output)

    def test_provider_resolution_prefers_apt_and_filters_installed_apps(self):
        self.shell(r'''
POE_BACKEND=apt
poedeploy_package_installed() { [[ "$1" == thunderbird ]]; }
poedeploy_apt_packages_available() { [[ "$1" != gimp && "$1" != firefox-esr ]]; }
poedeploy_flatpak_available() { [[ "$1" == org.gimp.GIMP || "$1" == org.videolan.VLC ]]; }
poedeploy_app_snap_available() { [[ "$1" == firefox ]]; }
poedeploy_apt_profile
[[ "${APPLICATIONS[VLC\ (APT)]}" == vlc ]]
[[ "${APPLICATIONS[GIMP\ (Flathub)]}" == flatpak:org.gimp.GIMP ]]
[[ "${APPLICATIONS[Firefox\ (Snap)]}" == snap:firefox ]]
[[ -z "${APPLICATIONS[Thunderbird\ (APT)]:-}" ]]
SELECTED_SETUP_MODULES=([applications]=true)
SELECTED_PACKAGES=(flatpak:org.gimp.GIMP snap:firefox)
poedeploy_apt_plan_with_removals() { [[ $# == 0 ]]; }
poedeploy_apt_prepare_selection
poedeploy_flatpak_available() { return 1; }
if poedeploy_apt_prepare_selection; then exit 91; fi
''')

    def test_apt_catalog_selects_proton_vpn_spotify_and_vscode_providers(self):
        self.shell(r'''
POE_BACKEND=apt
flatpak() { return 1; }
poedeploy_package_installed() { return 1; }
poedeploy_apt_packages_available() { [[ "$1" != spotify-client && "$1" != code ]]; }
poedeploy_flatpak_available() { [[ "$1" == com.spotify.Client ]]; }
poedeploy_app_snap_available() { [[ "$1" == code ]]; }
poedeploy_apt_profile
[[ "${APPLICATIONS[Spotify\ (Flathub)]}" == flatpak:com.spotify.Client ]]
[[ "${APPLICATIONS[Visual\ Studio\ Code\ (Snap,\ classic)]}" == snap:code ]]
[[ "${APPLICATIONS[Proton\ VPN\ (APT)]}" == proton-vpn-gtk-app ]]
SELECTED_SETUP_MODULES=([applications]=true)
SELECTED_PACKAGES=(proton-vpn-gtk-app snap:code)
poedeploy_apt_plan_with_removals() { [[ "$*" == 'proton-vpn-gtk-app network-manager gnome-keyring' ]]; }
poedeploy_apt_prepare_selection
poedeploy_package_install() { [[ "$*" == 'proton-vpn-gtk-app network-manager gnome-keyring' ]]; }
sudo() { [[ "$*" == 'snap install --channel=latest/stable --classic code' ]]; }
poedeploy_apt_stage applications
[[ "${INSTALLED_PACKAGES[*]}" == 'proton-vpn-gtk-app code' ]]
''')

    def test_optional_apps_offer_source_setup_only_when_configured_providers_are_missing(self):
        self.shell(r'''
POE_BACKEND=apt
flatpak() { return 1; }
dpkg() { [[ "$*" == --print-architecture ]] && echo amd64; }
poedeploy_package_installed() { return 1; }
poedeploy_apt_packages_available() {
    case "$1" in code|spotify-client|proton-vpn-gtk-app|localsend) return 1 ;; esac
}
poedeploy_flatpak_available() { return 1; }
poedeploy_app_snap_available() { return 1; }
poedeploy_apt_profile
[[ "${APPLICATIONS[Spotify\ (enable\ vendor\ APT\ repository)]}" == vendor:spotify-client ]]
[[ "${APPLICATIONS[Visual\ Studio\ Code\ (enable\ vendor\ APT\ repository)]}" == vendor:code ]]
[[ "${APPLICATIONS[Proton\ VPN\ (enable\ vendor\ APT\ repository)]}" == vendor:proton-vpn-gtk-app ]]
[[ "${APPLICATIONS[LocalSend\ (enable\ Flathub)]}" == enable-flathub:org.localsend.localsend_app ]]
SELECTED_SETUP_MODULES=([applications]=true)
SELECTED_PACKAGES=(vendor:code enable-flathub:org.localsend.localsend_app)
poedeploy_apt_plan_with_removals() { [[ "$*" == 'curl ca-certificates gpg flatpak' ]]; }
poedeploy_apt_prepare_selection
ui_prompt() { printf -v "$1" n; }
sudo() { exit 99; }
poedeploy_package_install() { exit 99; }
poedeploy_apt_stage applications
[[ "${#INSTALLED_PACKAGES[@]}" == 0 ]]
''')

    def test_optional_vendor_repo_is_scoped_and_removed_on_failed_refresh(self):
        with tempfile.TemporaryDirectory() as directory:
            self.shell(r'''
mkdir "$FIXTURE/sources.list.d"
source_path="$FIXTURE/sources.list.d/poedeploy-code.list"
key_path="$FIXTURE/keyrings/poedeploy-code.gpg"
ui_prompt() { printf -v "$1" y; }
dpkg() { [[ "$*" == --print-architecture ]] && echo amd64; }
sudo() { "$@"; }
apt-get() { [[ "$*" == '--print-uris update' ]]; }
curl() {
    while [[ "$1" != -o ]]; do shift; done
    printf 'fake key' > "$2"
}
gpg() {
    case " $* " in
        *' --show-keys '*) printf 'pub:\nfpr:::::::::%s:\n' "$test_fingerprint" ;;
        *' --dearmor '*) printf 'fake keyring' > "$2/key.gpg" ;;
        *) return 99 ;;
    esac
}
poedeploy_package_install() { [[ "$*" == 'curl ca-certificates gpg' || "$*" == code ]]; }
poedeploy_apt_candidate_from() { [[ "$*" == 'code https://packages.microsoft.com/repos/code main' ]]; }
poedeploy_apt_refresh_indexes() {
    grep -F "signed-by=$key_path" "$source_path" >/dev/null &&
        [[ "$(< "$key_path")" == 'fake keyring' && "$refresh" == yes ]]
}
test_fingerprint=wrong
refresh=no
if poedeploy_apt_install_vendor_app code "$FIXTURE"; then exit 99; fi
[[ ! -e "$source_path" && ! -e "$key_path" ]]
test_fingerprint=BC528686B50D79E339D3721CEB3E94ADBE1229CF
if poedeploy_apt_install_vendor_app code "$FIXTURE"; then exit 99; fi
[[ ! -e "$source_path" && ! -e "$key_path" ]]
refresh=yes
poedeploy_apt_install_vendor_app code "$FIXTURE"
[[ -f "$source_path" && -f "$key_path" ]]
''', FIXTURE=directory)

    def test_apt_vscode_requires_an_unambiguous_microsoft_candidate(self):
        self.shell(r'''
apt-cache() {
    case "$1" in
        policy) echo '  Candidate: 2.0' ;;
        madison)
            echo 'code | 1.0 | https://other.example/repo stable/main amd64 Packages'
            if [[ "$source_type" != other ]]; then
                echo 'code | 2.0 | https://packages.microsoft.com/repos/code stable/main amd64 Packages'
            fi
            if [[ "$source_type" != microsoft ]]; then
                echo 'code | 2.0 | https://other.example/repo stable/main amd64 Packages'
            fi ;;
    esac
}
source_type=microsoft
poedeploy_apt_app_source_allowed code
for source_type in other both; do
    if poedeploy_apt_app_source_allowed code; then exit 99; fi
done
SELECTED_PACKAGES=(code)
poedeploy_package_install() { exit 99; }
if poedeploy_apt_stage applications; then exit 99; fi
''')

    def test_hyprland_config_copies_vendor_default_without_replacing_user_file(self):
        with tempfile.TemporaryDirectory() as tmp:
            example = Path(tmp) / "vendor.lua"
            example.write_text("-- vendor example\n")
            config_dir = Path(tmp) / "hypr"
            self.shell(r'''
poedeploy_apt_seed_hyprland "$CONFIG_DIR" "$EXAMPLE"
printf 'user edit\n' > "$CONFIG_DIR/hyprland.lua"
poedeploy_apt_seed_hyprland "$CONFIG_DIR" "$EXAMPLE"
[[ $(< "$CONFIG_DIR/hyprland.lua") == 'user edit' ]]
''', CONFIG_DIR=str(config_dir), EXAMPLE=str(example))

    def test_battery_detector_excludes_peripherals(self):
        with tempfile.TemporaryDirectory() as tmp:
            battery = Path(tmp) / "BAT0"
            battery.mkdir()
            (battery / "type").write_text("Battery\n")
            (battery / "scope").write_text("Device\n")
            self.shell('! poedeploy_apt_battery_present "$SUPPLIES"', SUPPLIES=tmp)
            (battery / "scope").write_text("System\n")
            self.shell('poedeploy_apt_battery_present "$SUPPLIES"', SUPPLIES=tmp)

    def test_matebook_audio_and_power_dispatch_stay_separate(self):
        self.shell(r'''
POE_BACKEND=apt
setup_matebook_audio() { echo MATEBOOK; }
poedeploy_apt_install_poedeck() { echo DASHBOARD; }
poedeploy_apt_enable_poedeck_power() { echo BATTERY; }
[[ "$(run_setup_module matebook_audio)" == MATEBOOK ]]
[[ "$(run_setup_module poedeck)" == DASHBOARD ]]
[[ "$(run_setup_module poedeck_power)" == BATTERY ]]
''')

    def test_debian_and_kali_ml4w_resolve_native_applet_names(self):
        self.shell(r'''
Hyprland() { echo 'Hyprland 0.57.0'; }
dpkg() { [[ "$*" == '--compare-versions 0.57.0 ge 0.57.0' ]]; }
poedeploy_ml4w_walker_supported() { return 1; }
poedeploy_package_installed() { return 1; }
poedeploy_apt_packages_available() { [[ "$POE_OS_ID" == kali ]]; }
POE_OS_ID=debian
[[ $(poedeploy_ml4w_apt_packages) == *" network-manager-gnome "* ]]
[[ $(poedeploy_ml4w_apt_packages) == *" hyprland-guiutils "* ]]
POE_OS_ID=kali
[[ $(poedeploy_ml4w_apt_packages) == *" network-manager-applet "* ]]
''')

    def test_apt_poedeck_uses_terminal_handoff_and_logs_installer_failure(self):
        with tempfile.TemporaryDirectory() as tmp:
            (Path(tmp) / 'install.sh').write_text('echo "PoeDeck: fixture error" >&2\nexit 7\n')
            self.shell(r'''
POE_BACKEND=apt
POEDECK_CHECKOUT_DIR="$FIXTURE"
poedeck_prepare_checkout() {
    POEDECK_CHECKOUT_DIR="$FIXTURE"
    POEDECK_CHECKOUT_COMMIT=fixture
}
POEDEPLOY_LOG="$FIXTURE/install.log"
ui_run_interactive() {
    [[ "$1" == install_poedeck_from_repository ]] || exit 99
    "$@"
}
setup_module_needs_terminal poedeck
install_bundled_dashboard_application PoeDeck poedeck --skip-deps --non-interactive
[[ "${FAILED_PACKAGES[*]}" == PoeDeck ]]
grep -F 'PoeDeck: fixture error' "$POEDEPLOY_LOG"
''', FIXTURE=tmp)

    def test_ml4w_addon_backs_up_placeholder_and_reuses_existing_install(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.shell(r'''
export HOME="$FIXTURE"
mkdir -p "$HOME/.local/share/ml4w-dock"
touch "$HOME/.local/share/ml4w-dock/generated-color.ini"
timeout() {
    local destination="${@: -1}"
    mkdir -p "$destination/bin"
    printf '#!/bin/sh\n' > "$destination/bin/ml4w-dock"
    chmod +x "$destination/bin/ml4w-dock"
    printf 'clone\n' >>"$HOME/clones"
}
poedeploy_ml4w_install_addon ml4w-dock mylinuxforwork/ml4w-dock bin/ml4w-dock ml4w-dock
poedeploy_ml4w_install_addon ml4w-dock mylinuxforwork/ml4w-dock bin/ml4w-dock ml4w-dock
[[ -x "$HOME/.local/bin/ml4w-dock" && $(wc -l <"$HOME/clones") == 1 ]]
compgen -G "$HOME/.local/share/.poedeploy-ml4w-dock-backup-*/ml4w-dock/generated-color.ini" >/dev/null
''', FIXTURE=tmp)

    def test_hyprmod_uses_pip_with_system_gtk_bindings(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.shell(r'''
export PIPX_BIN_DIR="$FIXTURE"
pipx() {
    if [[ "$*" == 'install --help' ]]; then
        echo --backend
        return
    fi
    [[ "$*" == 'install --backend pip --python /usr/bin/python3 --system-site-packages git+https://github.com/BlueManCZ/hyprmod.git' ]] || return 91
    printf '#!/bin/sh\n[ "$1" = --install ]\n' > "$PIPX_BIN_DIR/hyprmod"
    chmod +x "$PIPX_BIN_DIR/hyprmod"
}
poedeploy_ml4w_install_hyprmod
''', FIXTURE=tmp)

    def test_apt_menu_keeps_detected_statuses_visible(self):
        self.shell(r'''
POE_BACKEND=apt
POE_OS_ID=kali
APT_APPLICATIONS=([VLC]=vlc [GIMP]=gimp)
poedeploy_package_installed() { [[ "$1" == vlc ]]; }
poedeploy_apt_missing_packages() { [[ "$*" != gimp ]]; }
poedeploy_apt_app_source_allowed() { return 0; }
poedeploy_flatpak_available() { return 1; }
poedeploy_apt_display_manager() { echo sddm; }
poedeploy_ml4w_apt_packages() { return 1; }
poedeploy_poedeck_installed() { return 0; }
poedeploy_apt_profile
[[ "$(section_menu_label sddm)" == 'SDDM login screen (present)' ]]
[[ "$(section_menu_label poedeck)" == 'PoeDeck desktop dashboard (installed)' ]]
[[ "$(section_menu_label uki)" == 'Unified kernel images (UKI) (unavailable)' ]]
[[ "$(application_menu_options)" == $'GIMP (unavailable)\nVLC (installed)' ]]
[[ " ${SETUP_MODULE_IDS[*]} " != *' poedeck '* ]]
[[ ! -v APPLICATIONS[VLC] ]]
''')

    def test_poedeck_autostart_checks_lua_and_version(self):
        with tempfile.TemporaryDirectory() as tmp:
            config = Path(tmp) / "hypr/hyprland.lua"
            config.parent.mkdir()
            config.touch()
            self.shell(r'''
POE_BACKEND=apt
Hyprland() { echo 'Hyprland 0.55.1'; }
poedeploy_poedeck_flags
[[ "${POEDECK_FLAGS[*]}" == "--no-start --hyprland-config $XDG_CONFIG_HOME/hypr/hyprland.lua" ]]
Hyprland() { echo 'Hyprland 0.54.0'; }
poedeploy_poedeck_flags
[[ "${POEDECK_FLAGS[*]}" == '--no-start --no-integrate' ]]
''', XDG_CONFIG_HOME=tmp)

    def test_rejected_transaction_never_calls_package_install(self):
        self.shell(r'''
POE_BACKEND=apt
POE_REPO_PREFLIGHT_DONE=true
poedeploy_package_installed() { return 1; }
poedeploy_apt_validate_transaction() { return 1; }
sudo() { exit 91; }
if run_setup_module timeshift; then exit 99; fi
''')

    def test_bootloader_does_not_depend_on_distribution(self):
        for backend in ("apt", "pacman"):
            with self.subTest(backend=backend):
                output = self.shell(r'''
bootctl() { return 99; }
run_boot_verification_check() { printf '/boot/efi/EFI/example/grubx64.efi\n'; }
is_systemd_boot_binary() { return 1; }
detect_bootloader
[[ "$BOOTLOADER" == GRUB ]]
''', POE_BACKEND=backend)
                self.assertIn("Bootloader: GRUB", output)

    def test_apt_bootstrap_uses_tagged_archive_and_no_package_install(self):
        with tempfile.TemporaryDirectory() as tmp:
            output = self.shell(r'''
source ./poedeploy-latest
apt-get() { exit 94; }
apt-cache() { exit 95; }
dpkg-query() { exit 96; }
curl() {
    case "$*" in
        *'https://github.com/cyberpoe-uk/PoeDeploy/releases/latest')
            printf '%s' 'https://github.com/cyberpoe-uk/PoeDeploy/releases/tag/v1.8.6' ;;
        *'/refs/tags/v1.8.6 '*) printf '%s\n' 'tagged archive downloaded' ;;
        *) return 91 ;;
    esac
}
tar() {
    printf '%s\n' v1.8.6 > "$TEMP_DIR/source/VERSION"
    printf '%s\n' 'printf "launched %s\\n" "$*"' > "$TEMP_DIR/source/poedeploy.sh"
}
sudo() { exit 92; }
git() { exit 93; }
trap cleanup EXIT
launch_archive_release apt --plan
''', TMPDIR=tmp)
        self.assertIn("tagged archive downloaded", output)
        self.assertIn("launched --plan", output)


if __name__ == "__main__":
    unittest.main()
