"""What draws the wallpaper: the shell's own wallpaper.qml, or yin. Never both.

yin is SaverinOnRails' player. The wizard fetches it, applies patches/yin.patch and builds it
(setup.py); that one is used here, or else one that is installed.
"""
from contextlib import contextmanager
import fcntl
import hashlib
import json
import os
from pathlib import Path
import shutil
import select
import signal
import socket
import subprocess
import time

SHELL = Path(__file__).resolve().parent.parent
HOME = Path.home()
CACHE = HOME / '.cache/theme'
RUNTIME = Path(os.environ.get('XDG_RUNTIME_DIR') or f'/run/user/{os.getuid()}')
YIN = Path(os.environ.get('XDG_DATA_HOME') or HOME / '.local/share') / 'gentoolarp-shell/yin/release'
VIDEO = ('.mp4','.mkv','.webm','.mov','.gif')
# Other programs that draw a wallpaper, as /proc/*/comm has them
PAINTERS = ('yin','swww-daemon','awww-daemon','hyprpaper','swaybg','mpvpaper','wpaperd','wbg','linux-wallpaper','waypaper')

def read(path, default=''):
    try:
        return Path(path).read_text(errors='replace').strip()
    except OSError:
        return default

def quiet(*command, timeout=5, env=None):
    try:
        done = subprocess.run(command,capture_output=True,text=True,timeout=timeout,stdin=subprocess.DEVNULL,env=env)
        return done.stdout.strip() if done.returncode == 0 else None
    except (OSError, subprocess.SubprocessError):
        return None

def spawn(*command, log=None, env=None):
    return subprocess.Popen(command,stdin=subprocess.DEVNULL,stdout=log or subprocess.DEVNULL,env=env,
                            stderr=subprocess.STDOUT if log else subprocess.DEVNULL,start_new_session=True)

def wait(test, seconds):
    end = time.time() + seconds
    while time.time() < end:
        if test():
            return True
        time.sleep(0.04)
    return False

@contextmanager
def alone():
    """One at a time: two at once could each start a player."""
    with open(RUNTIME/'gentoolarp-wallpaper.lock','w') as f:
        fcntl.flock(f,fcntl.LOCK_EX)
        yield

def nvidia():
    """Whether the screens hang on an NVIDIA card with its own driver; a laptop's often don't."""
    drivers = set()
    for status in Path('/sys/class/drm').glob('card*-*/status'):
        if read(status) == 'connected':
            drivers.add(os.path.basename(os.path.realpath(status.parent/'device/device/driver')))
    return drivers == {'nvidia'} if drivers else os.path.exists('/dev/nvidia0')

def here(names):
    """These programs, where they belong to this desktop session."""
    session = os.environ.get('HYPRLAND_INSTANCE_SIGNATURE','')
    found = []
    for path in Path('/proc').glob('[0-9]*'):
        try:
            if path.stat().st_uid != os.getuid() or read(path/'comm') not in names:
                continue
            env = (path/'environ').read_bytes().split(b'\0')
        except OSError:
            continue
        if not session or f'HYPRLAND_INSTANCE_SIGNATURE={session}'.encode() in env:
            found.append(int(path.name))
    return found

def end(pids):
    """By handle: a number can belong to another program by the time of the second signal."""
    handles = []
    for pid in pids:
        try:
            handles.append(os.pidfd_open(pid))
        except OSError:
            pass
    def tell(number):
        for handle in handles:
            try:
                signal.pidfd_send_signal(handle,number)
            except OSError:
                pass
    def gone():
        return len(select.select(handles,[],[],0)[0]) == len(handles)
    tell(signal.SIGTERM)
    if not wait(gone,3):
        tell(signal.SIGKILL)
    for handle in handles:
        os.close(handle)

# ---- the shell's own ------------------------------------------------------------------------

def screen(*call):
    return quiet('qs','-p',str(SHELL/'wallpaper.qml'),'ipc','call','wallpaper',*call)

def shell_runs():
    return screen('ready') is not None

def on_cores(pids, cores):
    for pid in pids:
        try:
            os.sched_setaffinity(int(pid),cores)
        except (OSError, ValueError, TypeError):
            pass

@contextmanager
def few_threads():
    """FFmpeg opens a video with a thread for every core it may run on, and each keeps frames and
    tables of its own (~10 MB at 1440p, more with a graphics card's decoder). It sees four while
    it opens one; afterwards the player may run anywhere again."""
    cores = os.sched_getaffinity(0)
    few = set(sorted(cores)[:4])
    pid = screen('pid')
    on_cores([pid],few)
    on_cores([0],few)               # a player that is started now inherits it
    try:
        yield
    finally:
        on_cores([0],cores)
        pid = screen('pid')
        if pid:
            on_cores([t.name for t in Path(f'/proc/{pid}/task').glob('*')],cores)

def shell_show(paper):
    with few_threads():
        if shell_runs():
            screen('open',str(paper))
        else:
            # one heap for all threads, which gives back what it doesn't use (Quickshell is built with jemalloc)
            spawn('qs','-n','-d','-p',str(SHELL/'wallpaper.qml'),
                  env={'MALLOC_CONF':'narenas:1,background_thread:true,dirty_decay_ms:1000,muzzy_decay_ms:0',**os.environ})
        if not wait(lambda: screen('ready') == 'true',6):
            raise RuntimeError("The wallpaper didn't load")

def shell_stop():
    if screen('quit') is not None:
        wait(lambda: not shell_runs(),3)

# ---- yin --------------------------------------------------------------------------------------

def yin_programs():
    if (YIN/'yin').exists():
        return str(YIN/'yin'),str(YIN/'yinctl')
    found = shutil.which('yin'),shutil.which('yinctl')
    return found if all(found) else None

def yin_socket():
    return RUNTIME/'yin.sock' if (YIN/'yin').exists() else Path('/tmp/yin')

def yin_runs():
    if not here(['yin']):
        return False
    try:
        with socket.socket(socket.AF_UNIX) as s:
            s.connect(str(yin_socket()))
        return True
    except OSError:
        return False

def yin_start():
    if yin_runs():
        return
    end(here(['yin']))              # hung, or another build that listens elsewhere
    program = yin_programs()[0]
    cuda = nvidia() and b'libcuda.so' in Path(program).read_bytes()
    with open(RUNTIME/'gentoolarp-yin.log','w') as log:
        spawn(program,*(['--use-cuda-copy'] if cuda else []),log=log)
    if not wait(yin_runs,8):
        raise RuntimeError("yin didn't start")
    time.sleep(0.4)

def yin_plays(paper):
    """The file, or a copy in a format every graphics card can decode."""
    if paper.suffix.lower() not in VIDEO:
        return paper
    about = quiet('ffprobe','-v','error','-select_streams','v:0','-show_entries','stream=codec_name,pix_fmt','-of','json',str(paper))
    stream = (json.loads(about or '{}').get('streams') or [{}])[0]
    if stream.get('codec_name') in ('h264','hevc','vp9') and stream.get('pix_fmt') in ('yuv420p','yuvj420p') and paper.suffix.lower() != '.gif' \
            or stream.get('codec_name') in ('hevc','vp9') and stream.get('pix_fmt') == 'yuv420p10le':
        return paper
    folder = CACHE/'converted'
    folder.mkdir(parents=True,exist_ok=True)
    copy = folder/(hashlib.sha256(os.fsencode(f'{paper}:{paper.stat().st_mtime_ns}')).hexdigest()[:24] + '.mp4')
    part = copy.with_suffix('.part.mp4')
    for encoder in ([],) if copy.exists() else (['libx264','-preset','veryfast','-crf','18'],['h264_nvenc','-cq','20'],['libopenh264','-b:v','20M']):
        if encoder and quiet('ffmpeg','-nostdin','-loglevel','error','-y','-i',str(paper),'-an','-vf',
                             'scale=trunc(iw/2)*2:trunc(ih/2)*2:out_color_matrix=bt709:out_range=tv,format=yuv420p','-colorspace','bt709',
                             '-c:v',*encoder,str(part),timeout=900) is not None:
            part.replace(copy)
            break
    part.unlink(missing_ok=True)
    if not copy.exists():
        raise RuntimeError("yin can't play this file")
    return copy

def yin_show(paper):
    file = yin_plays(paper)
    yin_start()
    monitors = json.loads(quiet('hyprctl','monitors','-j') or '[]')
    for m in monitors:
        if 'sent to daemon' not in (quiet(yin_programs()[1],'--img',str(file),'--output',m['name'],timeout=60) or ''):
            raise RuntimeError("yin didn't take the wallpaper")

def yin_stop():
    end(here(['yin']))

# ---- both ---------------------------------------------------------------------------------------

def show(who, paper):
    """Draw it with that one, and only then take the other away, so that nothing flashes."""
    if who == 'yin':
        try:
            yin_show(paper)
        except (RuntimeError, OSError):
            yin_stop()              # not on this graphics card, or not this file
            who = 'shell'
        else:
            shell_stop()
    if who == 'shell':
        shell_show(paper)
    clear(who)
    return who

def clear(who):
    """Every other wallpaper program of this session goes; only one can be seen anyway."""
    if who:
        end([pid for pid in here(PAINTERS) if who != 'yin' or read(f'/proc/{pid}/comm') != 'yin'])

def runs(who):
    return yin_runs() if who == 'yin' else shell_runs()

def stop():
    """Neither of them; other programs are left alone."""
    shell_stop()
    if (YIN/'yin').exists():
        end([pid for pid in here(['yin']) if os.path.realpath(f'/proc/{pid}/exe') == str((YIN/'yin').resolve())])
