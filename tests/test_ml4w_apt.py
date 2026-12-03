"""APT ML4W deployment checks in a disposable home directory."""
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys
import tarfile
import tempfile
import unittest
from unittest.mock import patch


ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location('ml4w_apt', ROOT / 'installer/ml4w-apt.py')
ML4W = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(ML4W)


class ML4WAptTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.home = self.root / 'home'
        self.home.mkdir()
        self.config = self.home / '.config'
        (self.config / 'hypr').mkdir(parents=True)
        self.lua = self.config / 'hypr/hyprland.lua'
        self.lua.write_text('-- old configuration\n-- BEGIN POEDECK\ndofile("dashboard.lua")\n-- END POEDECK\n')
        self.tools = self.root / 'tools'
        self.tools.mkdir()
        for executable in ML4W.TOOLS:
            (self.tools / executable).write_text('tool fixture')
        self.release = '3.1.4'
        self.commit = 'a' * 40
        source_root = f'dotfiles-{self.commit}'
        upstream = self.root / source_root / 'dotfiles/.config'
        for name in ML4W.DESKTOP:
            (upstream / name).mkdir(parents=True)
        (upstream / 'hypr/hyprland.lua').write_text('-- upstream lua\n')
        (upstream / 'ml4w/settings').mkdir()
        (upstream / 'ml4w/settings/launcher').write_text('walker\n')
        (upstream / 'ml4w/scripts').mkdir()
        (upstream / 'ml4w/scripts/ml4w-autostart').write_text('ml4w-walker start &\n')
        (upstream / 'fastfetch').mkdir()
        (upstream / 'fastfetch/config.jsonc').write_text('{"logo": {"source": "~/.config/ml4w/assets/ml4w.png"}}')
        profile = upstream / ML4W.SETTINGS_DIR / ML4W.SETTINGS_PROFILE
        profile.parent.mkdir(parents=True)
        profile.write_text('[{"group": "Waybar", "settings": []}]\n')
        fonts = self.root / source_root / ML4W.FIRA_SANS
        fonts.mkdir(parents=True)
        for name in ('FiraSans-Regular.ttf', 'FiraSans-SemiBold.ttf', 'OFL.txt'):
            (fonts / name).write_text(name)
        self.archive = self.root / 'ml4w.tar.gz'
        with tarfile.open(self.archive, 'w:gz') as target:
            target.add(self.root / source_root, arcname=source_root)

    def test_deploy_backs_up_config_and_keeps_poedeck_hook(self):
        hyprmod = self.config / 'hypr/hyprmod'
        profile = hyprmod / 'profiles/main'
        profile.mkdir(parents=True)
        (hyprmod / 'active_profile').write_text('main\n')
        (hyprmod / 'projection_preset').write_text('external\n')
        (profile / 'meta.json').write_text('{"name": "Main"}\n')
        generated = self.config / 'hypr/hyprland-gui.lua'
        generated.write_text('-- active monitor layout\n')
        custom = generated.with_name('custom.lua')
        custom.write_text('hl.config({ cursor = { no_hardware_cursors = 1 } })\n')
        (profile / generated.name).write_text(generated.read_text())
        gtk2 = self.home / '.gtkrc-2.0'
        gtk2.write_text('gtk-icon-theme-name="kora"\ngtk-font-name="JetBrains Mono 11"\n')
        data_home = self.home / 'data'
        with patch.dict(os.environ, XDG_DATA_HOME=str(data_home)), patch.object(ML4W.subprocess, 'run') as check:
            ML4W.deploy(self.archive, self.tools, self.home, self.release, self.commit)
        self.assertIn('-- upstream lua', self.lua.read_text())
        self.assertIn('dofile("dashboard.lua")', self.lua.read_text())
        self.assertEqual((self.config / 'ml4w/settings/launcher').read_text(), 'rofi\n')
        self.assertTrue((self.config / 'ml4w/poedeploy-bin/awww').is_file())
        fonts = data_home / 'fonts/poedeploy-ml4w-fira-sans'
        self.assertEqual(sorted(path.name for path in fonts.iterdir()),
                         ['FiraSans-Regular.ttf', 'FiraSans-SemiBold.ttf', 'OFL.txt'])
        check.assert_called_with(['fc-cache', '-f', str(fonts)], check=True)
        self.assertEqual(gtk2.read_text(),
                         'gtk-icon-theme-name="kora"\ngtk-font-name="Fira Sans Semi-Bold 11"\n')
        self.assertEqual((hyprmod / 'active_profile').read_text(), 'main\n')
        self.assertEqual((hyprmod / 'projection_preset').read_text(), 'external\n')
        self.assertEqual(json.loads((profile / 'meta.json').read_text()), {'name': 'Main'})
        self.assertEqual(generated.read_text(), '-- active monitor layout\n')
        self.assertEqual((profile / generated.name).read_text(), generated.read_text())
        self.assertIn('no_hardware_cursors = 1', custom.read_text())
        backups = list(self.config.glob('.poedeploy-ml4w/backup-*/hypr/hyprland.lua'))
        self.assertEqual(len(backups), 1)
        self.assertIn('-- old configuration', backups[0].read_text())

    def test_terminal_art_preserves_bash_config_and_ml4w_toggle_on_retry(self):
        bashrc = self.home / '.bashrc'
        bashrc.write_text('alias sample=true\n')
        with patch.object(ML4W.subprocess, 'run'):
            ML4W.deploy(self.archive, self.tools, self.home, self.release, self.commit)
            marker = self.config / 'ml4w/settings/hide-fastfetch'
            marker.touch()
            ML4W.deploy(self.archive, self.tools, self.home, self.release, self.commit)
        self.assertTrue(marker.is_file())
        self.assertIn('alias sample=true', bashrc.read_text())
        self.assertEqual(bashrc.read_text().count('# BEGIN POEDEPLOY ML4W FASTFETCH'), 1)
        self.assertIn('ml4w.png', (self.config / 'ml4w/fastfetch.jsonc').read_text())
        self.assertIn('alias sample=true', next(self.config.glob('.poedeploy-ml4w/backup-*/.bashrc')).read_text())
        subprocess.run(['bash', '-n', bashrc], check=True)

    def test_settings_profile_is_installed_and_existing_profiles_are_preserved(self):
        settings = self.config / ML4W.SETTINGS_DIR
        custom = settings / 'custom/settings.json'
        custom.parent.mkdir(parents=True)
        custom.write_text('[]\n')
        with patch.object(ML4W.subprocess, 'run'):
            ML4W.deploy(self.archive, self.tools, self.home, self.release, self.commit)
            profile = settings / ML4W.SETTINGS_PROFILE
            self.assertEqual(json.loads(profile.read_text())[0]['group'], 'Waybar')
            profile.write_text('[{"group": "My settings"}]\n')
            ML4W.deploy(self.archive, self.tools, self.home, self.release, self.commit)
        self.assertEqual(json.loads(custom.read_text()), [])
        self.assertEqual(json.loads(profile.read_text())[0]['group'], 'My settings')

    def test_welcome_hyprmod_install_falls_back_without_gum_and_holds_terminal(self):
        desktop = self.root / 'dotfiles-fixture'
        scripts = desktop / 'ml4w/scripts'
        scripts.mkdir(parents=True)
        installer = scripts / 'ml4w-install-hyprmod'
        installer.write_text('if gum confirm "Do you want to proceed?"; then\n:; fi\n')
        welcome = desktop / 'quickshell/WelcomeApp/WelcomeWindow.qml'
        welcome.parent.mkdir(parents=True)
        welcome.write_text('["kitty", "--class", "ml4w-install-hyprmod"]\n')
        ML4W.adapt_hyprmod_launcher(desktop)
        self.assertIn('read -r -p "Install HyprMod?', installer.read_text())
        self.assertIn('if confirm_hyprmod; then', installer.read_text())
        self.assertIn('"--hold"', welcome.read_text())

    def test_power_menu_starts_on_demand_and_reports_rejected_actions(self):
        scripts = self.config / 'ml4w/scripts'
        scripts.mkdir(parents=True)
        power = scripts / 'ml4w-power'
        power.write_text('#!/usr/bin/env bash\nprintf "upstream %s\\n" "$1"\n')
        power.chmod(0o755)
        button = self.config / 'quickshell/StatusbarApp/PowerModule.qml'
        button.parent.mkdir(parents=True)
        button.write_text('Quickshell.execDetached(["bash", "-c", "ml4w-powermenu toggle"])')
        ML4W.adapt_power_menu(self.config)
        self.assertIn('poedeploy-power", "menu"', button.read_text())

        bin_dir = self.home / '.local/bin'
        bin_dir.mkdir(parents=True)
        commands = {
            'ml4w-powermenu': 'case "$1" in toggle) exit 1;; start) touch "$HOME/ready";; open) test -f "$HOME/ready";; esac',
            'systemctl': 'printf "%s denied\\n" "$1" >&2; exit 1',
            'notify-send': 'printf "%s\\n" "$*" > "$HOME/notification"',
        }
        for name, command in commands.items():
            executable = bin_dir / name
            executable.write_text('#!/bin/sh\n' + command + '\n')
            executable.chmod(0o755)
        env = dict(os.environ, HOME=str(self.home), PATH=f'{bin_dir}:/usr/bin:/bin')
        subprocess.run([scripts / 'poedeploy-power', 'menu'], env=env, check=True)
        for flag, action in (('-r', 'reboot'), ('-p', 'poweroff')):
            with self.subTest(action=action):
                result = subprocess.run([power, flag], env=env, capture_output=True, text=True)
                self.assertEqual(result.returncode, 1)
                self.assertIn(f'{action} denied', result.stderr)
                self.assertIn(f'{action} denied', (self.home / 'notification').read_text())
        result = subprocess.check_output([power, '-l'], env=env, text=True)
        self.assertEqual(result, 'upstream -l\n')

    def test_gtk_uses_bibata_when_the_cursor_is_installed(self):
        desktop = self.root / 'desktop'
        desktop.mkdir()
        gtk = self.config / 'gtk-3.0'
        gtk.mkdir()
        (gtk / 'settings.ini').write_text(
            '[Settings]\ngtk-cursor-theme-name=Adwaita\ngtk-font-name=JetBrains Mono 11\n')
        cursor = self.root / 'left_ptr'
        cursor.touch()
        with patch.object(ML4W, 'BIBATA_CURSOR', cursor):
            ML4W.stage_gtk_settings(desktop, self.config)
        for version in ('3.0', '4.0'):
            settings = (desktop / f'gtk-{version}/settings.ini').read_text()
            self.assertIn('gtk-cursor-theme-name=Bibata-Modern-Ice', settings)
            self.assertIn('gtk-font-name=Fira Sans Semi-Bold 11', settings)
            self.assertNotIn('JetBrains Mono', settings)
        self.assertIn('Adwaita', (gtk / 'settings.ini').read_text())

    def test_gtk_keeps_kali_symlinks_over_conflicting_upstream_files(self):
        desktop = self.root / 'desktop'
        staged = desktop / 'gtk-4.0'
        (staged / 'assets').mkdir(parents=True)
        (staged / 'gtk.css').write_text('upstream stylesheet')
        (staged / 'assets/icon.svg').touch()
        (staged / 'extra.css').touch()
        current = self.config / 'gtk-4.0'
        current.mkdir()
        for name in ('gtk.css', 'assets'):
            (current / name).symlink_to(self.root / 'Kali-Green-Dark' / name)
        ML4W.stage_gtk_settings(desktop, self.config)
        for name in ('gtk.css', 'assets'):
            self.assertEqual((staged / name).readlink(), (current / name).readlink())
        self.assertTrue((staged / 'extra.css').is_file())
        self.assertTrue((staged / 'settings.ini').is_file())

    def test_gtk_migrates_kali_default_icons_and_preserves_custom_theme(self):
        desktop = self.root / 'desktop'
        desktop.mkdir()
        for version, icons in (('3.0', 'Adwaita+Flat-Remix-Blue'), ('4.0', 'MyIcons')):
            gtk = self.config / f'gtk-{version}'
            gtk.mkdir()
            (gtk / 'settings.ini').write_text(
                f'[Settings]\ngtk-theme-name=MyWidgets\ngtk-icon-theme-name={icons}\n')
        papirus = self.root / 'index.theme'
        papirus.touch()
        with patch.object(ML4W, 'PAPIRUS_DARK', papirus):
            ML4W.stage_gtk_settings(desktop, self.config)
        gtk3 = (desktop / 'gtk-3.0/settings.ini').read_text()
        gtk4 = (desktop / 'gtk-4.0/settings.ini').read_text()
        self.assertIn('gtk-icon-theme-name=Papirus-Dark', gtk3)
        self.assertIn('gtk-theme-name=MyWidgets', gtk3)
        self.assertIn('gtk-icon-theme-name=MyIcons', gtk4)

    def test_gtk_defaults_to_kora_when_installed(self):
        desktop = self.root / 'desktop'
        desktop.mkdir()
        gtk = self.config / 'gtk-3.0'
        gtk.mkdir()
        (gtk / 'settings.ini').write_text('[Settings]\ngtk-icon-theme-name=Adwaita+Flat-Remix-Blue\n')
        with patch.dict(os.environ, {'POEDEPLOY_KORA_READY': 'true'}):
            ML4W.stage_gtk_settings(desktop, self.config)
        for version in ('gtk-3.0', 'gtk-4.0'):
            self.assertIn('gtk-icon-theme-name=kora', (desktop / version / 'settings.ini').read_text())

    def test_kora_helper_reuses_installed_theme_and_keeps_custom_icons(self):
        data = self.root / 'data'
        theme = data / 'icons/kora/index.theme'
        theme.parent.mkdir(parents=True)
        theme.touch()
        gtk = self.config / 'gtk-4.0'
        gtk.mkdir()
        custom = gtk / 'settings.ini'
        custom.write_text('[Settings]\ngtk-icon-theme-name=MyIcons\n')
        command = [sys.executable, str(ROOT / 'installer/kora-icons.py'), '--gtk-default']
        subprocess.run(command, check=True, env={**os.environ, 'XDG_CONFIG_HOME': str(self.config),
                                                'XDG_DATA_HOME': str(data)})
        self.assertIn('gtk-icon-theme-name=kora', (self.config / 'gtk-3.0/settings.ini').read_text())
        self.assertIn('gtk-icon-theme-name=MyIcons', custom.read_text())

    def test_kitty_adds_style_without_replacing_existing_configuration(self):
        desktop = self.root / 'kitty-fixture'
        (desktop / 'kitty').mkdir(parents=True)
        staged = desktop / 'kitty/kitty.conf'
        staged.write_text('font_family JetBrainsMono Nerd Font\n')
        current = self.config / 'kitty'
        current.mkdir()
        (current / 'colors-matugen.conf').write_text('background #123456\n')
        with patch.object(ML4W.subprocess, 'check_output', return_value='DejaVu Sans'):
            self.assertTrue(ML4W.stage_kitty_config(desktop, self.config))
        self.assertEqual(staged.read_text(), 'font_family JetBrains Mono\n')
        self.assertEqual((desktop / 'kitty/colors-matugen.conf').read_text(), 'background #123456\n')
        (current / 'kitty.conf').write_text('font_family JetBrains Mono\n')
        staged.write_text('font_family JetBrainsMono Nerd Font\n')
        with patch.object(ML4W.subprocess, 'check_output', return_value='JetBrainsMono Nerd Font'):
            self.assertTrue(ML4W.stage_kitty_config(desktop, self.config))
        self.assertEqual(staged.read_text(), 'font_family JetBrainsMono Nerd Font\n')
        (current / 'kitty.conf').write_text('font_size 16\n')
        self.assertFalse(ML4W.stage_kitty_config(desktop, self.config))
        self.assertEqual((current / 'kitty.conf').read_text(), 'font_size 16\n')

    def test_dark_mode_keys_are_seeded_without_overwriting_gtk_preferences(self):
        desktop = self.root / 'gtk-fixture'
        desktop.mkdir()
        gtk3 = self.config / 'gtk-3.0'
        gtk3.mkdir()
        (gtk3 / 'settings.ini').write_text('[Settings]\ngtk-theme-name=Adwaita\n')
        self.assertEqual(ML4W.stage_gtk_settings(desktop, self.config), ('gtk-3.0', 'gtk-4.0'))
        result = (desktop / 'gtk-3.0/settings.ini').read_text()
        self.assertIn('gtk-theme-name=Adwaita', result)
        self.assertIn('gtk-application-prefer-dark-theme=1', result)
        self.assertIn('gtk-application-prefer-dark-theme=true',
                      (desktop / 'gtk-4.0/settings.ini').read_text())

    def test_stable_profile_tracks_the_tag_returned_by_upstream(self):
        manifest = self.root / 'stable.dotinst'
        profile = {'id': 'com.ml4w.dotfiles.stable',
                   'source': 'https://github.com/mylinuxforwork/dotfiles.git',
                   'subfolder': 'dotfiles', 'tag': '2.17'}
        for release in ('2.17', '3.1.4'):
            profile['tag'] = release
            manifest.write_text(json.dumps(profile))
            self.assertEqual(ML4W.stable_tag(manifest), release)
        profile['source'] = 'https://example.org/dotfiles.git'
        manifest.write_text(json.dumps(profile))
        with self.assertRaises(ValueError):
            ML4W.stable_tag(manifest)

    def test_walker_is_selected_only_when_installer_reports_success(self):
        with patch.object(ML4W.subprocess, 'run'):
            ML4W.deploy(self.archive, self.tools, self.home, self.release, self.commit,
                        walker_ready=True)
        self.assertEqual((self.config / 'ml4w/settings/launcher').read_text(), 'walker\n')

    def test_validation_failure_leaves_active_desktop_intact(self):
        before = self.lua.read_bytes()
        with patch.object(ML4W.subprocess, 'run', side_effect=RuntimeError('bad config')):
            with self.assertRaisesRegex(RuntimeError, 'bad config'):
                ML4W.deploy(self.archive, self.tools, self.home, self.release, self.commit)
        self.assertEqual(self.lua.read_bytes(), before)
        self.assertFalse((self.config / 'ml4w').exists())
