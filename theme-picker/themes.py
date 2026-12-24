#!/usr/bin/env python3
"""Themes and wallpapers.

A theme is a folder with a colors.json and optionally a wallpaper (video or picture). Your own
live in ~/.config/themes; the shell's in themes/ next to shell.qml. One of yours with the same
name wins.

    list                        every theme, with previews
    apply NAME                  put one on
    start                       bring the wallpaper back, at login
    pause | resume              stop drawing it for a while (game mode)
    suggest FILE                colours that stand out in a wallpaper
    palette COLOUR              a whole theme around one colour
    create FILE [COLOUR]        a new theme from a picture or video
    save NAME                   change colours, as JSON on stdin; saves one of the shell's as yours
    rename NAME TITLE | remove NAME     yours only; removed ones go to the trash
    browse [FOLDER] | thumbs FOLDER     for choosing a wallpaper

The wallpaper is drawn by wallpaper.qml, or by yin when that is chosen in Settings. When
~/.local/bin/theme-switch exists it switches your themes instead, and when another wallpaper
program is in use only the colours change. ~/.config/themes/on-switch, if executable, is run
with the theme's name and wallpaper path, for anything else that should follow.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.parse

sys.dont_write_bytecode = True
# meant for the bar alone (hypr/gentoolarp-shell.lua), not for what a theme starts
if os.environ.get('MALLOC_CONF') == 'narenas:2,background_thread:true,dirty_decay_ms:1000,muzzy_decay_ms:0':
    del os.environ['MALLOC_CONF']

import palette
import player as wall
import terminals
from player import PAINTERS, RUNTIME, read, quiet, spawn, wait, yin_programs

HOME = Path.home()
CONFIG = Path(os.environ.get('XDG_CONFIG_HOME') or HOME/'.config')
SHELL = Path(__file__).resolve().parent.parent
THEMES = HOME / '.config/themes'
BUNDLED = SHELL / 'themes'
VIDEO = ('.mp4','.mkv','.webm','.mov','.gif')
PICTURE = ('.jpg','.jpeg','.png','.webp','.avif','.bmp')
FOREIGN = ('.webp','.avif')           # Qt only reads these with extra plugins
CACHE = HOME / '.cache/theme/previews'
STATE = HOME / '.cache/theme'
HEX = re.compile(r'^#[0-9a-fA-F]{6}$')
VALUE = re.compile(r'^(#?[0-9a-fA-F]{6}|rgba\([0-9a-fA-F]{8}\))$')
SWITCHER = HOME / '.local/bin/theme-switch'
HOOK = THEMES / 'on-switch'
EFFECTS = ('fade','circle','ripple','burn','glitch','wipe','pixel','random')

def thumbnail(video, width=1000):
    if video is None:
        return ''
    key = hashlib.sha256(os.fsencode(f'{video}:{video.stat().st_mtime_ns}:{video.stat().st_size}')).hexdigest()[:24]
    CACHE.mkdir(parents=True, exist_ok=True)
    dest = CACHE / (key + ('' if width == 1000 else f'-{width}') + '.jpg')
    if not dest.exists():
        fd, temp = tempfile.mkstemp(suffix='.jpg', dir=CACHE)
        os.close(fd)
        try:
            subprocess.run(['ffmpeg','-nostdin','-loglevel','error','-y',
                            '-i',str(video),'-frames:v','1','-vf',f'scale={width}:-2',temp],
                           check=True, timeout=25, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
            if not os.path.getsize(temp):
                return ''
            os.replace(temp,dest)
        except (OSError, subprocess.SubprocessError):
            return ''
        finally:
            Path(temp).unlink(missing_ok=True)
    return dest.as_uri()

def clip(video):
    """Small looping preview of the wallpaper; the 4K original is far too heavy
    to decode inside the bar. Rendered in the background, so the first listing
    after a wallpaper changes has no clip yet."""
    if video is None:
        return ''
    key = hashlib.sha256(os.fsencode(f'{video}:{video.stat().st_mtime_ns}:{video.stat().st_size}')).hexdigest()[:24]
    CACHE.mkdir(parents=True, exist_ok=True)
    dest = CACHE / (key + '.mp4')
    if dest.exists():
        return dest.as_uri()
    part = CACHE / (key + '.part.mp4')
    try:
        # A fresh .part file means another listing already started this render.
        if not part.exists() or time.time() - part.stat().st_mtime > 300:
            part.touch()
            subprocess.Popen(['sh','-c','ffmpeg -nostdin -loglevel error -y -t 20 -i "$1" -an '
                              '-vf fps=30,scale=640:-2 -c:v libx264 -preset veryfast -crf 24 '
                              '-pix_fmt yuv420p -movflags +faststart "$2" && mv "$2" "$3" || rm -f "$2"',
                              'clip',str(video),str(part),str(dest)],
                             stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                             start_new_session=True)
    except OSError:
        pass
    return ''

def theme_folders():
    """Name -> folder; the user's own themes shadow the bundled ones."""
    found = {}
    for root in (BUNDLED,THEMES):
        if root.is_dir():
            found.update({f.name:f for f in root.iterdir() if f.name[0] != '.' and f.is_dir() and (f/'colors.json').is_file()})
    return found

def title(folder):
    return read(folder/'title') or folder.name.replace('-',' ').replace('_',' ').title()

def wallpaper(folder):
    files = sorted(p for p in folder.iterdir() if p.is_file())
    return next((p for kinds in (VIDEO,PICTURE) for p in files if p.suffix.lower() in kinds),None)

def catalog():
    current = read(STATE / 'current-name')
    recent = read(STATE / 'recent').splitlines()
    entries = []
    for folder in sorted(theme_folders().values(), key=lambda f: f.name):
        path = folder / 'colors.json'
        try:
            colors = json.loads(path.read_text())
            for key in ('bg','bgDark','fg','barAccent','purple','red','goodGreen','blue'):
                if not HEX.fullmatch(colors.get(key,'')):
                    raise ValueError(f'Invalid {key}')
        except (OSError, ValueError, TypeError, AttributeError):
            continue
        paper = wallpaper(folder)
        video = paper if paper is not None and paper.suffix.lower() in VIDEO else None
        entries.append({'name':folder.name,'title':title(folder),
                        'own':folder.parent == THEMES,'wallpaper':str(paper or ''),'bundled':(BUNDLED/folder.name).is_dir(),
                        'colors':colors,'preview':thumbnail(paper),'animated':video is not None,
                        'video':clip(video)})
    entries.sort(key=lambda e: (e['name'] != current, recent.index(e['name']) if e['name'] in recent else len(recent), e['name']))
    return {'current':current,'themes':entries,'player':player(),'external':os.access(SWITCHER,os.X_OK),'yin':'built' if (wall.YIN/'yin').exists() else 'installed' if yin_programs() else ''}

# ---- the wallpaper ------------------------------------------------------------------------

def option(name, default=''):
    try:
        return json.loads(read(SHELL/'config.json') or '{}').get(name,default)
    except (ValueError, AttributeError):
        return default

def painted():
    """Something else takes care of the wallpaper."""
    if os.access(SWITCHER,os.X_OK) or os.access(HOOK,os.X_OK):
        return True
    config = re.sub(r'--[^\n]*','',read(CONFIG/'hypr/hyprland.lua'))
    if any(re.search(rf'(?<![\w-]){p}(?![\w-])',config) for p in PAINTERS):
        return True
    return bool(wall.here(PAINTERS))

def player():
    """Who draws the wallpaper: "shell", "yin", or "" for not us."""
    want = option('wallpaper')
    if want == 'yin':
        return 'yin' if yin_programs() else 'shell'
    if want == 'shell':
        return 'shell'
    return '' if want == 'off' or painted() else 'shell'

def bar(*call):
    return quiet('qs','-p',str(SHELL/'shell.qml'),'ipc','call',*call)

def still(paper):
    """The first frame, at full size, for the transition; or a picture in a format Qt can read."""
    foreign = paper.suffix.lower() in FOREIGN
    if paper.suffix.lower() not in VIDEO and not foreign:
        return str(paper)
    folder = STATE/'stills'
    folder.mkdir(parents=True,exist_ok=True)
    dest = folder/(hashlib.sha256(os.fsencode(f'v4:{paper}:{paper.stat().st_mtime_ns}')).hexdigest()[:24] + ('.png' if foreign else '.jpg'))
    if not dest.exists():
        temp = dest.with_suffix(f'.{os.getpid()}.part{dest.suffix}')
        how = ['-compression_level','1'] if foreign else ['-vf','scale=in_color_matrix=bt709,format=rgb24','-q:v','2']
        if quiet('ffmpeg','-nostdin','-loglevel','error','-y','-i',str(paper),'-frames:v','1',*how,str(temp),timeout=25) is None or not temp.exists():
            temp.unlink(missing_ok=True)
            return ''
        temp.rename(dest)
    return str(dest)

def paint(paper, colors, fade=True):
    """Show a wallpaper: the still sweeps over the old one, then the player changes underneath."""
    who = player()
    STATE.mkdir(parents=True,exist_ok=True)
    if who and paper is not None and paper.suffix.lower() in FOREIGN:
        paper = Path(still(paper) or paper)
    (STATE/'wallpaper').write_text(str(paper or '') + '\n')
    if not who:
        return
    with wall.alone():
        if paper is None:
            wall.stop()
            return
        effect = option('wallpaperEffect','wipe')
        faded = False
        if fade and effect in EFFECTS and (wall.runs(who) or wall.shell_runs()):
            first = still(paper)
            spot = (quiet('hyprctl','cursorpos') or '-1, -1').split(',')
            if first and bar('wallfade','play',first,effect,colors.get('barAccent','#ffffff'),colors.get('fg','#ffffff'),spot[0].strip(),spot[-1].strip()) is not None:
                faded = True
                wait(lambda: bar('wallfade','isReady') == 'true',4)
        try:
            if wall.show(who,paper) == 'yin':
                time.sleep(0.25)
        finally:
            if faded:
                bar('wallfade','end')

def game_mode():
    return bar('gamemode','get') == 'true'

def start():
    """At login: the wallpaper of the theme that is on."""
    name = read(STATE/'current-name')
    folder = theme_folders().get(name)
    if folder is None:                  # first time: the theme the shell came with
        now = read(SHELL/'colors.json')
        folder = next((f for f in theme_folders().values() if read(f/'colors.json') == now),None)
        if folder is None:
            return {'ok':True}
        STATE.mkdir(parents=True,exist_ok=True)
        (STATE/'current-name').write_text(folder.name+'\n')
    # a program started by hyprland.lua at the same moment gets a chance to show itself
    if not option('wallpaper') and not wall.shell_runs():
        time.sleep(1)
    who = player()
    if not who:
        with wall.alone():
            wall.stop()
    if game_mode():
        return {'ok':True,'player':who}
    if who:
        paint(wallpaper(folder),{},fade=False)
        print('shown',flush=True)       # the bar opens the setup wizard then, which takes a still of it
        time.sleep(3)                   # one that hyprland.lua starts may only be up by now
        with wall.alone():
            wall.clear(player())
    return {'ok':True,'player':player()}

def pause(on):
    who = player()
    if who == 'shell':
        if wall.screen('pause','true' if on else 'false') is None and not on:
            start()                     # it was never started, when game mode was on by then
    elif who == 'yin' and on:
        with wall.alone():
            wall.stop()
    elif who == 'yin':
        start()
    return {'ok':True}

# ---- putting one on -------------------------------------------------------------------------

def wear(text):
    """These colours, everywhere in the shell."""
    fd,temp = tempfile.mkstemp(dir=SHELL,suffix='.json')
    try:
        with os.fdopen(fd,'w') as f:
            f.write(text)
        os.chmod(temp,0o644)
        os.replace(temp,SHELL/'colors.json')
    finally:
        Path(temp).unlink(missing_ok=True)
    # Window borders follow when hypr/gentoolarp-shell.lua colours them
    quiet('hyprctl','eval','if larp_borders then larp_borders() end')
    try:
        terminals.refresh(json.loads(text))
    except (OSError, ValueError, KeyError) as e:
        print('terminals:',e,file=sys.stderr)

@contextmanager
def turn():
    """Two switches at once would leave the wallpaper of one with the colours of the other."""
    with open(STATE/'apply.lock','w') as f:
        fcntl.flock(f,fcntl.LOCK_EX)
        yield

def switch(name, folder, text):
    """The built-in switcher: wallpaper, colours, then the user's hook."""
    paper = wallpaper(folder)
    # the colours turn with the wallpaper
    with ThreadPoolExecutor(1) as side:
        painting = side.submit(paint,paper,json.loads(text))
        wear(text)
        (STATE/'current-name').write_text(name+'\n')
        painting.result()
    if os.access(HOOK,os.X_OK):
        # It may start a wallpaper daemon that stays, so it must not hold our pipes.
        spawn(str(HOOK),name,str(paper or ''))

def apply(name, again=False):
    # Only names from the catalog; subprocess arguments never enter a shell.
    folder = theme_folders().get(name)
    if folder is None:
        raise ValueError('Unknown theme')
    text = (folder/'colors.json').read_text()
    if not isinstance(json.loads(text),dict):
        raise ValueError('Not a theme')
    STATE.mkdir(parents=True,exist_ok=True)
    with turn():
        put_on(name,folder,text,again)
    return {'ok':True,'name':name}

def put_on(name, folder, text, again):
    if os.access(SWITCHER,os.X_OK) and folder.parent == THEMES:
        effect = 'none' if again else option('wallpaperEffect') or os.environ.get('THEME_TRANSITION','wipe')
        result = subprocess.run([str(SWITCHER),name],capture_output=True,text=True,timeout=120,env={**os.environ,'THEME_TRANSITION':effect})
        if result.returncode:
            raise RuntimeError((result.stderr or result.stdout or 'Theme switch failed')[-1600:])
    elif again:
        wear(text)
    else:
        switch(name,folder,text)
    recent = [name]+[n for n in read(STATE/'recent').splitlines() if n != name]
    fd,temp = tempfile.mkstemp(dir=STATE)
    with os.fdopen(fd,'w') as stream:
        stream.write('\n'.join(recent)+'\n')
    os.replace(temp,STATE/'recent')

# ---- making and changing them ------------------------------------------------------------------

def media(path):
    path = Path(path).expanduser().resolve()
    if path.suffix.lower() not in VIDEO + PICTURE or not path.is_file():
        raise ValueError('Not a picture or video')
    return path

def suggest(file):
    path = media(file)
    return {'ok':True,'accents':palette.accents(path,path.suffix.lower() in VIDEO)}

def slug(text):
    return re.sub(r'[^a-z0-9]+','-',text.lower()).strip('-')[:40] or 'theme'

def bring(source, dest):
    """A copy that takes no room where the filesystem can do that."""
    subprocess.run(['cp','--reflink=auto','--',str(source),str(dest)],check=True)

def create(file, accent=None):
    path = media(file)
    accent = accent or palette.accents(path,path.suffix.lower() in VIDEO)[0]
    colors = palette.colours(accent)
    THEMES.mkdir(parents=True,exist_ok=True)
    base = slug(path.stem)
    name = next(n for n in [base]+[f'{base}-{i}' for i in range(2,1000)] if not (THEMES/n).exists() and not (BUNDLED/n).exists())
    part = Path(tempfile.mkdtemp(prefix='.new-',dir=THEMES))
    try:
        bring(path,part/(name+path.suffix.lower()))
        (part/'colors.json').write_text(json.dumps(colors,indent=2)+'\n')
        part.chmod(0o755)
        part.rename(THEMES/name)
    except BaseException:
        shutil.rmtree(part,ignore_errors=True)
        raise
    return {'ok':True,'name':name}

def owned(name):
    folder = theme_folders().get(name)
    if folder is None:
        raise ValueError('Unknown theme')
    if folder.parent != THEMES:         # changing one of the shell's makes a copy that is yours
        THEMES.mkdir(parents=True,exist_ok=True)
        part = Path(tempfile.mkdtemp(prefix='.new-',dir=THEMES))
        try:
            shutil.copytree(folder,part,dirs_exist_ok=True)
            part.rename(THEMES/name)
        except BaseException:
            shutil.rmtree(part,ignore_errors=True)
            raise
        folder = THEMES/name
    return folder

def save(name, changes):
    for key,value in changes.items():
        number = isinstance(value,(int,float)) and not isinstance(value,bool) and 0 <= value <= 1
        many = key == 'terminalPalette' and isinstance(value,list) and len(value) == 16 and all(isinstance(v,str) and HEX.fullmatch(v) for v in value)
        if not re.fullmatch(r'[A-Za-z0-9]+',key) or not (number or many or isinstance(value,str) and VALUE.fullmatch(value)):
            raise ValueError('Not a colour: ' + key)
    folder = owned(name)
    colors = json.loads((folder/'colors.json').read_text())
    colors.update(changes)
    temp = folder/'.colors.json.part'
    temp.write_text(json.dumps(colors,indent=2)+'\n')
    temp.replace(folder/'colors.json')
    if read(STATE/'current-name') == name:
        apply(name,again=True)
    return {'ok':True,'name':name}

def rename(name, text):
    text = ' '.join(text.split())[:40]
    if not text:
        raise ValueError('A name is needed')
    (owned(name)/'title').write_text(text+'\n')
    return {'ok':True,'name':name}

def remove(name):
    folder = THEMES/name
    if theme_folders().get(name) != folder:
        raise ValueError('Only your own themes can be removed')
    if read(STATE/'current-name') == name:
        raise ValueError('This one is in use')
    trash = Path(os.environ.get('XDG_DATA_HOME') or HOME/'.local/share')/'Trash'
    for part in ('files','info'):
        (trash/part).mkdir(parents=True,exist_ok=True)
    dest = next(n for n in [name]+[f'{name}.{i}' for i in range(2,10000)] if not (trash/'files'/n).exists() and not (trash/'info'/(n+'.trashinfo')).exists())
    (trash/'info'/(dest+'.trashinfo')).write_text(f'[Trash Info]\nPath={urllib.parse.quote(str(folder))}\nDeletionDate={time.strftime("%Y-%m-%dT%H:%M:%S")}\n')
    shutil.move(str(folder),str(trash/'files'/dest))
    return {'ok':True}

# ---- choosing a file --------------------------------------------------------------------------

def user_folder(name, default):
    found = re.search(rf'^XDG_{name}_DIR="(.*)"$',read(CONFIG/'user-dirs.dirs'),re.M)
    path = Path(found[1].replace('$HOME',str(HOME))) if found else HOME/default
    return path if path.is_dir() and path != HOME else None

def media_in(folder):
    out = []
    for entry in os.scandir(folder):
        if not entry.name.startswith('.') and Path(entry.name).suffix.lower() in VIDEO + PICTURE and entry.is_file():
            out.append((entry.stat().st_mtime,entry.path))
    return [Path(p) for _,p in sorted(out,reverse=True)][:400]

def browse(where=None):
    places = [(label,path) for label,path in (('Pictures',user_folder('PICTURES','Pictures')),('Videos',user_folder('VIDEOS','Videos')),
                                              ('Downloads',user_folder('DOWNLOAD','Downloads')),('Home',HOME)) if path]
    folder = Path(where).expanduser().resolve() if where else places[0][1]
    if folder.is_file():
        folder = folder.parent
    if not folder.is_dir():
        raise ValueError('No such folder')
    try:
        folders = sorted((e.name for e in os.scandir(folder) if e.is_dir() and not e.name.startswith('.')),key=str.lower)
        files = media_in(folder)
    except PermissionError:
        raise ValueError('Not allowed to look in there')
    return {'ok':True,'path':str(folder),'shown':'~'+str(folder)[len(str(HOME)):] if folder.is_relative_to(HOME) else str(folder),
            'parent':str(folder.parent) if folder != folder.parent else '','places':[[l,str(p)] for l,p in places],
            'folders':folders,'files':[{'path':str(p),'name':p.name,'video':p.suffix.lower() in VIDEO} for p in files]}

def thumbs(folder):
    """One line per file, as they get ready."""
    with ThreadPoolExecutor(4) as pool:
        for path,thumb in pool.map(lambda p: (str(p),thumbnail(p,400)),media_in(Path(folder))):
            print(json.dumps({'path':path,'thumb':thumb}),flush=True)

if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__,formatter_class=argparse.RawDescriptionHelpFormatter)
    actions = {'list':catalog,'apply':apply,'start':start,'pause':lambda: pause(True),'resume':lambda: pause(False),'suggest':suggest,
               'palette':lambda c: {'ok':True,'colors':palette.colours(c)},'create':create,
               'save':lambda n: save(n,json.load(sys.stdin)),'rename':rename,'remove':remove,'browse':browse,'thumbs':thumbs}
    parser.add_argument('action',choices=list(actions))
    parser.add_argument('args',nargs='*')
    # what follows the action is never an option, whatever a theme or file is called
    given = argparse.Namespace(action=sys.argv[1],args=sys.argv[2:]) if sys.argv[1:2] and sys.argv[1] in actions else parser.parse_args()
    if given.action == 'apply':
        # Closing Settings kills what it started: a switch is finished regardless, by a process of its own.
        child = os.fork()
        if child:
            sys.exit(os.waitstatus_to_exitcode(os.waitpid(child,0)[1]) and 1)
        os.setsid()
    try:
        answer = actions[given.action](*given.args)
        if answer is not None:
            print(json.dumps(answer))
    except Exception as error:
        print(json.dumps({'error':str(error)}))
        sys.exit(1)
