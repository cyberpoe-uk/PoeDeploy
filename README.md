<p align="center">
  <img src="assets/poedeploy-logo-new.png" alt="PoeDeploy" width="480">
</p>

PoeDeploy is an interactive setup tool for an existing Linux installation.
Use it to add a desktop, install apps, connect network shares, or set up
supported hardware and boot features. You can select a single job or review
a full setup plan.

[Get started](#get-started) · [Choose what to install](#choose-what-to-install) ·
[Examples](#examples) · [Compatibility](#compatibility)

## Get started

Run this as your normal desktop user. PoeDeploy asks for sudo when a selected
step needs it.

```bash
bash <(curl -fsSL https://cyberpoe.uk/poedeploy-latest)
```

The launcher selects the same latest published stable tag on Arch, Debian,
Kali and Ubuntu. On APT it downloads the tagged archive without installing Git.

<p align="center">
  <img src="assets/screenshots/installer-welcome.png" alt="PoeDeploy welcome menu with Choose sections and Full setup" width="850">
</p>

To inspect or test the current code from a checkout:

```bash
git clone https://github.com/cyberpoe-uk/PoeDeploy.git
cd PoeDeploy
bash poedeploy.sh --preview
```

Run `bash poedeploy.sh` for interactive setup. On an APT system,
`bash poedeploy.sh --plan` prints a read-only inventory.

## Choose what to install

1. Choose **Choose sections** to pick specific jobs, or **Full setup** to go
   through the available stages.
2. Use the arrow keys or `j` and `k` to move, Space to select, and Enter to continue.
   Esc or Backspace takes you back. The menu marks items that are already
   installed or unavailable.
3. Review the plan and select **Install selected sections** when you’re ready.
   Optional apps start unselected.

<p align="center">
  <img src="assets/screenshots/setup-sections.png" alt="Setup sections showing desktop, networking, boot, and hardware options" width="850">
</p>

The progress screen shows what is running. Press **L** for the live log and
**Q** or Esc to return. PoeDeploy hands the terminal to installers such as
ML4W and PoeDeck, then returns to the setup screen. The log is usually at
`/var/log/poedeploy.log` or `~/.local/state/poedeploy/poedeploy.log`.

<p align="center">
  <img src="assets/screenshots/installer-preview.png" alt="Read-only preview of PoeDeploy’s setup review, progress, and results" width="850">
</p>

## Examples

| I want to… | Select in PoeDeploy |
| --- | --- |
| Add the workspace dashboard | **PoeDeck desktop dashboard** runs PoeDeck’s own installer. See the [PoeDeck guide](https://github.com/cyberpoe-uk/PoeDeck#readme). |
| Set up my Hyprland desktop | **ML4W desktop** installs the supported desktop configuration and uses Kora as its default GTK icon theme where applicable. Existing custom icon themes are preserved. |
| Install a few apps | **Optional applications** lets you pick apps such as Firefox, VLC, LocalSend, or Thunderbird individually. The available sources depend on the distribution. |
| Connect a NAS share | **SMB / NFS shares** checks the connection and access before saving the mount. [Share setup guide](docs/network-shares.md) |
| Prepare system snapshots | **Timeshift** installs the snapshot tool. Choose the storage location and schedule in Timeshift. |
| Add Tailscale | **Tailscale** installs its service and can add the tray on supported desktops. Sign in to your tailnet after setup. |
| Change boot appearance or signing on Arch | Choose **Plymouth**, **UKI**, or **Secure Boot** as needed. Review the [boot guide](docs/boot-and-secure-boot.md) first. |

<p align="center">
  <img src="assets/screenshots/optional-applications.png" alt="Optional applications with individually selectable packages" width="850">
</p>

A full setup may include system updates, GPU drivers, networking, the login
screen, and hardware-specific stages. The Huawei MateBook audio workaround
appears only for matching hardware. [MateBook audio guide](docs/matebook-audio.md)

## Compatibility

| System | What to expect |
| --- | --- |
| **Arch Linux** | Stable path through Pacman, with optional AUR apps and Arch-specific boot stages. |
| **Debian, Kali, and Ubuntu** | APT setup. PoeDeploy checks package availability and simulates transactions before applying them. Supported sections depend on the distribution and repositories. |
| **Hyprland** | Desktop integrations depend on the installed Hyprland version and configuration. The managed ML4W APT desktop preview targets supported Debian and Kali setups. |

See the [distribution compatibility matrix](docs/distribution-compatibility.md)
for requirements, supported stages, and what has been tested.

The screenshots were captured on an Arch machine. The progress image uses
PoeDeploy’s read-only preview.

## Development

```bash
python3 -m unittest discover -s tests -v
bash -n poedeploy.sh
bash -n poedeploy-latest
```

PoeDeploy is AI-assisted. When reporting an issue, include your distribution,
PoeDeploy version, the selected stage, and the relevant log output with private
details removed.
