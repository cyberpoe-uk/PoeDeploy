# Distribution compatibility

PoeDeploy reads the operating system ID and version from `os-release` and checks
for the corresponding package tools. The APT profile recognizes Debian, Kali
and Ubuntu. Compatibility depends on the enabled repositories, architecture,
package versions and the existing desktop. Bootloader detection runs
independently of this profile.

| Feature | Arch Linux | Debian | Kali | Ubuntu |
| --- | --- | --- | --- | --- |
| Setup UI, log and progress | Existing installer | APT preview | APT preview | APT preview |
| Base utilities and networking | Pacman | APT candidates | APT candidates | APT candidates |
| SMB and NFS | Existing mount verification | Same workflow with `cifs-utils` and `nfs-common` | Same as Debian | Same as Debian |
| Hyprland | Existing ML4W workflow | Native packages if available | Native packages if available | Native packages if available |
| PoeDeck | GTK with Hyprland Lua integration | GTK with automatic startup on compatible Hyprland Lua setups | Same as Debian | Same as Debian |
| MateBook audio | HKF-WXX with the matching codec | Same hardware gate with APT alsa-tools | Same as Debian | Same as Debian |
| PoeDeck battery profiles | Existing power policy | Opt-in on systems with an internal battery | Same as Debian | Same as Debian |
| ML4W | Existing upstream installer | Current stable desktop preview when dependencies resolve | Same as Debian | Manual upstream setup |
| SDDM | Existing setup and themes | Native package, optional switch, and ML4W theme for Qt 6 | Same as Debian | Same as Debian |
| Timeshift and zram | Timeshift module | Native packages. Timeshift includes `btrfs-progs` on Btrfs root filesystems. | Same as Debian | Same as Debian |
| GPU | Existing NVIDIA support | Mesa and opt-in `nvidia-driver` when the distribution recommends it, with initramfs repair | Same as Debian. NVIDIA 550 tested manually on RTX 3080. | Mesa and opt-in desktop driver selected by `ubuntu-drivers`. Mocked coverage only. |
| Optional apps and browser | Existing repository and AUR catalogue | Curated APT apps, selected Flathub fallbacks and verified Snap packages | Same as Debian | Same as Debian |
| Plymouth, UKI and Secure Boot | Existing Arch workflows with scoped EFI signing | Unavailable | Unavailable | Unavailable |
| System upgrade, AUR and third-party repositories | Existing Arch workflows | Handled outside PoeDeploy | Same as Debian | Same as Debian |

## Repository and boot behavior

APT checks index refresh and verifies that binary indexes exist. It looks for
downloadable package candidates unless a package is already installed. It
simulates the whole selection before running any setup stage and simulates
each APT install again before applying it. APT transactions requesting
removals or changing boot packages are rejected. PoeDeploy accepts either APT
source format and keeps existing repositories. If no active binary source
exists, interactive setup can offer a separate official source file for Kali
Rolling, Debian 12/13, or Ubuntu 22.04/24.04/26.04. The repair requires the
distribution keyring already on disk, your confirmation, and a successful
signed index refresh. A failed refresh removes the added file.
The menu skips already-installed package-only sections and apps it can
identify. Optional app labels show the source selected during planning.
PoeDeploy prefers native APT packages and can use an existing user-level
Flathub remote or an existing Snap service. The optional catalog includes
Spotify, Visual Studio Code, Proton VPN and LocalSend. If no configured
provider can supply the selected app, PoeDeploy can ask to add the relevant
vendor APT repository or user-level Flathub for LocalSend. New APT sources
use scoped, fingerprint-checked keys. Spotify can use Flathub when APT
has no candidate. PoeDeploy verifies Snap Store IDs for Firefox, Spotify,
Visual Studio Code and Proton VPN. The VS Code APT candidate must come from
Microsoft's repository. The official VS Code snap uses classic confinement.
The native Proton VPN option also checks NetworkManager and GNOME Keyring.
Snap must already be configured.

Pacman preflight uses a temporary sync database to check mirror access,
candidate packages and dependency resolution. The normal Arch upgrade path
continues to manage its live database. AUR and external upstream installers have
their own package sources and behavior.

The APT profile leaves partitioning, EFI files and signing keys to the
distribution. The Debian/Kali NVIDIA stage can repair modesetting and rebuild
the running kernel’s initramfs. The SDDM stage asks before installing
or changing the default and uses the distribution's display-manager selector.
SDDM and NetworkManager packages can configure services through their native
package scripts. Login switching still needs a disposable desktop VM test. Select snapshot
storage and the snapshot mode in Timeshift. Proprietary graphics drivers and
firmware require distro-specific handling. The ML4W Dotfiles Installer has its own dependency and setup scripts. Its
test mode can install packages, so PoeDeploy cannot use it for read-only
preflight. Debian and Kali have a separate core desktop preview using the
current ML4W stable profile and native distribution packages. Each run
resolves the release to a commit before downloading its configuration. It builds Matugen and awww under the user
account, uses Rofi and backs up replaced configuration under
`~/.config/.poedeploy-ml4w`. It requires Hyprland 0.57 or newer and the
default configuration directory. The profile installs the ML4W Dotfiles Settings Quickshell app, HyprMod and
their native dependencies. It seeds GTK preferences needed by the light and
dark toggle. PoeDeploy installs the Dock, Power Menu, Overview and App Switcher
under the user account. On supported x86-64 systems it preflights native runtime
libraries for Walker and Elephant and runs the upstream Walker installer in
binary mode with package installation disabled. Rofi remains the fallback.
The Ubuntu setup hooks are outside this profile. [ML4W upstream documentation](https://github.com/mylinuxforwork/ml4w-os-docs/blob/main/docs/getting-started/overview.md).

## ML4W SDDM theme

With a Qt 6 SDDM greeter installed, select **ML4W SDDM login theme** to
download the same upstream theme used by the Arch setup. The APT stage
installs native Qt modules and applies a separate SDDM configuration drop-in.
Preview the theme with
`sddm-greeter-qt6 --test-mode --theme /usr/share/sddm/themes/ml4w`.
The theme takes effect at the next SDDM login. The theme stage does not
switch or restart the display manager.

## PoeDeck and MateBook setup

PoeDeck has its own setup section on Arch and APT. Battery profiles are a separate opt-in
for machines with an internal battery. The installer can use the existing
supported power manager or install `power-profiles-daemon` when no competing
manager is detected. The policy verifies the backend before changing profiles.
PoeDeck can still run on the workstation without the battery policy.

The MateBook audio section requires both the HKF-WXX product ID and exactly
one codec with subsystem ID `0x19e53285`. Live speaker, headphone and resume
behavior needs a test on that laptop.

## Validation scope

The development branch adds mocked regression checks and a container CI matrix
for Arch, Debian 13, Kali rolling and Ubuntu 24.04. Container smoke checks use
real repository metadata and simulate package selection. A passing container
job covers package tooling and regression tests on that image. Full desktop
installation, login and graphics, dual boot, firmware and Secure Boot require
separate disposable VM or hardware validation. No Debian-family installation is
certified by this matrix.

Report a missing capability or an unsupported distribution with the detected
ID, version, architecture, and relevant sanitized installer log.
[PoeDeploy issues](https://github.com/cyberpoe-uk/PoeDeploy/issues).
