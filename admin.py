#!/usr/bin/env python3
"""Upkeep for the shell: what the Settings window's Admin page does. Also works in a terminal:

    admin.py status            version, health and backups
    admin.py check             look for updates (the only thing here that goes online, with update)
    admin.py update            back up, update, restart; goes back by itself if the new version won't start
    admin.py reload | restart  the bar
    admin.py backup
    admin.py restore NAME      backs up first, too
    admin.py export            maintainer's copy only: make the public release folder

Prints one JSON object; {"error": "..."} when something didn't work out.
"""
import importlib.util
import json
import os
import re
import shlex
import shutil
import signal
import subprocess
import sys
import tarfile
import tempfile
import time
import zlib

ROOT = os.path.dirname(os.path.realpath(__file__))
SHELL = os.path.join(ROOT, "shell.qml")
STATE = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "quickshell-snapshots")
KEEP = 10
BACKUP = re.compile(r"backup-\d{8}-\d{6}\.tar\.gz")
# written by the shell itself, so a change there is not somebody's own edit
OWN_WRITES = {"colors.json"}
PROGRAMS = {
    "cava": "audio wave", "cliphist": "clipboard", "wl-copy": "clipboard", "wtype": "clipboard pasting",
    "grim": "screenshots", "magick": "screenshots", "ffmpeg": "theme previews", "jq": "tray parking",
}


class Trouble(Exception):
    pass


def run(*command, timeout=20, check=True):
    env = dict(os.environ, GIT_TERMINAL_PROMPT="0", LC_ALL="C")
    try:
        done = subprocess.run(command, capture_output=True, text=True, errors="replace", timeout=timeout, env=env, stdin=subprocess.DEVNULL)
    except FileNotFoundError:
        raise Trouble(command[0] + " isn't installed")
    except subprocess.TimeoutExpired:
        raise Trouble(command[0] + " took too long")
    if check and done.returncode:
        lines = (done.stderr or done.stdout).strip().splitlines()
        raise Trouble(lines[-1][:200] if lines else command[0] + " failed")
    return done.stdout


def git(*args, **kw):
    return run("git", "-C", ROOT, *args, **kw).strip()


# ---- version and updates ----------------------------------------------------------------

def is_clone():
    return os.path.exists(os.path.join(ROOT, ".git"))


def version():
    if not is_clone():
        return ""
    try:
        return git("log", "-1", "--format=%h  ·  %cd", "--date=format:%-d %b %Y")
    except Trouble:
        return ""


def incoming():
    subjects = git("log", "--format=%s", "HEAD..@{u}").splitlines()
    return {"updates": len(subjects), "latest": subjects[0] if subjects else ""}


def check():
    if not is_clone():
        raise Trouble("Not installed with git")
    try:
        git("fetch", "--quiet", timeout=40)
    except Trouble:
        raise Trouble("Couldn't reach the update server")
    return incoming()


def update():
    if not check()["updates"]:
        return {"message": "Up to date"}
    changed = git("diff", "--name-only", "HEAD").splitlines()
    mine = [f for f in changed if f not in OWN_WRITES]
    if mine:
        raise Trouble("You edited " + mine[0] + (f" and {len(mine) - 1} more" if len(mine) > 1 else ""))
    if git("rev-list", "--count", "@{u}..HEAD") != "0":
        raise Trouble("Your copy has commits of its own")
    backup()
    before = git("rev-parse", "HEAD")

    def move(target, *how):
        # Set aside what the shell wrote, but only where the two versions differ there
        kept = {}
        for name in set(git("diff", "--name-only", "HEAD", target).splitlines()) & OWN_WRITES & set(changed):
            with open(os.path.join(ROOT, name), "rb") as f:
                kept[name] = f.read()
        if kept:
            git("checkout", "--", *kept)
        try:
            git(*how, target)
        finally:
            for name, data in kept.items():
                write(os.path.join(ROOT, name), data)

    move("@{u}", "merge", "--ff-only", "--quiet")
    try:
        restart()
    except Trouble as e:
        changed = git("diff", "--name-only", "HEAD").splitlines()
        move(before, "reset", "--keep")
        restart()
        raise Trouble("Update didn't start, went back: " + str(e))
    return {"message": "Updated"}


# ---- the running bar --------------------------------------------------------------------

def qs(*args, **kw):
    return run("qs", "-p", SHELL, *args, **kw)


def log():
    """The log since the last (re)load."""
    lines = qs("log", "--no-color", "-t", "2000", check=False).splitlines()
    starts = [i for i, line in enumerate(lines) if "Reloading configuration" in line or "Launching config" in line]
    return lines[starts[-1]:] if starts else lines


def running():
    """Process ids of the bar; other Quickshell programs aren't in this list."""
    return [int(pid) for pid in re.findall(r"Process ID: (\d+)", run("qs", "list", "-p", SHELL, check=False))]


def stop():
    # Not `qs kill`: a bar that couldn't load its files never answers that
    for how in (signal.SIGTERM, signal.SIGKILL):
        for pid in running():
            try:
                os.kill(pid, how)
            except ProcessLookupError:
                pass
        for _ in range(30):
            if not running():
                return
            time.sleep(0.1)
    raise Trouble("The bar won't stop")


def errors(lines):
    return [re.sub(r"^\s*ERROR\s*[\w.]*:?\s*", "", l).strip() for l in lines if re.match(r"\s*ERROR", l)]


def settle(skip=0):
    """Wait until the bar has loaded, or says why it can't. Skips log lines from before."""
    for _ in range(50):
        time.sleep(0.2)
        lines = qs("log", "--no-color", check=False).splitlines()[skip:]
        if any("Failed to load configuration" in l for l in lines):
            time.sleep(0.2)     # the reasons come right after
            lines = qs("log", "--no-color", check=False).splitlines()[skip:]
            bad = [e.replace("caused by @", "") for e in errors(lines) if "Failed to load" not in e]
            raise Trouble(bad[-1][:160] if bad else "The bar didn't load")
        if any("Configuration Loaded" in l for l in lines) and running():
            return
    raise Trouble("The bar didn't load")


def reload():
    if not running():
        return restart()
    before = len(qs("log", "--no-color", check=False).splitlines())
    qs("ipc", "call", "shell", "reload", check=False)
    settle(before)
    return {"message": "Reloaded"}


def restart():
    stop()
    # Started by Hyprland, so it doesn't hang off this window
    # MALLOC_CONF as in hypr/gentoolarp-shell.lua
    # and the password prompt, where the bar had it: this came from the bar, so its environment did too
    polkit = 'GENTOOLARP_POLKIT=1 ' if os.environ.get('GENTOOLARP_POLKIT') == '1' else ''
    command = f'exec env {polkit}' '"MALLOC_CONF=${MALLOC_CONF:-narenas:2,background_thread:true,dirty_decay_ms:1000,muzzy_decay_ms:0}" qs -p ' + shlex.quote(SHELL)
    out = run("hyprctl", "dispatch", f"hl.dsp.exec_cmd({json.dumps(command, ensure_ascii=False)})", check=False)
    if "ok" not in out.split():
        run("hyprctl", "dispatch", "exec", command, check=False)
    settle()
    return {"message": "Restarted"}


# ---- backups ----------------------------------------------------------------------------

def write_all(files):
    """{path: (data, mode)}: all of them get written before the first one is replaced."""
    ready = []
    try:
        for path, (data, mode) in files.items():
            os.makedirs(os.path.dirname(path), exist_ok=True)
            fd, temp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".admin-")
            ready.append((temp, path))
            with os.fdopen(fd, "wb") as f:
                f.write(data)
            os.chmod(temp, mode)
        while ready:
            os.replace(*ready[0])
            ready.pop(0)
    finally:
        for temp, _ in ready:
            os.remove(temp)


def write(path, data, mode=0o644):
    write_all({path: (data, mode)})


def shell_files():
    for folder, dirs, files in os.walk(ROOT):
        # a subfolder with a shell.qml of its own is another program
        dirs[:] = [d for d in dirs if d not in (".git", "__pycache__")
                   and not os.path.exists(os.path.join(folder, d, "shell.qml"))]
        for name in files:
            path = os.path.join(folder, name)
            if not os.path.islink(path):
                yield os.path.relpath(path, ROOT)


def backups():
    names = [n for n in os.listdir(STATE) if BACKUP.fullmatch(n)] if os.path.isdir(STATE) else []
    out = []
    for name in sorted(names, reverse=True):
        when = time.strptime(name[7:22], "%Y%m%d-%H%M%S")
        out.append({"name": name, "label": time.strftime("%-d %b  %H:%M", when)})
    return out


def backup():
    os.makedirs(STATE, exist_ok=True)
    while os.path.exists(os.path.join(STATE, name := time.strftime("backup-%Y%m%d-%H%M%S.tar.gz"))):
        time.sleep(0.2)
    temp = os.path.join(STATE, "." + name)
    try:
        with tarfile.open(temp, "w:gz") as tar:
            for path in sorted(shell_files()):
                tar.add(os.path.join(ROOT, path), path)
        os.replace(temp, os.path.join(STATE, name))
    finally:
        if os.path.exists(temp):
            os.remove(temp)
    for old in backups()[KEEP:]:
        os.remove(os.path.join(STATE, old["name"]))
    return {"message": "Backed up"}


def restore(name):
    path = os.path.join(STATE, name)
    if not BACKUP.fullmatch(name) or not os.path.exists(path):
        raise Trouble("No such backup")
    contents = {}
    try:
        with tarfile.open(path) as tar:
            for member in tar:
                target = os.path.normpath(member.name)
                if member.isfile() and not os.path.isabs(target) and not target.startswith(".."):
                    contents[target] = (tar.extractfile(member).read(), member.mode & 0o777)
    except (tarfile.TarError, EOFError, zlib.error):
        raise Trouble("That backup is damaged")
    if "shell.qml" not in contents:
        raise Trouble("That backup is damaged")
    backup()
    changed = {}
    for target in sorted(contents, key=lambda t: t == "shell.qml"):
        data, mode = contents[target]
        full = os.path.join(ROOT, target)
        try:
            with open(full, "rb") as f:
                if f.read() == data:
                    continue
        except OSError:
            pass
        changed[full] = (data, mode)
    write_all(changed)
    restart()
    return {"message": "Restored"}


# ---- everything at a glance ---------------------------------------------------------------

def problems():
    missing = {}
    for program, use in PROGRAMS.items():
        if not shutil.which(program):
            missing.setdefault(program, use)
    out = [f"{program} ({use})" for program, use in missing.items()]
    if importlib.util.find_spec("PIL") is None:
        out.append("Pillow (clipboard thumbnails)")
    if shutil.which("fc-list"):
        fonts = run("fc-list", ":", "family", check=False)
        out += [f"{font} (font)" for font in ("JetBrainsMono Nerd Font", "Inter") if font not in fonts]
    return out


def status():
    up = bool(running())
    out = {
        "clone": is_clone(), "version": version(), "running": up, "missing": problems(),
        "errors": len(errors(log())) if up else 0, "backups": backups(),
        "maintainer": not is_clone() and not os.path.exists(os.path.join(ROOT, ".gentoolarp-shell-release"))
        and os.access(os.path.join(ROOT, "tools/make-release"), os.X_OK),
    }
    if out["clone"]:
        try:
            out.update(incoming())      # what the last check found; stays offline
        except Trouble:
            pass
    return out


def export():
    out = run(os.path.join(ROOT, "tools/make-release"), timeout=60).strip().splitlines()
    return {"message": out[-1].replace(os.path.expanduser("~"), "~") if out else "Exported"}


def main():
    actions = {"status": status, "check": check, "update": update, "reload": reload, "restart": restart,
               "backup": backup, "restore": restore, "export": export}
    name, args = (sys.argv[1] if len(sys.argv) > 1 else "status"), sys.argv[2:]
    if name not in actions or len(args) != (name == "restore"):
        sys.exit(__doc__)
    try:
        print(json.dumps(actions[name](*args)))
    except (Trouble, OSError, tarfile.TarError) as e:
        print(json.dumps({"error": str(e)}))
        sys.exit(1)


if __name__ == "__main__":
    main()
