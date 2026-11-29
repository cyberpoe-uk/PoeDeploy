#!/usr/bin/env python3
"""Remove a managed PoeDash install after PoeDeck is installed."""
import fcntl
import json
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import time


def run(*args):
    subprocess.run(args, check=True, timeout=40)


def clean_waybar(config, legacy, backup):
    if not config.is_file() or config.is_symlink():
        return
    text = config.read_text()
    control = str(legacy / 'scripts/dashboard-control.py')
    modules = r'"custom/poedash(?:-update)?"'
    definition = re.compile(r'(?m)^[ \t]*' + modules + r'\s*:\s*\{[^\n]*\},?[ \t]*\n')
    cleaned = definition.sub(lambda match: '' if control in match[0] else match[0], text)
    if cleaned == text:
        return
    placement = re.compile(r'("modules-(?:left|center|right)"\s*:\s*\[)([^\]]*)(\])')
    cleaned = placement.sub(
        lambda match: match[1] + re.sub(modules + r'\s*,|,\s*' + modules + r'|' + modules,
                                        '', match[2]) + match[3],
        cleaned,
    )
    shutil.copy2(config, backup / ('waybar-' + config.name))
    with tempfile.NamedTemporaryFile(mode='w', dir=config.parent, delete=False) as stream:
        temporary = Path(stream.name)
        try:
            stream.write(cleaned)
            stream.close()
            temporary.chmod(stat.S_IMODE(config.stat().st_mode))
            temporary.replace(config)
        finally:
            temporary.unlink(missing_ok=True)


def retire(config, state, cache):
    legacy = config / 'poedash'
    if not legacy.exists():
        return
    installer = legacy / 'poedash.py'
    manifest = legacy / 'install.json'
    identity = legacy / 'dashboard-id'
    if (legacy.is_symlink() or not installer.is_file() or installer.is_symlink()
            or not manifest.is_file() or (identity.is_file() and identity.read_text().strip() != 'poedash')):
        raise RuntimeError(f'Cannot identify a managed PoeDash installation at {legacy}.')
    if not isinstance(json.loads(manifest.read_text()), dict):
        raise RuntimeError('The PoeDash install manifest is invalid.')
    replacement = config / 'poedeck/scripts/dashboard-control.py'
    if not replacement.is_file():
        raise RuntimeError('PoeDeck must be installed before removing PoeDash.')

    backup_root = state / 'poedeploy/retired-dashboards'
    backup_root.mkdir(parents=True, mode=0o700, exist_ok=True)
    backup = Path(tempfile.mkdtemp(prefix='poedash-', dir=backup_root))

    run(sys.executable, str(installer), '--root', str(legacy), 'disable')
    lock = legacy / '.native.lock'
    if lock.is_file():
        with lock.open('r') as stream:
            for _ in range(30):
                try:
                    fcntl.flock(stream, fcntl.LOCK_EX | fcntl.LOCK_NB)
                    break
                except BlockingIOError:
                    time.sleep(.1)
            else:
                raise RuntimeError('PoeDash did not stop. Its files were retained.')
    run(sys.executable, str(installer), '--root', str(legacy), 'uninstall')

    statusbar = config / 'quickshell/StatusbarApp'
    module = statusbar / 'DashboardModule.qml'
    if module.is_file() and json.dumps(str(legacy)) in module.read_text():
        shutil.copy2(module, backup / module.name)
        run(sys.executable, str(replacement), '--root', str(config / 'poedeck'),
            'quickshell', '--config', str(statusbar))
        if json.dumps(str(legacy)) in module.read_text():
            raise RuntimeError('The QuickShell dashboard still points to PoeDash.')
    for filename in ('config', 'config.json', 'config.jsonc'):
        clean_waybar(config / 'waybar' / filename, legacy, backup)
    for source, name in ((legacy, 'config'), (state / 'poedash', 'state'), (cache / 'poedash', 'cache')):
        if source.exists() or source.is_symlink():
            shutil.move(source, backup / name)
    print(f'PoeDash removed. Backup: {backup}')


if __name__ == '__main__':
    home = Path.home()
    try:
        retire(
            Path(os.environ.get('XDG_CONFIG_HOME') or home / '.config'),
            Path(os.environ.get('XDG_STATE_HOME') or home / '.local/state'),
            Path(os.environ.get('XDG_CACHE_HOME') or home / '.cache'),
        )
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        sys.exit(f'Could not finish removing PoeDash: {error}')
