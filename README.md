# PoeDeploy

<p align="center">
  <img src="assets/poedeploy-logo.png" alt="PoeDeploy" width="480">
</p>

An interactive Linux setup script, with a Hyprland desktop dashboard and
optional applications, networking, boot and hardware integrations.

I started PoeDeploy for my own machines and am opening it up so other people can
use the same workflows. Choose one component or run the full setup. You can
review and change the plan before installation starts.

[Start](#start-poedeploy) · [Components](#available-components) ·
[PoeDeck](#poedeck) · [Applications](#optional-applications) ·
[Development and AI](#development-and-ai)

## Debian-family development preview

PoeDeploy detects Arch, Debian, Kali and Ubuntu
automatically. The APT preview uses the same setup menus, progress screen and
log as Arch. It displays sections based on your enabled repositories and
explains which features are unavailable. Full setup displays those exclusions
before you choose applications. See the
[distribution compatibility matrix](docs/distribution-compatibility.md).

For a read-only inventory from this branch, run `bash poedeploy.sh --plan` on
an APT system. To try interactive setup, run `bash poedeploy.sh` as your normal
user. The launcher selects the current `main` archive on APT and
stable tags on Arch. The public stable launcher is documented below.

Request distribution support or report a failed preflight with the detected
distribution, version and relevant sanitized output.
[Open an issue](https://github.com/cyberpoe-uk/PoeDeploy/issues).

## Start PoeDeploy

Use an installed Arch Linux system and run as your normal desktop user. PoeDeploy
asks for sudo only for operations that need it. Desktop features target Hyprland,
GTK and ML4W. Hardware-specific components are conditional, not universal fixes.
This script does not partition disks or replace an Arch installation guide.

```bash
bash <(curl -fsSL https://cyberpoe.uk/poedeploy-latest)
```

The launcher selects the highest stable version tag (`vMAJOR.MINOR.PATCH`) and
displays its version. See the [stable tags](https://github.com/cyberpoe-uk/PoeDeploy/tags).
If Git is missing, it asks before installing it. A checkout of `main` can contain
changes beyond the stable tag:

```bash
git clone https://github.com/cyberpoe-uk/PoeDeploy.git
cd PoeDeploy
bash poedeploy.sh
```

Choose **Choose sections** for individual jobs or **Full setup** to visit the
available setup stages. Optional applications start unselected. Full setup skips
the Huawei audio workaround unless the exact supported hardware is detected.

<p align="center">
  <img src="assets/screenshots/installer-welcome.png" alt="PoeDeploy first menu with blue ASCII artwork and Choose sections, Full setup and Exit options" width="850">
</p>

### Change your mind before installing

Interactive planning includes Welcome, setup sections, optional applications,
the dashboard subtitle and a final review. Arrow keys or `j/k` move, Space or `x`
toggles a checkbox, and Enter continues. Esc and Backspace return to the previous
screen. At the first screen, Esc cancels and Backspace stays there. Ctrl+C stops
the run. In a text field, Backspace edits text and returns when the field is empty.

Choices remain available when you go back. The review screen also has explicit
**Edit setup sections**, **Edit applications** and **Back to beginning** options.
No installer actions run until you select **Install selected sections**.
Noninteractive terminals retain the numbered fallback interface.

Going back changes the plan, not completed system changes. Once installation has
started, Ctrl+C stops the current operation using its normal cancellation flow.
Packages, keys and boot changes that already completed are not automatically
uninstalled or rolled back. Optional failures offer retry or skip where supported.

<p align="center">
  <img src="assets/screenshots/setup-sections.png" alt="PoeDeploy section selection with back navigation" width="850">
</p>

The dashboard shows stage progress and the latest command output as it arrives.
`L` opens the live log, and `Q` or Esc returns from the log view. Interactive installers and
password prompts receive the terminal, then control returns to the dashboard.
Logs go to `/var/log/poedeploy.log` when writable, otherwise
`~/.local/state/poedeploy/poedeploy.log`.

To inspect an example progress view without changing the system:

```bash
bash poedeploy.sh --preview
```

## Available components

The list below describes Arch. The APT preview uses its own package profile.
[Distribution compatibility matrix](docs/distribution-compatibility.md).

Each setup stage can be selected independently. Dependencies needed by that
stage may also be installed. Full setup follows the project's defined order.

### System update

Updates the installed system with pacman. It is separate from installing an
individual optional application.

### AUR helper: yay

Keeps an existing yay installation or builds it from the AUR with the necessary
build tools. Optional applications prefer repository packages when available.

### Base system and network tools

Installs common utilities for downloads, archives, diagnostics, SSH, SMB/NFS,
networking and basic system administration.

### GPU drivers

Detects the GPU and follows the existing vendor-specific installation path.
Review the detected hardware before changing a working driver setup.

### NetworkManager

Installs/enables NetworkManager for network connections and supported VPN clients.

### Plymouth boot themes

Offers the PoeDeploy theme and static/animated BlackArch colour variants, plus
existing themes. Keeping the current theme is an option. Boot-theme branding does
not install the BlackArch repository. [Theme files](themes/README.md).

### Unified kernel images: UKI

Assesses the bootloader and existing kernel setup before configuring supported
UKI workflows. [UKI and boot guide](docs/boot-and-secure-boot.md).

### Timeshift

Installs Timeshift and explains Btrfs or rsync snapshot options for the detected
filesystem. Configure and test your snapshot policy before relying on it.

### ML4W desktop

Runs the ML4W Hyprland desktop installation with visible interactive output.
PoeDeploy installs Kora as the default GTK icon theme on Arch and supported APT
setups. Existing custom GTK icon themes are preserved.
Desktop and dotfile changes should be reviewed on an existing customised system.

### SDDM login screen

Offers the supported SDDM setup and ML4W theme, preserving existing configuration
backups where the installer manages files.

### Optional applications

Choose the applications you want. VPN clients and security tools are
independent choices. See the [application list](#optional-applications).

### Default browser

Shows current defaults and offers installed browsers. Updates and verifies HTTP,
HTTPS and HTML associations while leaving the email application unchanged.

### SMB and NFS shares

Tests connectivity and user access before saving a mount in `/etc/fstab`.
Failed checks are not persisted. Use an empty mount point under `/mnt` or `/media`.
[Share setup guide](docs/network-shares.md).

### Tailscale

Installs Tailscale and enables `tailscaled`. Grants the validated desktop user
operator permissions so they can manage the local connection without sudo.
On graphical systems with a supported Tailscale version, it enables the official
systemd user-session tray, compatible with QuickShell's existing tray host.
Headless/chroot environments defer or skip graphical integration. Existing login
and authentication are retained. Connect initially with `tailscale up` when ready.

### Secure Boot

Provides explicit choices for keys, enrollment, signing and verification.
PoeDeploy does not treat firmware changes as a routine application installation.
Keep recovery media and read the [boot guide](docs/boot-and-secure-boot.md) before
using UKI or Secure Boot. [Kernel update validation](docs/kernel-update-check.md).

### Huawei MateBook 14s audio

Optional, restricted to DMI product **HKF-WXX** and codec subsystem
**0x19e53285**. Full setup skips it on other hardware. Runtime routing rechecks
both identities and discovers the codec without assuming card 0.
An event-driven ALSA listener handles speaker/headphone routing and resume,
working below PulseAudio or PipeWire. It preserves SOF, microphones and normal
output switching, without continuous polling. Speaker routing was physically
confirmed on the affected laptop. Persistent headphone, resume and power-saving
behavior still require on-device testing.
[Workaround, logs and removal](docs/matebook-audio.md).

## PoeDeck

The desktop dashboard now lives in [PoeDeck](https://github.com/cyberpoe-uk/PoeDeck).
Select **PoeDeck desktop dashboard** under **Setup sections** on Arch or
Debian-compatible systems. PoeDeploy fetches the latest commit on PoeDeck’s
`main` branch once per run and uses that checkout for dependency planning and
installation.

See PoeDeck's [installation and manual migration guide](https://github.com/cyberpoe-uk/PoeDeck#readme)
and [feature guide](https://github.com/cyberpoe-uk/PoeDeck/blob/main/FEATURES.md).
When PoeDeck installs successfully, PoeDeploy disables and removes the managed
legacy PoeDash installation. Its settings, state and cache are archived under
`~/.local/state/poedeploy/retired-dashboards/` or the corresponding XDG state directory.
PoeDeck’s standalone updater follows its own release policy.

To verify the latest PoeDeck commit without executing its installer:

```bash
bash installer/poedeck-latest.sh --dry-run
```

## Optional applications

These are choices, not a mandatory bundle. The installer shows selected packages
and runs their supported installation path.

| Application/component | Purpose |
| --- | --- |
| PoeDeck | Workspace dashboard, media, calendar, power and package search |
| Firefox | Web browser |
| LocalSend | Local-network file sharing |
| VLC | Media player with the selected plugin bundle |
| Visual Studio Code | Code editor |
| 7-Zip | Archive tools |
| Discord | Messaging and communities |
| GIMP | Image editing |
| HyprMod | Hyprland settings |
| LibreOffice | Office applications |
| PowerTOP | Power diagnostics |
| Proton VPN | Official Arch GUI with NetworkManager/keyring dependencies |
| Tailscale | Mesh VPN and supported official tray integration |
| Thunderbird | Email and calendar |
| Spotify | Music playback through spotify-launcher |
| OBS Studio | Recording and streaming |
| BlackArch repository | Explicit optional repository setup |
| Security tools | ffuf, Gobuster, Nmap, sqlmap, Wfuzz, Wireshark and jwt-tool |
| Burp Suite | Official PortSwigger native installer with checksum verification |

<p align="center">
  <img src="assets/screenshots/optional-applications.png" alt="Optional application selection in PoeDeploy" width="850">
</p>

Security tools require the explicitly selected BlackArch repository. Burp uses
the official native installer, not an AUR build. Existing native installations
are retained and use Burp's own updater. These choices are independent of PoeDeck.
Proton VPN requires sign-in, and split tunneling additionally needs
`systemd-resolved`. PoeDeploy does not change DNS configuration automatically.

## Development and AI

This project is AI-assisted, or “vibe coded” if you prefer. I use AI to help write,
refactor, explain and test code while building the setup I want for my own
machines. I make the project decisions and am responsible for what gets shipped.

AI-generated code and passing tests do not mean every laptop, GPU, firmware or
bootloader has been physically validated. Hardware-only limitations are called
out in the relevant guides. Bug reports with the version, selected stage and
sanitized logs help improve the project.

The screenshots show real installer menus, package results and this development
PC’s dashboard, with private fields hidden. They are interface references, not promises that another
machine has the same packages, battery, playback state or appearance.

```bash
python3 -m unittest discover -s tests -v
bash -n poedeploy.sh
bash -n poedeploy-latest
```

Installer stages are defined in `poedeploy.sh`, with modular helpers under
`installer/` and terminal rendering/navigation under `ui/`. PoeDeck source and desktop tests live in its separate repository.
Contributions should keep sections independent, preserve user configuration and
include meaningful checks for changed behavior.

Useful guides: [boot/UKI/Secure Boot](docs/boot-and-secure-boot.md),
[kernel updates](docs/kernel-update-check.md), [network shares](docs/network-shares.md),
[MateBook audio](docs/matebook-audio.md),
[package search](docs/package-search.md), [themes](themes/README.md).
