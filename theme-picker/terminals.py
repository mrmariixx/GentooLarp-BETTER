"""The shell's look for terminals: its font, some room around the text, glass, and the theme's colours.

Only for a terminal that has no settings of its own yet: it gets a config that includes a file of
ours, gentoolarp-shell.*, and that file changes with the theme. As long as the include is there, open
windows change along; whatever else is in the config wins over ours. Someone's own config is
never touched.
"""
import functools
import itertools
import json
import os
from pathlib import Path
import re
import signal

import palette
from player import RUNTIME, SHELL, here, quiet, read

CONFIG = Path(os.environ.get('XDG_CONFIG_HOME') or Path.home()/'.config')
FONT, SIZE, GLASS = 'JetBrainsMono Nerd Font', 11, 0.3
NOTE = "The shell's look; it follows the theme. Anything you add to this file wins."

def look(colors):
    """The theme as a terminal needs it: [background, text, cursor, the 16 colours]."""
    # Only colours: this goes into configs that can also name programs to run, and themes get passed around.
    def colour(value, other):
        return value if isinstance(value,str) and re.fullmatch('#[0-9a-fA-F]{6}',value) else other
    accent = colour(colors.get('barAccent'),'#69a9fe')
    sixteen = colors.get('terminalPalette')
    if not (isinstance(sixteen,list) and len(sixteen) == 16 and all(colour(c,None) for c in sixteen)):
        sixteen = palette.colours(accent)['terminalPalette']
    light,strong,turn = palette.parse(accent)
    return colour(colors.get('terminalBackground'),'#000000'),colour(colors.get('fg'),'#e6e6e6'),palette.hex_of(max(light,0.72),strong,turn),sixteen

@functools.cache
def font():
    return FONT if FONT in (quiet('fc-list',':','family') or '') else ''

# ---- foot, kitty, ghostty and Alacritty, each in its own words ------------------------------------

def foot(back, text, cursor, sixteen, section='colors-dark', cursor_here=True, blur=True):
    bare = lambda c: c.lstrip('#').lower()
    pair = f'{bare(back)} {bare(cursor)}'
    lines = [f'font={font()}:size={SIZE}:weight=demibold'] if font() else []
    lines += ['pad=10x10','','[cursor]','style=beam','blink=yes'] + ([] if cursor_here else [f'color={pair}'])
    lines += ['',f'[{section}]',f'alpha={GLASS}',*(['blur=yes'] if blur else []),f'background={bare(back)}',f'foreground={bare(text)}']
    lines += [f'cursor={pair}'] if cursor_here else []
    lines += [f'{"regular" if n < 8 else "bright"}{n % 8}={bare(c)}' for n,c in enumerate(sixteen)]
    return '\n'.join(lines) + '\n'

def kitty(back, text, cursor, sixteen):
    lines = [f'font_family {font()}'] if font() else []
    lines += [f'font_size {SIZE}','window_padding_width 10 12','cursor_shape beam','hide_window_decorations yes',
              f'background_opacity {GLASS}','background_blur 20',f'background {back}',f'foreground {text}',f'cursor {cursor}',f'cursor_text_color {back}',
              f'selection_background {cursor}',f'selection_foreground {back}',f'url_color {cursor}',
              f'active_tab_background {cursor}',f'active_tab_foreground {back}',f'inactive_tab_background {back}',f'inactive_tab_foreground {text}',
              f'active_border_color {cursor}']
    return '\n'.join(lines + [f'color{n} {c}' for n,c in enumerate(sixteen)]) + '\n'

def ghostty(back, text, cursor, sixteen):
    lines = [f'font-family = {font()}'] if font() else []
    lines += [f'font-size = {SIZE}','window-padding-x = 14','window-padding-y = 12','window-decoration = none','cursor-style = bar',
              f'background-opacity = {GLASS}','background-blur = true',f'background = {back}',f'foreground = {text}',f'cursor-color = {cursor}',f'cursor-text = {back}',
              f'selection-background = {cursor}',f'selection-foreground = {back}']
    return '\n'.join(lines + [f'palette = {n}={c}' for n,c in enumerate(sixteen)]) + '\n'

def alacritty(back, text, cursor, sixteen):
    names = ('black','red','green','yellow','blue','magenta','cyan','white')
    lines = ['[window]','padding = { x = 14, y = 12 }','decorations = "None"',f'opacity = {GLASS}','blur = true','','[cursor.style]','shape = "Beam"','',
             '[font]',f'size = {SIZE}'] + ([f'normal = {{ family = "{font()}" }}'] if font() else [])
    lines += ['','[colors.primary]',f'background = "{back}"',f'foreground = "{text}"','','[colors.cursor]',f'cursor = "{cursor}"',f'text = "{back}"',
              '','[colors.selection]',f'background = "{cursor}"',f'text = "{back}"']
    for part,first in (('normal',0),('bright',8)):
        lines += ['',f'[colors.{part}]'] + [f'{name} = "{sixteen[first + n]}"' for n,name in enumerate(names)]
    return '\n'.join(lines) + '\n'

# name: [its config, our file next to it, the line that includes that one, how it is written]
KNOWN = {
    'foot': ('foot/foot.ini','gentoolarp-shell.ini','include={path}',foot),
    'kitty': ('kitty/kitty.conf','gentoolarp-shell.conf','include gentoolarp-shell.conf',kitty),
    'ghostty': ('ghostty/config','gentoolarp-shell','config-file = gentoolarp-shell',ghostty),
    'alacritty': ('alacritty/alacritty.toml','gentoolarp-shell.toml','[general]\nimport = ["{path}"]',alacritty),
}

def files(name):
    main,ours,line,how = KNOWN[name]
    main = CONFIG/main
    return main,main.parent/ours,line.format(path=main.parent/ours),how

def says(path):
    """What a config really sets; one with nothing but comments is as good as none."""
    return [l.strip() for l in read(path).splitlines() if l.strip() and not l.lstrip().startswith('#')]

def includes(name):
    main,ours,_,_ = files(name)
    return any(ours.name in l and re.match(r'include|config-file|import',l) for l in says(main))

def rivals(name):
    """Other places a terminal reads its settings from."""
    return [CONFIG/p for p in {'ghostty': ('ghostty/config.ghostty',),'alacritty': ('alacritty.toml','alacritty/alacritty.yml')}.get(name,())]

def write(path, text):
    path.parent.mkdir(parents=True,exist_ok=True)
    part = path.with_name('.' + path.name + '.part')
    part.write_text(text)
    part.replace(path)

def dress(name, colors, ours=None):
    ours,how = ours or files(name)[1],files(name)[3]
    head = f"# Written by the shell for every theme: change {files(name)[0].name} instead.\n"
    wearing = look(colors)
    if name != 'foot':
        return write(ours,head + how(*wearing))
    # older versions of foot call some of it differently
    for blur,section,cursor in itertools.product((True,False),('colors-dark','colors'),(True,False)):
        part = ours.with_name('.' + ours.name + '.check')
        write(part,head + how(*wearing,section,cursor,blur))
        good = quiet('foot','--check-config','--config',str(part)) is not None
        part.replace(ours) if good else part.unlink()
        if good:
            return

def bare(name):
    """Whether it has no settings of its own."""
    main = files(name)[0]
    if main.exists() and not os.access(main,os.R_OK):
        return False
    return not (says(main) or main.is_symlink() or any(says(p) for p in rivals(name)))

def sample(name):
    """What to start it with to see it in our look before anything is applied. Its config stays as it is."""
    option = {'foot': '--config','kitty': '--config','alacritty': '--config-file'}.get(name)
    if not option or not bare(name):
        return []
    look_file = RUNTIME/('gentoolarp-setup-' + files(name)[1].name.replace('gentoolarp-shell',name))
    dress(name,json.loads(read(SHELL/'colors.json')),look_file)
    return [option,str(look_file)] if look_file.exists() else []

def style(name, colors=None):
    """Give it our look, unless it already has one."""
    if name not in KNOWN:
        return False
    main,ours,line,_ = files(name)
    if not includes(name):
        if not bare(name):
            return False
        old = read(main)
    colors = colors or json.loads(read(SHELL/'colors.json'))
    dress(name,colors)
    if not ours.exists():
        return False
    if not includes(name):
        write(main,(old + '\n\n' if old else '') + f'# {NOTE}\n{line}\n')
        if name != 'foot':          # an open one takes the colours but not the rest, which looks broken
            recolour(name,colors)
    return True

# ---- when the theme changes ---------------------------------------------------------------------------

def catches(pid, number):
    """Whether a program listens for a signal; one that doesn't would be ended by it."""
    found = re.search(r'^SigCgt:\s*(\w+)',read(f'/proc/{pid}/status'),re.M)
    return bool(found and int(found[1],16) >> (number - 1) & 1)

def repaint(pid, look):
    """foot doesn't read its settings again, but takes colours from whatever runs in it."""
    back,text,cursor,sixteen = look
    codes = f'\033]11;[{round(GLASS * 100)}]{back}\033\\\033]10;{text}\033\\\033]12;{cursor}\033\\'
    codes += ''.join(f'\033]4;{n};{c}\033\\' for n,c in enumerate(sixteen))
    for child in read(f'/proc/{pid}/task/{pid}/children').split():
        try:
            tty = os.readlink(f'/proc/{child}/fd/0')
            if tty.startswith('/dev/pts/'):
                fd = os.open(tty,os.O_WRONLY | os.O_NOCTTY | os.O_NONBLOCK)
                try:
                    os.write(fd,codes.encode())
                finally:
                    os.close(fd)
        except OSError:
            pass

def recolour(name, colors):
    """The windows of it that are open."""
    for pid in here([name]):
        number = {'kitty': signal.SIGUSR1,'ghostty': signal.SIGUSR2}.get(name)
        if name == 'foot':
            repaint(pid,look(colors))
        elif number and catches(pid,number):
            try:
                os.kill(pid,number)
            except OSError:             # just closed
                pass

def refresh(colors):
    for name in KNOWN:
        if not includes(name):
            continue
        dress(name,colors)
        recolour(name,colors)
