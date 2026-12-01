"""Install the reviewed Kora icon theme for the current user."""
import argparse
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile


def ensure_kora_icons():
    data_home = Path(os.environ.get('XDG_DATA_HOME') or Path.home() / '.local/share')
    icon_dir = data_home / 'icons'
    system_dirs = (os.environ.get('XDG_DATA_DIRS') or '/usr/local/share:/usr/share').split(':')
    search_paths = [icon_dir, Path.home() / '.icons', *(Path(path) / 'icons' for path in system_dirs if path)]
    if any((path / 'kora/index.theme').is_file() for path in search_paths):
        return True

    target = icon_dir / 'kora'
    try:
        icon_dir.mkdir(parents=True, exist_ok=True)
        if target.exists() or target.is_symlink():
            raise OSError(f'{target} exists without a valid icon theme')
        with tempfile.TemporaryDirectory(prefix='.poedeck-kora-', dir=icon_dir) as staging:
            source = Path(staging) / 'source'
            git_options = {'env': {**os.environ, 'GIT_TERMINAL_PROMPT': '0'},
                           'capture_output': True, 'text': True}
            subprocess.run(['git', 'clone', '--quiet', '--depth', '1', '--branch', 'v2.0.6',
                 'https://github.com/bikass/kora.git', source], check=True, timeout=45, **git_options)
            revision = subprocess.run(['git', '-C', source, 'rev-parse', 'HEAD'], check=True, timeout=5, **git_options).stdout.strip()
            if revision != '58ed0dd8bfda26fbff0b424c46c9bd2c43fa1527':
                raise ValueError('The Kora release did not match the expected commit')
            theme = source / 'kora'
            if not (theme / 'index.theme').is_file():
                raise ValueError('The Kora release did not contain an icon theme')
            try:
                theme.rename(target)
            except OSError:
                if not (target / 'index.theme').is_file():
                    raise
        print('Kora icons are available for this user.')
        return True
    except (OSError, ValueError, subprocess.SubprocessError) as exc:
        print(f'WARNING: Could not install Kora icons. Keeping the current icon theme. {exc}',
              file=sys.stderr)
        return False


def set_gtk_defaults():
    config = Path(os.environ.get('XDG_CONFIG_HOME') or Path.home() / '.config')
    icon_setting = re.compile(r'(?m)^[ \t]*gtk-icon-theme-name[ \t]*=[ \t]*([^\n]*)$')
    for version in ('gtk-3.0', 'gtk-4.0'):
        directory = config / version
        settings = directory / 'settings.ini'
        if directory.is_symlink() or settings.is_symlink():
            continue
        directory.mkdir(parents=True, exist_ok=True)
        text = settings.read_text() if settings.exists() else '[Settings]\n'
        match = icon_setting.search(text)
        if match and match[1].strip() not in ('Adwaita', 'Adwaita+Flat-Remix-Blue'):
            continue
        if match:
            updated = icon_setting.sub('gtk-icon-theme-name=kora', text, count=1)
        else:
            updated, count = re.subn(r'(?m)^\[Settings\][ \t]*$', '[Settings]\ngtk-icon-theme-name=kora', text, count=1)
            if not count:
                updated = text.rstrip() + '\n\n[Settings]\ngtk-icon-theme-name=kora\n'
        settings.write_text(updated)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--gtk-default', action='store_true')
    args = parser.parse_args()
    if not ensure_kora_icons():
        return 1
    if args.gtk_default:
        try:
            set_gtk_defaults()
        except OSError as exc:
            print(f'WARNING: Could not set the GTK icon default: {exc}', file=sys.stderr)
            return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
