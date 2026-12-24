#!/usr/bin/env python3
"""Clipboard history helper for the bar's clipboard panel (ClipboardHistory.qml).

    clipboard.py list                    history as JSON, newest first
    clipboard.py pick ID [--no-paste]    copy an entry again and paste it
    clipboard.py delete ID               forget one entry
    clipboard.py wipe                    forget everything

History is kept by cliphist; this only reads it and makes image thumbnails.
"""
import io
import json
import re
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HOME = Path.home()
THUMBS = HOME / '.cache/quickshell-clipboard'
BINARY = re.compile(r'^\[\[ binary data (.+?) (\w+) (\d+)x(\d+) \]\]$')
CONTROL = re.compile(r'[\x00-\x1f\x7f-\x9f]')
IMAGE_TYPES = {'png', 'jpg', 'jpeg', 'gif', 'bmp'}
# Windows that paste with Ctrl+Shift+V; Ctrl+V means something else in a terminal.
TERMINALS = {'foot', 'footclient', 'kitty', 'alacritty', 'org.wezfurlong.wezterm', 'com.mitchellh.ghostty',
             'konsole', 'org.kde.konsole', 'gnome-terminal', 'gnome-terminal-server', 'org.gnome.terminal',
             'org.gnome.console', 'org.gnome.ptyxis', 'xfce4-terminal'}


def cliphist(*args, data=None):
    return subprocess.run(['cliphist', *args], input=data, capture_output=True, timeout=20)


def thumbnail(entry_id):
    """Small PNG of an image entry; the originals are full screenshots."""
    dest = THUMBS / (entry_id + '.png')
    if dest.exists():
        return dest
    data = cliphist('decode', entry_id).stdout
    if not data:
        return None
    temp = THUMBS / (entry_id + '.part')
    try:
        try:
            from PIL import Image
            image = Image.open(io.BytesIO(data))
            image.thumbnail((800, 176))
            image.save(temp, 'PNG')
        except ImportError:
            temp.write_bytes(data)
        temp.replace(dest)
    except Exception:
        temp.unlink(missing_ok=True)
        return None
    return dest


def list_entries():
    result = cliphist('list')
    if b'please store something first' in result.stderr:    # no database yet
        return {'entries': []}
    if result.returncode != 0:
        return {'error': result.stderr.decode('utf-8', 'replace').strip() or 'cliphist list failed'}
    entries, images = [], []
    for line in result.stdout.decode('utf-8', 'replace').split('\n'):
        entry_id, tab, preview = line.partition('\t')
        if not tab or not entry_id.isdigit():
            continue
        entry = {'cid': entry_id, 'preview': CONTROL.sub(' ', preview), 'kind': 'text', 'image': '', 'info': ''}
        match = BINARY.match(preview)
        if match:
            size, kind, width, height = match.groups()
            entry['preview'] = ''
            entry['info'] = f'{kind.upper()} · {width}×{height} · {size}'
            if kind.lower() in IMAGE_TYPES:
                entry['kind'] = 'image'
                images.append(entry)
            else:
                entry['kind'] = 'binary'
        entries.append(entry)

    THUMBS.mkdir(mode=0o700, parents=True, exist_ok=True)
    with ThreadPoolExecutor(8) as pool:
        for entry, path in zip(images, pool.map(lambda e: thumbnail(e['cid']), images)):
            entry['image'] = path.as_uri() if path else ''
    # Thumbnails of entries that have left the history.
    keep = {entry['cid'] for entry in images}
    for path in THUMBS.iterdir():
        if path.stem not in keep:
            path.unlink(missing_ok=True)
    return {'entries': entries}


def is_text(data):
    try:
        return '\0' not in data.decode()
    except UnicodeDecodeError:
        return False


def pick(entry_id, paste):
    data = cliphist('decode', entry_id).stdout
    if not data:
        return {'ok': False, 'error': 'entry not found'}
    command = ['wl-copy']
    if data.startswith(b'\x89PNG\r\n\x1a\n'):
        command += ['--type', 'image/png']
    elif data.startswith(b'\xff\xd8\xff'):
        command += ['--type', 'image/jpeg']
    elif is_text(data):
        # wl-copy would guess a type like application/x-desktop, which nothing pastes as text.
        command += ['--type', 'text/plain']
    # wl-copy stays behind to serve the selection, so it must not hold our pipes.
    subprocess.run(command, input=data, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=10)
    if paste:
        # Give the bar a moment to hand the keyboard back to the window.
        time.sleep(0.15)
        try:
            window = json.loads(subprocess.run(['hyprctl', 'activewindow', '-j'],
                                               capture_output=True, timeout=5).stdout or b'{}')
        except (OSError, ValueError, subprocess.SubprocessError):
            window = {}
        keys = ['-M', 'ctrl', 'v', '-m', 'ctrl']
        if str(window.get('class', '')).lower() in TERMINALS:
            keys = ['-M', 'ctrl', '-M', 'shift', 'v', '-m', 'shift', '-m', 'ctrl']
        subprocess.run(['wtype', *keys], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=5)
    return {'ok': True}


def delete(entry_id):
    # cliphist takes the lines of its own listing and reads the id before the tab.
    result = cliphist('delete', data=(entry_id + '\t\n').encode())
    (THUMBS / (entry_id + '.png')).unlink(missing_ok=True)
    return {'ok': result.returncode == 0}


def wipe():
    result = cliphist('wipe')
    if THUMBS.is_dir():
        for path in THUMBS.iterdir():
            path.unlink(missing_ok=True)
    return {'ok': result.returncode == 0}


def main(argv):
    command = argv[1] if len(argv) > 1 else ''
    if command == 'list' and len(argv) == 2:
        return list_entries()
    if command == 'wipe' and len(argv) == 2:
        return wipe()
    if command in ('pick', 'delete') and len(argv) >= 3 and argv[2].isdigit():
        if command == 'delete' and len(argv) == 3:
            return delete(argv[2])
        if command == 'pick' and argv[3:] in ([], ['--no-paste']):
            return pick(argv[2], paste=not argv[3:])
    return {'error': 'usage: clipboard.py list | pick ID [--no-paste] | delete ID | wipe'}


if __name__ == '__main__':
    try:
        output = main(sys.argv)
    except (OSError, subprocess.SubprocessError) as error:
        output = {'error': str(error)}
    print(json.dumps(output))
    sys.exit(1 if 'error' in output or output.get('ok') is False else 0)
