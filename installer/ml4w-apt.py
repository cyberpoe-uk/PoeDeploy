"""Deploy the reviewed ML4W desktop subset, with rollback and per-user tools."""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile


DESKTOP = ('hypr', 'ml4w', 'matugen', 'quickshell', 'waybar', 'rofi', 'swaync')
SETTINGS_DIR = 'ml4w-dotfiles-settings'
SETTINGS_PROFILE = Path('com.ml4w.dotfiles/settings.json')
TOOLS = ('matugen', 'awww', 'awww-daemon')
BIBATA_CURSOR = Path('/usr/share/icons/Bibata-Modern-Ice/cursors/left_ptr')
PAPIRUS_DARK = Path('/usr/share/icons/Papirus-Dark/index.theme')
FIRA_SANS = Path('setup/fonts/Fira_Sans')
GTK_FONT = 'Fira Sans Semi-Bold 11'
FASTFETCH_HOOK = '''
# BEGIN POEDEPLOY ML4W FASTFETCH
if [[ $- == *i* && -t 1 && -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" &&
      ! -e "$HOME/.config/ml4w/settings/hide-fastfetch" &&
      -r "$HOME/.config/ml4w/fastfetch.jsonc" ]] && command -v fastfetch >/dev/null; then
    fastfetch --config "$HOME/.config/ml4w/fastfetch.jsonc"
fi
# END POEDEPLOY ML4W FASTFETCH
'''


def preserve_hook(previous, replacement, begin, end):
    if not previous.is_file():
        return
    match = re.search(r'(?ms)^' + re.escape(begin) + r'\n.*?^' + re.escape(end) + r'$', previous.read_text())
    if match:
        with replacement.open('a') as stream:
            stream.write('\n\n' + match[0] + '\n')


def preserve_hyprmod(previous, replacement):
    profiles = previous / 'hyprmod'
    if profiles.is_dir() and not profiles.is_symlink():
        target = replacement / profiles.name
        target.mkdir(exist_ok=True)
        overlay_config(profiles, target)
    for name in ('hyprland-gui.lua', 'hyprland-gui.conf'):
        managed = previous / name
        if managed.is_file() and not managed.is_symlink():
            shutil.copy2(managed, replacement / name)


def stable_tag(manifest):
    profile = json.loads(manifest.read_text())
    if (profile.get('id') != 'com.ml4w.dotfiles.stable'
            or profile.get('source') != 'https://github.com/mylinuxforwork/dotfiles.git'
            or profile.get('subfolder') != 'dotfiles'):
        raise ValueError('Unexpected ML4W stable profile.')
    tag = profile.get('tag')
    if not isinstance(tag, str) or not re.fullmatch(r'v?[0-9]+(?:\.[0-9]+){1,3}', tag):
        raise ValueError('The ML4W stable profile has no supported release tag.')
    return tag


def adapt_hyprmod_launcher(desktop):
    installer = desktop / 'ml4w/scripts/ml4w-install-hyprmod'
    if installer.is_file():
        text = installer.read_text()
        prompt = 'if gum confirm "Do you want to proceed?"; then'
        fallback = """confirm_hyprmod() {
    if command -v gum >/dev/null 2>&1; then
        gum confirm --default=true "Do you want to proceed?"
        return $?
    fi
    local answer
    read -r -p "Install HyprMod? [Y/n]: " answer || return 1
    [[ -z "$answer" || "$answer" =~ ^([Yy]|[Yy][Ee][Ss])$ ]]
}
if confirm_hyprmod; then"""
        if prompt in text:
            installer.write_text(text.replace(prompt, fallback, 1))

    welcome = desktop / 'quickshell/WelcomeApp/WelcomeWindow.qml'
    if welcome.is_file():
        text = welcome.read_text()
        lines = [line.replace('["kitty", "--class"', '["kitty", "--hold", "--class"')
                 if 'ml4w-install-hyprmod' in line else line
                 for line in text.splitlines(keepends=True)]
        welcome.write_text(''.join(lines))


def adapt_power_menu(desktop):
    scripts = desktop / 'ml4w/scripts'
    power = scripts / 'ml4w-power'
    if not power.is_file():
        return
    helper = scripts / 'poedeploy-power'
    shutil.copyfile(Path(__file__).with_name('ml4w-power-apt.sh'), helper)
    helper.chmod(0o755)
    text = power.read_text()
    shebang, separator, body = text.partition('\n')
    power.write_text(shebang + separator + '''case "${1:-}" in
    -r|--reboot) exec "$HOME/.config/ml4w/scripts/poedeploy-power" reboot ;;
    -p|--poweroff) exec "$HOME/.config/ml4w/scripts/poedeploy-power" poweroff ;;
esac

''' + body)
    for path in ('StatusbarApp/PowerModule.qml', 'WelcomeApp/WelcomeWindow.qml'):
        component = desktop / 'quickshell' / path
        if component.is_file():
            text = component.read_text()
            component.write_text(text.replace(
                '["bash", "-c", "ml4w-powermenu toggle"]',
                '[Quickshell.env("HOME") + "/.config/ml4w/scripts/poedeploy-power", "menu"]'))


def stage_kitty_config(desktop, config):
    source = desktop / 'kitty/kitty.conf'
    current = config / 'kitty'
    if not source.is_file() or current.is_symlink() or (current.exists() and not current.is_dir()):
        return False
    entry = current / 'kitty.conf'
    upstream = source.read_text()
    fallback = re.sub(r'(?m)^font_family[ \t]+JetBrainsMono Nerd Font[ \t]*$',
                      'font_family JetBrains Mono', upstream)
    if entry.is_symlink() or (entry.exists() and
                             (not entry.is_file() or entry.read_text() != fallback)):
        return False
    families = subprocess.check_output(
        ['fc-match', '-f', '%{family}', 'JetBrainsMono Nerd Font'], text=True
    ).split(',')
    if current.is_dir():
        overlay_config(current, desktop / 'kitty')
    source.write_text(upstream if 'JetBrainsMono Nerd Font' in families else fallback)
    return True


def overlay_config(current, target):
    # Remove conflicting archive entries in staging before overlaying user files.
    for entry in current.iterdir():
        destination = target / entry.name
        if destination.is_dir() and not destination.is_symlink():
            if entry.is_dir() and not entry.is_symlink():
                overlay_config(entry, destination)
                continue
            shutil.rmtree(destination)
        elif destination.exists() or destination.is_symlink():
            destination.unlink()
        if entry.is_symlink():
            destination.symlink_to(entry.readlink())
        elif entry.is_dir():
            shutil.copytree(entry, destination, symlinks=True)
        else:
            shutil.copy2(entry, destination)


def stage_gtk_settings(desktop, config):
    staged = []
    for name, default in (('gtk-3.0', '1'), ('gtk-4.0', 'true')):
        current = config / name
        settings = current / 'settings.ini'
        if current.is_symlink() or settings.is_symlink():
            continue
        target = desktop / name
        target.mkdir(exist_ok=True)
        if current.is_dir():
            overlay_config(current, target)
        output = target / 'settings.ini'
        text = output.read_text() if output.is_file() else '[Settings]\n'
        key = 'gtk-application-prefer-dark-theme'
        if re.search(r'(?m)^\s*' + key + r'\s*=', text):
            text = re.sub(r'(?m)^[ \t]*' + key + r'[ \t]*=[ \t]*', key + '=', text)
        elif re.search(r'(?m)^\[Settings\][ \t]*$', text):
            text = re.sub(r'(?m)^\[Settings\][ \t]*$', f'[Settings]\n{key}={default}', text, count=1)
        else:
            text += f'\n[Settings]\n{key}={default}\n'
        font_setting = r'(?m)^[ \t]*gtk-font-name[ \t]*=.*$'
        if re.search(font_setting, text):
            text = re.sub(font_setting, f'gtk-font-name={GTK_FONT}', text)
        else:
            text = re.sub(r'(?m)^\[Settings\][ \t]*$',
                          f'[Settings]\ngtk-font-name={GTK_FONT}', text, count=1)
        if BIBATA_CURSOR.is_file():
            cursor_setting = r'(?m)^[ \t]*gtk-cursor-theme-name[ \t]*=.*$'
            if re.search(cursor_setting, text):
                text = re.sub(cursor_setting, 'gtk-cursor-theme-name=Bibata-Modern-Ice', text)
            else:
                text = re.sub(r'(?m)^\[Settings\][ \t]*$',
                              '[Settings]\ngtk-cursor-theme-name=Bibata-Modern-Ice', text, count=1)
        kora_ready = os.environ.get('POEDEPLOY_KORA_READY') == 'true'
        default_icons = 'kora' if kora_ready else 'Papirus-Dark' if PAPIRUS_DARK.is_file() else None
        if default_icons:
            icon_setting = r'(?m)^[ \t]*gtk-icon-theme-name[ \t]*=[ \t]*([^\n]*)$'
            icon = re.search(icon_setting, text)
            if icon is None:
                text = re.sub(r'(?m)^\[Settings\][ \t]*$',
                              f'[Settings]\ngtk-icon-theme-name={default_icons}', text, count=1)
            elif icon[1].strip() == 'Adwaita+Flat-Remix-Blue' or (kora_ready and icon[1].strip() == 'Adwaita'):
                text = re.sub(icon_setting, f'gtk-icon-theme-name={default_icons}', text, count=1)
        output.write_text(text)
        staged.append(name)
    return tuple(staged)


def stage_gtk2_font(desktop, home):
    current = home / '.gtkrc-2.0'
    if current.is_symlink() or (current.exists() and not current.is_file()):
        return False
    text = current.read_text() if current.is_file() else ''
    assignment = f'gtk-font-name="{GTK_FONT}"'
    text, count = re.subn(r'(?m)^[ \t]*gtk-font-name[ \t]*=.*$', assignment, text)
    if not count:
        text = (text.rstrip('\n') + '\n' if text else '') + assignment + '\n'
    (desktop / current.name).write_text(text)
    return True


def stage_terminal_art(desktop, bashrc):
    fetch = desktop / 'fastfetch/config.jsonc'
    if not fetch.is_file():
        return False
    fetch.rename(desktop / 'ml4w/fastfetch.jsonc')
    if bashrc.is_symlink() or (bashrc.exists() and not bashrc.is_file()):
        print('Skipped ML4W startup artwork hook because ~/.bashrc is linked or is not a regular file.')
        return False
    staged = desktop / '.bashrc'
    if bashrc.is_file():
        shutil.copy2(bashrc, staged)
        text = staged.read_text()
    else:
        text = ''
    if '# BEGIN POEDEPLOY ML4W FASTFETCH' in text:
        return False
    staged.write_text(text.rstrip('\n') + '\n' + FASTFETCH_HOOK)
    return True


def stage_settings_profile(desktop, config):
    source = desktop / SETTINGS_DIR
    if not (source / SETTINGS_PROFILE).is_file():
        print('ML4W Settings profile is absent from the selected release.')
        return False
    current = config / SETTINGS_DIR
    profile = current / SETTINGS_PROFILE
    if current.is_symlink() or (current.exists() and not current.is_dir()) or profile.exists():
        return False
    if profile.is_symlink() or profile.parent.is_symlink():
        return False
    data = json.loads((source / SETTINGS_PROFILE).read_text())
    if not isinstance(data, list) or not data:
        raise RuntimeError('The bundled ML4W Settings profile has no settings groups.')
    if current.is_dir():
        overlay_config(current, source)
    return True


def install_fira_sans(source, home):
    data_home = Path(os.environ.get('XDG_DATA_HOME') or home / '.local/share')
    destination = data_home / 'fonts/poedeploy-ml4w-fira-sans'
    fonts = sorted(source.glob('FiraSans-*.ttf'))
    license_file = source / 'OFL.txt'
    if source / 'FiraSans-SemiBold.ttf' not in fonts or not license_file.is_file():
        raise RuntimeError('The ML4W archive is missing Fira Sans Semi-Bold or its license.')
    destination.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='.staging-', dir=destination) as staging:
        for file in (*fonts, license_file):
            staged = Path(staging) / file.name
            shutil.copyfile(file, staged)
            staged.chmod(0o644)
            staged.replace(destination / file.name)
    subprocess.run(['fc-cache', '-f', str(destination)], check=True)


def deploy(archive, tools, home, release, commit, walker_ready=False):
    config = home / '.config'
    config.mkdir(exist_ok=True)
    profile = config / '.poedeploy-ml4w'
    profile.mkdir(exist_ok=True)
    backup = Path(tempfile.mkdtemp(prefix='backup-', dir=profile))
    with tempfile.TemporaryDirectory(prefix='staging-', dir=profile) as staging_path:
        staging = Path(staging_path)
        archive_root = f'dotfiles-{commit}'
        prefix = f'{archive_root}/dotfiles/.config/'
        font_prefix = f'{archive_root}/{FIRA_SANS}/'
        with tarfile.open(archive, 'r:gz') as source:
            members = [m for m in source.getmembers()
                       if m.name.startswith(prefix) and m.name[len(prefix):].split('/')[0] in (*DESKTOP, SETTINGS_DIR, 'kitty', 'gtk-3.0', 'gtk-4.0', 'fastfetch')]
            if any(not (m.isdir() or m.isfile()) for m in members):
                raise RuntimeError('Unexpected archive link or special file in ML4W configuration.')
            for member in source.getmembers():
                if not member.name.startswith(font_prefix):
                    continue
                name = member.name[len(font_prefix):]
                if re.fullmatch(r'FiraSans-[A-Za-z]+\.ttf|OFL\.txt', name):
                    if not member.isfile():
                        raise RuntimeError('Unexpected archive link or special file in ML4W Fira Sans fonts.')
                    members.append(member)
            source.extractall(staging, members=members, filter='data')
        desktop = staging / prefix
        if not all((desktop / name).is_dir() for name in DESKTOP):
            raise RuntimeError('The ML4W archive is missing desktop files.')
        paths = (*DESKTOP, 'kitty') if stage_kitty_config(desktop, config) else DESKTOP
        paths += stage_gtk_settings(desktop, config)
        if stage_settings_profile(desktop, config):
            paths += (SETTINGS_DIR,)
        targets = {name: config / name for name in paths}
        if stage_gtk2_font(desktop, home):
            targets['.gtkrc-2.0'] = home / '.gtkrc-2.0'
        bashrc = home / '.bashrc'
        if stage_terminal_art(desktop, bashrc):
            targets[bashrc.name] = bashrc
        staged_tools = desktop / 'ml4w' / 'poedeploy-bin'
        staged_tools.mkdir()
        for tool in TOOLS:
            shutil.copy2(tools / tool, staged_tools / tool)

        lua = desktop / 'hypr/hyprland.lua'
        lua.write_text(
            'hl.env("PATH", os.getenv("HOME") .. "/.config/ml4w/poedeploy-bin:"'
            ' .. os.getenv("HOME") .. "/.local/bin:" .. (os.getenv("PATH") or "/usr/bin:/bin"))\n' + lua.read_text())
        launcher = desktop / 'ml4w/settings/launcher'
        if not launcher.is_file():
            raise RuntimeError('ML4W launcher setting is missing.')
        launcher.write_text('walker\n' if walker_ready else 'rofi\n')
        hide_fastfetch = config / 'ml4w/settings/hide-fastfetch'
        if hide_fastfetch.is_file():
            (desktop / 'ml4w/settings/hide-fastfetch').touch()
        # The Ubuntu post-install hook fetches these standalone add-ons.
        # Start an add-on only when the user already has it.
        startup = desktop / 'ml4w/scripts/ml4w-autostart'
        text = startup.read_text()
        for app in ('ml4w-dock', 'ml4w-powermenu', 'ml4w-walker'):
            text = text.replace(f'{app} start &',
                                f'command -v {app} >/dev/null && {app} start &')
        startup.write_text(text)
        adapt_hyprmod_launcher(desktop)
        adapt_power_menu(desktop)
        preserve_hook(config / 'hypr/hyprland.lua', lua, '-- BEGIN POEDECK', '-- END POEDECK')
        preserve_hook(config / 'matugen/config.toml', desktop / 'matugen/config.toml',
                      '# BEGIN POEDECK', '# END POEDECK')
        for file in (desktop / 'hypr').rglob('*.lua'):
            subprocess.run(['luac5.4', '-p', str(file)], check=True)
        preserve_hyprmod(config / 'hypr', desktop / 'hypr')
        custom = config / 'hypr/custom.lua'
        if custom.is_file() or custom.is_symlink():
            staged_custom = desktop / 'hypr/custom.lua'
            staged_custom.unlink(missing_ok=True)
            shutil.copy2(custom, staged_custom, follow_symlinks=False)

        install_fira_sans(staging / archive_root / FIRA_SANS, home)
        moved = []
        activated = []
        try:
            for name, target in targets.items():
                if target.exists() or target.is_symlink():
                    target.rename(backup / name)
                    moved.append(name)
                (desktop / name).rename(target)
                activated.append(name)
            (backup / 'installed.json').write_text(json.dumps({'release': release, 'commit': commit, 'paths': activated}))
        except BaseException:
            for name in reversed(activated):
                targets[name].rename(desktop / name)
            for name in reversed(moved):
                (backup / name).rename(targets[name])
            raise
    print(f'Previous desktop configuration: {backup}')


def apply_session_font():
    if not os.environ.get('DBUS_SESSION_BUS_ADDRESS'):
        return
    commands = (
        ['gsettings', 'set', 'org.gnome.desktop.interface', 'font-name', GTK_FONT],
        ['xfconf-query', '--channel', 'xsettings', '--property', '/Gtk/FontName',
         '--create', '--type', 'string', '--set', GTK_FONT],
    )
    for command in commands:
        if shutil.which(command[0]):
            try:
                subprocess.run(command, check=True, timeout=5)
            except (OSError, subprocess.SubprocessError) as error:
                print(f'Could not apply the desktop font through {command[0]}: {error}', file=sys.stderr)


if __name__ == '__main__':
    if sys.argv[1] == '--profile':
        print(stable_tag(Path(sys.argv[2])))
    elif sys.argv[1] == '--apply-session-font':
        apply_session_font()
    else:
        deploy(Path(sys.argv[1]), Path(sys.argv[2]), Path.home(), sys.argv[3], sys.argv[4],
               len(sys.argv) > 5 and sys.argv[5] == 'true')
        apply_session_font()
