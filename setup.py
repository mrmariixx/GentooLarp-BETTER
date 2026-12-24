#!/usr/bin/env python3
"""The working half of the setup wizard (setup.qml). For the install script:

    setup.py prepare    load the shell from hyprland.lua and have the wizard open at the next login

The wizard itself uses:

    setup.py info       what this computer has and how it is set up now, as JSON
    setup.py apply      carry out the choices on stdin; prints one JSON object per step as it goes
    setup.py canvas     fetch the infinite canvas from its author and build it
    setup.py yin        the same for yin, a wallpaper player
    setup.py sample t   how to start terminal t in the shell's look, before that is in its settings
    setup.py terms p    the terms of a proprietary one, as text
    setup.py install p… install packages offered in `info`; --accept=LICENCE for proprietary ones
    setup.py done       don't open the wizard by itself any more

Files it writes: config.json next to shell.qml, and in ~/.config/hypr gentoolarp-setup.{json,lua},
shell-settings.{json,lua} and, with the canvas, infinite-canvas.lua. hyprland.lua only gets the
lines that load them. Everything is copied to ~/.local/state/gentoolarp-shell first, and put back if
Hyprland finds errors in the result.
"""
import fcntl
import glob
import hashlib
import json
import os
import pwd
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request
from contextlib import contextmanager
from html.parser import HTMLParser

ROOT = os.path.dirname(os.path.realpath(__file__))
sys.dont_write_bytecode = True
sys.path.insert(1, os.path.join(ROOT, "theme-picker"))
import player
import terminals
from player import PAINTERS

HOME = os.path.expanduser("~")
CONFIG = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.join(HOME, ".config"), "hypr")
STATE = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.join(HOME, ".local/state"), "gentoolarp-shell")
CANVAS = os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.join(HOME, ".local/share"), "infinite-canvas")
CANVAS_DAEMON = os.path.join(CANVAS, "scripts/infinite_desktop_core.py")
# The infinite canvas is sarodscommits' work (MIT). It is fetched from there when asked for, at the
# version the patch here was made for: fixes for Hyprland 0.57.2 that aren't upstream yet.
CANVAS_URL = "https://codeberg.org/sarodscommits/hyprland-infinite-canvas"
CANVAS_COMMIT = "0fb34fa6e535694fa94e3d4e9d245c237b71cbf9"
CANVAS_PATCH = os.path.join(ROOT, "patches/infinite-canvas.patch")
CANVAS_SOURCE = os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.join(HOME, ".local/share"), "gentoolarp-shell/infinite-canvas")
CANVAS_CONFIG = os.environ.get("INFINITE_CANVAS_CONFIG") or os.path.join(CONFIG, "infinite-canvas.lua")
# yin, SaverinOnRails' wallpaper player (GPL-3), fetched, patched and built the same way. What the patch
# does is in the README; on NVIDIA it uses the driver's own CUDA, so NVIDIA's toolkit isn't needed.
YIN_URL = "https://github.com/SaverinOnRails/yin"
YIN_COMMIT = "ef3d2f7fb2b297322df28c7e0169d3d7aeb4e5bd"
YIN_PATCH = os.path.join(ROOT, "patches/yin.patch")
YIN = os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.join(HOME, ".local/share"), "gentoolarp-shell/yin")
YIN_NEEDS = {"wayland-client": "wayland", "wayland-protocols": "wayland-protocols", "libavformat": "ffmpeg", "libva-wayland": "libva", "egl": "libglvnd"}
FFMPEG = {"cuda": "ffmpeg with NVIDIA support", "vaapi": "ffmpeg with VA-API"}      # what yin decodes with, by hwaccel
PENDING = os.path.join(STATE, "first-run")
MAIN = os.path.join(CONFIG, "hyprland.lua")
SHELL_CONFIG = os.path.join(ROOT, "config.json")
SYSFS = os.environ.get("SHELL_SYSFS", "/sys")
STOCK = ("/usr/share/hypr/hyprland.lua", "/usr/local/share/hypr/hyprland.lua", "/etc/hypr/hyprland.lua")

OPTIONS = ["general.gaps_in", "general.gaps_out", "general.border_size", "general.layout",
           "decoration.rounding", "decoration.blur.enabled", "decoration.blur.size", "decoration.blur.passes",
           "decoration.shadow.enabled", "decoration.shadow.range", "animations.enabled",
           "input.kb_layout", "input.kb_variant", "input.kb_options", "input.follow_mouse", "input.sensitivity",
           "input.accel_profile", "input.natural_scroll", "input.touchpad.natural_scroll",
           "input.touchpad.tap-to-click", "input.touchpad.disable_while_typing", "misc.vrr", "render.cm_auto_hdr"]

TERMINALS = [("foot", "Foot"), ("kitty", "Kitty"), ("ghostty", "Ghostty"), ("alacritty", "Alacritty"), ("wezterm", "WezTerm"),
             ("konsole", "Konsole"), ("gnome-terminal", "GNOME Terminal"), ("xterm", "XTerm")]
BROWSERS = [("firefox", "Firefox"), ("zen", "Zen"), ("zen-browser", "Zen"), ("librewolf", "LibreWolf"), ("chromium", "Chromium"),
            ("google-chrome-stable", "Chrome"), ("brave", "Brave"), ("vivaldi", "Vivaldi"), ("helium", "Helium"),
            ("falkon", "Falkon"), ("qutebrowser", "qutebrowser")]
FILES = [("nautilus", "GNOME Files"), ("thunar", "Thunar"), ("dolphin", "Dolphin"), ("nemo", "Nemo"), ("pcmanfm-qt", "PCManFM"),
         ("pcmanfm", "PCManFM"), ("caja", "Caja"), ("cosmic-files", "COSMIC Files")]
# What can be installed from the wizard, by the ID in /etc/os-release. For another distribution, add it
# here and to scripts/setup-root. "apps" are [package, command, what it is like], "tools" are what
# building the canvas or yin takes. An app that isn't free software has to be in CLOSED as well.
PACKAGES = {
    "arch": {       # CachyOS too, by its ID_LIKE. Only what is in the repositories, nothing from the AUR
        "apps": {
            "terminal": [("foot", "foot", "Small and quick"),
                         ("kitty", "kitty", "Tabs, splits and pictures"),
                         ("ghostty", "ghostty", "Modern, with many themes"),
                         ("alacritty", "alacritty", "Fast and plain")],
            "browser": [("firefox", "firefox", "The open classic"),
                        ("chromium", "chromium", "What Chrome is made from"),
                        ("vivaldi", "vivaldi", "Everything can be changed"),
                        ("falkon", "falkon", "Light, from KDE"),
                        ("qutebrowser", "qutebrowser", "Driven by the keyboard")],
            "files": [("thunar", "thunar", "Light and simple"),
                      ("dolphin", "dolphin", "Full of features, from KDE"),
                      ("nautilus", "nautilus", "Clean, from GNOME"),
                      ("pcmanfm-qt", "pcmanfm-qt", "Very light")],
        },
        "tools": {"git": "git", "make": "make", "g++": "gcc", "pkg-config": "pkgconf", "Hyprland headers": "hyprland",
                  "python-evdev": "python-evdev", "meson": "meson", "wayland": "wayland",
                  "wayland-protocols": "wayland-protocols", "ffmpeg": "ffmpeg", "libva": "libva",
                  "libglvnd": "libglvnd", "nv-codec-headers": "ffnvcodec-headers",
                  FFMPEG["cuda"]: "ffmpeg", FFMPEG["vaapi"]: "ffmpeg"},
    },
    "fedora": {     # and the Copr repository install/fedora.sh adds. Fedora's ffmpeg is the free one
        "apps": {
            "terminal": [("foot", "foot", "Small and quick"),
                         ("kitty", "kitty", "Tabs, splits and pictures"),
                         ("alacritty", "alacritty", "Fast and plain")],
            "browser": [("firefox", "firefox", "The open classic"),
                        ("chromium", "chromium-browser", "What Chrome is made from"),
                        ("falkon", "falkon", "Light, from KDE"),
                        ("qutebrowser", "qutebrowser", "Driven by the keyboard")],
            "files": [("Thunar", "thunar", "Light and simple"),
                      ("dolphin", "dolphin", "Full of features, from KDE"),
                      ("nautilus", "nautilus", "Clean, from GNOME"),
                      ("pcmanfm-qt", "pcmanfm-qt", "Very light")],
        },
        "tools": {"git": "git-core", "make": "make", "g++": "gcc-c++", "pkg-config": "pkgconf-pkg-config", "Hyprland headers": "hyprland-devel",
                  "python-evdev": "python3-evdev", "meson": "meson", "wayland": "wayland-devel",
                  "wayland-protocols": "wayland-protocols-devel", "ffmpeg": "ffmpeg-free-devel", "libva": "libva-devel",
                  "libglvnd": "libglvnd-devel", "nv-codec-headers": "nv-codec-headers"},
    },
    "raye": {       # its Hyprland is too old for the canvas, so nothing for that
        "apps": {
            "terminal": [("foot", "foot", "Small and quick"),
                         ("kitty", "kitty", "Tabs, splits and pictures"),
                         ("ghostty", "ghostty", "Modern, with many themes"),
                         ("alacritty", "alacritty", "Fast and plain")],
            "browser": [("firefox", "firefox", "The open classic"),
                        ("falkon", "falkon", "Light, from KDE"),
                        ("qutebrowser", "qutebrowser", "Driven by the keyboard")],
            "files": [("dolphin", "dolphin", "Full of features, from KDE"),
                      ("thunar", "thunar", "Light and simple"),
                      ("nautilus", "nautilus", "Clean, from GNOME"),
                      ("pcmanfm-qt", "pcmanfm-qt", "Very light")],
        },
        "tools": {"git": "git", "g++": "g++", "pkg-config": "pkgconf", "meson": "meson", "wayland": "libwayland-dev",
                  "wayland-protocols": "wayland-protocols", "ffmpeg": "libavformat-dev libswscale-dev", "libva": "libva-dev",
                  "libglvnd": "libglvnd-dev", "nv-codec-headers": "libffmpeg-nvenc-dev"},
    },
    "gentoo": {
        "apps": {
            "terminal": [("gui-terms/foot", "foot", "Small and quick"),
                         ("x11-terms/kitty", "kitty", "Tabs, splits and pictures"),
                         ("gui-terms/ghostty", "ghostty", "Modern, with many themes"),
                         ("gui-terms/alacritty", "alacritty", "Fast and plain")],
            "browser": [("www-client/firefox-bin", "firefox", "The open classic"),
                        ("www-client/google-chrome", "google-chrome-stable", "Google's own"),
                        ("www-client/vivaldi", "vivaldi", "Everything can be changed"),
                        ("www-client/falkon", "falkon", "Light, from KDE"),
                        ("www-client/qutebrowser", "qutebrowser", "Driven by the keyboard")],
            "files": [("xfce-base/thunar", "thunar", "Light and simple"),
                      ("kde-apps/dolphin", "dolphin", "Full of features, from KDE"),
                      ("gnome-base/nautilus", "nautilus", "Clean, from GNOME"),
                      ("x11-misc/pcmanfm-qt", "pcmanfm-qt", "Very light")],
        },
        "tools": {"git": "dev-vcs/git", "make": "dev-build/make", "g++": "sys-devel/gcc", "pkg-config": "virtual/pkgconfig",
                  "python-evdev": "dev-python/evdev", "meson": "dev-build/meson", "wayland": "dev-libs/wayland",
                  "wayland-protocols": "dev-libs/wayland-protocols", "ffmpeg": "media-video/ffmpeg", "libva": "media-libs/libva",
                  "libglvnd": "media-libs/libglvnd", "nv-codec-headers": "media-libs/nv-codec-headers",
                  FFMPEG["cuda"]: "media-video/ffmpeg", FFMPEG["vaapi"]: "media-video/ffmpeg"},
        # what these have to be built with; scripts/setup-root knows the same ones
        "use": {"libva": "wayland", FFMPEG["cuda"]: "nvenc", FFMPEG["vaapi"]: "vaapi"},
    },
    "exherbo": {
        "apps": {
            "terminal": [("wayland-apps/foot", "foot", "Small and quick"),
                         ("x11-terms/kitty", "kitty", "Tabs, splits and pictures"),
                         ("x11-apps/alacritty", "alacritty", "Fast and plain")],
            "browser": [("net-www/firefox", "firefox", "The open classic, takes hours to build"),
                        ("net-www/falkon", "falkon", "Light, from KDE, takes hours to build")],
            "files": [("xfce-base/Thunar", "thunar", "Light and simple"),
                      ("kde/dolphin", "dolphin", "Full of features, from KDE"),
                      ("gnome-desktop/nautilus", "nautilus", "Clean, from GNOME")],
        },
        "tools": {"git": "dev-scm/git", "make": "sys-devel/make", "g++": "sys-devel/gcc", "pkg-config": "virtual/pkg-config",
                  "python-evdev": "dev-python/evdev", "meson": "sys-devel/meson", "wayland": "sys-libs/wayland",
                  "wayland-protocols": "sys-libs/wayland-protocols", "ffmpeg": "media/ffmpeg", "libva": "x11-libs/libva",
                  "libglvnd": "dev-libs/libglvnd", "nv-codec-headers": "media-libs/nv-codec-headers",
                  FFMPEG["cuda"]: "media/ffmpeg", FFMPEG["vaapi"]: "media/ffmpeg"},
        "use": {"libva": "wayland", FFMPEG["cuda"]: "nvenc", FFMPEG["vaapi"]: "vaapi"},
    },
}
# Proprietary apps: the wizard says so, and they are only installed once their terms are accepted.
# package: [what is closed, licence as the package manager calls it, the terms]
CLOSED = {
    "www-client/google-chrome": ["Closed source, from an advertising company. Nobody outside Google can check everything it does.", "google-chrome",
                                 "https://www.google.com/chrome/terms/"],
    "www-client/vivaldi": ["Partly closed source, from Vivaldi Technologies: the interface can't be freely changed or shared.", "Vivaldi",
                           "https://vivaldi.com/privacy/vivaldi-end-user-license-agreement/"],
}
CLOSED["vivaldi"] = CLOSED["www-client/vivaldi"]        # as Arch and CachyOS call it
# Programs that do the same job as the shell and get in its way
RIVALS = {"waybar", "mako", "dunst", "swaync", "eww", "ags", "ironbar"}
AGENTS = {"hyprpolkitagent", "polkit-gnome-au", "polkit-kde-auth", "polkit-mate-aut", "lxqt-policykit-", "lxpolkit"}


class Trouble(Exception):
    pass


def read(*path, default=""):
    try:
        with open(os.path.join(*path), encoding="utf-8", errors="surrogateescape") as f:
            return f.read()
    except OSError:
        return default


def write(path, text):
    """Whole or not at all; a symlinked config keeps its link."""
    path = os.path.realpath(path)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    mode = os.stat(path).st_mode & 0o777 if os.path.exists(path) else 0o644
    fd, temp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".setup-")
    try:
        with os.fdopen(fd, "w", encoding="utf-8", errors="surrogateescape") as f:
            f.write(text)
        os.chmod(temp, mode)
        os.replace(temp, path)
    except BaseException:
        os.unlink(temp)
        raise


def load_json(path):
    try:
        data = json.loads(read(path) or "{}")
    except ValueError:
        return {}
    return data if isinstance(data, dict) else {}


def run(*command, timeout=10, stdin=None):
    try:
        done = subprocess.run(command, capture_output=True, timeout=timeout, encoding="utf-8", errors="replace",
                              **({"input": stdin} if stdin is not None else {"stdin": subprocess.DEVNULL}))
        return done.returncode, done.stdout, done.stderr
    except (OSError, subprocess.TimeoutExpired) as e:
        return 127, "", str(e)


def hyprctl(*args):
    code, out, _ = run("hyprctl", *args)
    return out if code == 0 else ""


def hypr_json(*args):
    try:
        return json.loads(hyprctl(*args, "-j"))
    except ValueError:
        return None


# ---- hyprland.lua -----------------------------------------------------------------------

PRE = ('-- Shell Settings preamble: records binds so the Settings window can list and move them. Keep this first.\n'
       'pcall(dofile, os.getenv("HOME") .. "/.config/hypr/shell-settings-pre.lua")\n\n')
SHELL = '-- The shell: bar, blur and shortcuts\ndofile(os.getenv("HOME") .. "/.config/quickshell/hypr/gentoolarp-shell.lua")\n'
END = ("-- Settings from the shell's Settings window. Keep this at the end so they win.\n"
       'pcall(dofile, os.getenv("HOME") .. "/.config/hypr/shell-settings.lua")\n')


def loads(text, name):
    """Position of the line that loads the file, or -1. Commented lines don't count."""
    m = re.search(r"^(?!\s*--).*" + re.escape(name), text, re.M)
    return m.start() if m else -1


LOCKS = r"(?:^|[/\s])(?:lock|lock\.sh|hyprlock|swaylock|lock\.qml)(?:\s+-\S+)*$"


def starts(line):
    """The command a line of hyprland.lua starts by itself (not a shortcut), or ''."""
    m = re.match(r"""\s*hl\.exec_cmd\("((?:[^"\\]|\\.)*)"\)""", line)
    return m[1] if m else ""


def does(what, line):
    """Whether a line of hyprland.lua is what takes care of the lock, the canvas and so on."""
    if line.lstrip().startswith("--"):
        return False
    if what == "canvas":
        return "infinite-canvas/canvas.lua" in line and "dofile" in line
    command = starts(line)
    if what == "lock":
        return any(re.search(LOCKS, part.strip()) for part in command.split(";"))
    return bool(command and re.search({"bar": r"quickshell/shell\.qml(?!.* ipc )", "clipboard": r"cliphist store",
                                       "wallpaper": rf"(?<![\w-])(?:{'|'.join(PAINTERS)})(?![\w-])",
                                       "polkit": r"polkit\.qml|polkit\S*agent|lxpolkit"}[what], command))


OWN = ("bar", "polkit", "clipboard", "lock", "canvas", "wallpaper")
OFF, WAS = "-- off (setup wizard): ", "-- was (setup wizard): "


def owned(text):
    """What the config does by itself, without gentoolarp-shell.lua."""
    return {what: any(does(what, line) for line in text.splitlines()) for what in OWN}


def switch(text, what, on):
    """Turn one of those off, keeping the line as a comment, or on again if it was turned off here."""
    out, lines, i = [], text.split("\n"), 0
    while i < len(lines):
        line = lines[i]
        i += 1
        kept = re.match(r"(\s*)(?:" + re.escape(OFF) + "|" + re.escape(WAS) + ")(.*)$", line)
        if kept and does(what, kept[2]):
            if on:
                i += WAS in line        # the shortened one comes right after
                line = kept[1] + kept[2]
        elif not on and does(what, line):
            indent = line[:len(line) - len(line.lstrip())]
            rest = [p for p in starts(line).split(";") if not re.search(LOCKS, p.strip())] if what == "lock" else []
            if any(p.strip() for p in rest):
                out.append(indent + WAS + line.strip())
                line = line.replace(starts(line), ";".join(rest).rstrip())
            else:
                line = indent + OFF + line.strip()
        out.append(line)
    return "\n".join(out)


def handmade(text):
    """A config that starts the bar by itself: it has its own shortcuts too."""
    return owned(text)["bar"]


def linked(text, shell_too=True):
    """The config with the lines that load the shell's three files, each where it belongs."""
    shell, pre, last = SHELL, PRE, END
    if CONFIG != os.path.join(HOME, ".config/hypr"):
        pre, last = (re.sub(r'os\.getenv\("HOME"\) \.\. "/\.config/hypr/([\w.-]+)"', lambda m: lua(os.path.join(CONFIG, m[1])), t) for t in (pre, last))
    if ROOT != os.path.realpath(os.path.join(HOME, ".config/quickshell")):
        shell = shell.replace('os.getenv("HOME") .. "/.config/quickshell/hypr/gentoolarp-shell.lua"', lua(ROOT + "/hypr/gentoolarp-shell.lua"))
    if loads(text, "shell-settings-pre.lua") < 0:
        text = pre + text
    if text and not text.endswith("\n"):
        text += "\n"
    end = loads(text, "shell-settings.lua")
    if shell_too and loads(text, "hypr/gentoolarp-shell.lua") < 0:
        if end < 0:
            text += "\n" + shell
        else:
            # in front of the settings, and of the comment that belongs to them
            before = text[:end]
            while re.search(r"(^|\n)[ \t]*--[^\n]*\n$", before):
                before = before[:before.rstrip("\n").rfind("\n") + 1]
            text = before + shell + "\n" + text[len(before):]
    if end < 0:
        text += "\n" + last
    return text


def link(shell_too=True):
    # no config yet: Hyprland would write its example one, so start from that
    text = read(MAIN) or next((read(f) for f in STOCK if os.path.exists(f)), "")
    pre = os.path.join(CONFIG, "shell-settings-pre.lua")
    source = read(ROOT, "hypr/shell-settings-pre.lua")
    if read(pre) != source:
        write(pre, source)
    if linked(text, shell_too) != read(MAIN):
        write(MAIN, linked(text, shell_too))


def is_stock(text):
    """An untouched example config, so there is nothing of the user's to respect."""
    def bare(t):
        for ours in (PRE, SHELL, END):
            for line in ours.splitlines():
                t = t.replace(line, "") if line else t
        t = re.sub(r"^(?:pcall\(dofile, |dofile\().*/(?:shell-settings-pre|hypr/gentoolarp-shell|shell-settings)\.lua\"\)$", "", t, flags=re.M)
        t = re.sub(r"^\s*(autogenerated|hl\.config\(\{\s*autogenerated).*$", "", t, flags=re.M)
        return [line.strip() for line in t.splitlines() if line.strip() and not line.strip().startswith("--")]
    mine = bare(text)
    return not mine or any(mine == bare(read(f)) for f in STOCK if os.path.exists(f))


def lua(value, indent=""):
    if isinstance(value, bool):
        return "true" if value else "false"
    if value is None:
        return "nil"
    if isinstance(value, (int, float)):
        return repr(value)
    if isinstance(value, str):
        return '"' + value.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\r", "") + '"'
    inner = indent + "\t"
    if isinstance(value, list):
        rows = [inner + lua(v, inner) for v in value]
    else:
        rows = [inner + (k if re.fullmatch(r"[A-Za-z_]\w*", k) else f"[{lua(k)}]") + " = " + lua(v, inner) for k, v in value.items()]
    return "{\n" + ",\n".join(rows) + ",\n" + indent + "}" if rows else "{}"


# ---- what is here -------------------------------------------------------------------------

def machine():
    batteries = [d for d in glob.glob(SYSFS + "/class/power_supply/*")
                 if read(d, "type").strip() == "Battery" and read(d, "scope").strip() != "Device"]
    # DMI chassis types: portable, laptop, notebook, sub notebook, tablet, convertible, detachable
    portable = read(SYSFS, "class/dmi/id/chassis_type").strip() in {"8", "9", "10", "11", "14", "30", "31", "32"}
    maker = read(SYSFS, "class/dmi/id/sys_vendor").strip()
    model = read(SYSFS, "class/dmi/id/product_name").strip()
    if maker.upper().startswith("LENOVO"):
        model = read(SYSFS, "class/dmi/id/product_version").strip() or model
    if re.search(r"o\.?e\.?m|default|system (product|manufacturer)|not applicable", model, re.I):
        model = ""
    mice = (hypr_json("devices") or {}).get("mice", [])
    return {"laptop": bool(batteries) or portable, "model": model,
            "touchpad": any(re.search("touchpad|trackpad", m.get("name", ""), re.I) for m in mice)}


def options():
    out = {}
    for key in OPTIONS:
        value = hypr_json("getoption", key.replace(".", ":"))
        if not isinstance(value, dict):
            continue
        for kind in ("int", "float", "bool", "str", "css"):
            if kind in value:
                v = value[kind]
                if kind == "float":
                    v = round(v, 3)
                elif kind == "str":
                    v = "" if v == "[[EMPTY]]" else v
                elif kind == "css":
                    v = int(float(str(v).split()[0]))
                out[key] = v
                break
    return out


def xkb_list():
    """Every layout and variant as [layout, variant, name]."""
    roots = [os.environ.get("XKB_CONFIG_ROOT", ""), "/usr/share/X11/xkb", "/usr/share/xkeyboard-config-2", "/usr/local/share/X11/xkb"]
    text = next((t for t in (read(r, "rules/evdev.lst") for r in roots if r) if t), "")
    part, out = "", []
    for line in text.splitlines():
        if line.startswith("!"):
            part = line[1:].strip()
        elif part == "layout" and (m := re.match(r"\s+(\S+)\s+(.+)", line)) and m[1] != "custom":
            out.append([m[1], "", m[2].strip()])
        elif part == "variant" and (m := re.match(r"\s+(\S+)\s+([^:\s]+):\s*(.+)", line)):
            out.append([m[2], m[1], m[3].strip()])
    return sorted(out, key=lambda e: (e[2].split(" (")[0].lower(), e[1] != "", e[2].lower()))


CONSOLE = {"uk": "gb", "la": "latam", "et": "ee", "sv": "se", "sg": "ch", "sf": "ch", "cf": "ca"}
NOT_LATIN = set("af am ara bd bg bt by er et eth ge gr il in iq ir kg kh kz la lk mk mm mn mv np pk ru sy th tj ua".split())


def system_layout(known):
    """The layout the rest of the system uses, for a Hyprland that was never told."""
    for path in ["/etc/vconsole.conf", "/etc/default/keyboard", *sorted(glob.glob("/etc/X11/xorg.conf.d/*.conf"))]:
        text = re.sub(r"^\s*#.*$", "", read(path), flags=re.M)
        layout = re.search(r'XKB_?LAYOUT"?[ \t=]+"?([\w,-]+)', text, re.I)
        if layout:
            variant = re.search(r'XKB_?VARIANT"?[ \t=]+"?([\w,-]+)', text, re.I)
            return [layout[1], variant[1] if variant else ""]
    keymap = re.search(r'^\s*keymap\s*=\s*"?([a-z]{2})\b', read("/etc/vconsole.conf") + read("/etc/conf.d/keymaps"), re.M | re.I)
    country = re.match(r"([a-z]+)_([A-Z]{2})", os.environ.get("LC_ALL") or os.environ.get("LANG") or "")
    # the console has other names for some; and English in Canada or India isn't typed on French or Hindi keys
    codes = [CONSOLE.get(keymap[1].lower(), keymap[1].lower())] if keymap else []
    if country:
        code = country[2].lower()
        codes.append("us" if country[1] == "en" and (code == "ca" or code in NOT_LATIN) else code)
    for code in codes:
        if code in known:
            # without Latin letters no command or password could be typed
            return ["us," + code, ","] if code in NOT_LATIN else [code, ""]
    return ["", ""]


def monitors():
    out = []
    for m in hypr_json("monitors") or []:
        w, h, scale = m["width"], m["height"], m["scale"]
        # Hyprland only takes scales that leave whole pixels
        fits = [s / 120 for s in (120, 144, 150, 160, 180, 192, 200, 210, 216, 240, 270, 288, 300, 360)
                if s == 120 or (w * 120) % s == 0 and (h * 120) % s == 0 and w * 120 / s >= 960]
        if not any(abs(s - scale) < 0.005 for s in fits):
            fits.append(scale)
        rates = {}
        for mode in m.get("availableModes", []):
            size, _, rate = mode.partition("@")
            if size == f"{w}x{h}":
                hz = float(rate.rstrip("Hz"))
                rates[round(hz)] = max(hz, rates.get(round(hz), 0))
        rates.setdefault(round(m["refreshRate"]), round(m["refreshRate"], 2))
        out.append({"name": m["name"], "label": (m.get("model") or "").strip() or m["name"], "width": w, "height": h,
                    "x": m["x"], "y": m["y"], "scale": scale, "scales": sorted(fits), "rate": round(m["refreshRate"]),
                    "rates": [[k, rates[k]] for k in sorted(rates)], "transform": m.get("transform", 0),
                    "tenbit": "2101010" in m.get("currentFormat", ""), "cm": m.get("colorManagementPreset", "srgb"),
                    "hdr": bool(m.get("hardwareDetails", {}).get("hdr")),
                    "mirror": m.get("mirrorOf", "none"), "vrr": bool(m.get("hardwareDetails", {}).get("vrrCapable"))})
    return out


def actions():
    """The shortcuts gentoolarp-shell.lua can set, read from the file itself."""
    found = re.findall(r'^\s*(panel|window|media|add)\("(\w+)", "([^"]+)", "([^"]+)"', read(ROOT, "hypr/gentoolarp-shell.lua"), re.M)
    return [{"id": i, "keys": k, "label": l, "group": "canvas" if g == "add" else g} for g, i, k, l in found]


MODS = ((64, "SUPER"), (4, "CTRL"), (8, "ALT"), (1, "SHIFT"))
DISPATCHERS = {"exec_cmd": "Shortcut", "focus": "Focus", "move": "Move window", "kill": "Force quit", "close": "Close window",
               "fullscreen": "Fullscreen", "float": "Float window", "drag": "Move window", "resize": "Resize window",
               "layout": "Turn split", "submap": "Submap", "exit": "Log out", "pseudo": "Pseudotile",
               "toggle_special": "Scratchpad"}


def commands(text):
    """What the shortcuts in hyprland.lua start, by their keys. hyprctl only says that they start something."""
    names = dict(re.findall(r'^\s*(?:local\s+)?(\w+)\s*=\s*"([^"]*)"', text, re.M))

    def value(expression):
        parts = [p.strip() for p in expression.split("..")]
        return "".join(p.strip('"') if p.startswith('"') else names.get(p, "") for p in parts)
    out = {}
    for keys, command in re.findall(r"""^(?!\s*--).*?hl\.bind\(([^,\n]+),\s*hl\.dsp\.exec_cmd\((\w+|"(?:[^"\\]|\\.)*")""", text, re.M):
        command = value(command)
        words = command.split()
        name = "Log out" if "hyprshutdown" in command or "dsp.exit" in command else os.path.basename(words[0]) if words else ""
        if re.fullmatch(r"[\w.+-]+", name.replace(" ", "")):
            out["+".join(sorted(k.strip().lower() for k in value(keys).split("+")))] = name
    return out


def foreign_binds(ours):
    """Shortcuts from the user's own config, as {"keys", "label"}."""
    mine = {(a["keys"].lower(), a["label"]) for a in ours}
    canvas = set()
    if load_json(os.path.join(CONFIG, "gentoolarp-setup.json")).get("canvas", {}).get("enabled") or loads(read(MAIN), "infinite-canvas/canvas.lua") >= 0:
        # hyprctl lists Super+Space+C as Super+C
        canvas = {re.sub(r"\bspace \+ ", "", k.lower()) for k in re.findall(r"^\s*\w+ = '([^']+ \+ [^']+)'", read(CANVAS_CONFIG), re.M)}
    configured = os.path.exists(os.path.join(CONFIG, "gentoolarp-setup.json"))
    labels = {a["label"] for a in ours}
    starts = commands(read(MAIN))
    out = []
    for b in hypr_json("binds") or []:
        if b.get("submap") or not b.get("key"):
            continue
        keys = " + ".join([name for bit, name in MODS if b["modmask"] & bit] + [b["key"]])
        label = b.get("description") or ""
        if (keys.lower(), label) in mine or configured and (label in labels or re.match(
                r"(Workspace|Move to workspace) \d|(Focus|Move window) (left|right|up|down)$|(Next|Previous) workspace$|(Move|Resize) window$", label)):
            continue
        kind = re.search(r"\((\w+)\)", b.get("dispatcher", ""))
        if not label and kind and kind[1] == "exec_cmd" and keys.lower() in canvas:
            continue
        if not label and kind and kind[1] == "exec_cmd":
            label = starts.get("+".join(sorted(k.strip().lower() for k in keys.split("+"))), "")
        out.append({"keys": keys, "label": label or DISPATCHERS.get(kind[1] if kind else "", "Shortcut")})
    return out


def tidy(comment):
    comment = re.sub(r"^\s*--+\s*", "", comment)
    comment = re.sub(r"\([^)]*\)|:.*$", "", comment)
    comment = re.sub(r"\s+", " ", comment).strip(" :,.")
    return comment[:1].upper() + comment[1:]


def deed(code):
    """What a piece of hyprland.lua does, in words, when its commands say so."""
    step = re.search(r'workspace\s*=\s*"[er]?([-+])\d+"', code)
    if step:
        way = "next" if step[1] == "+" else "previous"
        return f"Move to {way} workspace" if "window.move" in code else way.capitalize() + " workspace"
    script = re.search(r"""([\w-]+)\.(?:sh|py)\s*([\w-]*)["'\]]""", code)
    if script:
        return re.sub(r"[_-]+", " ", script[1] + " " + script[2]).strip()
    return ""


def own_binds():
    """The user's own shortcuts by name: {"id": keys in hyprland.lua, "keys": now or False, "label"}."""
    path = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or tempfile.gettempdir(), "gentoolarp-setup-binds.json")
    hyprctl("eval", "if shell_dump then shell_dump(" + lua(path) + ") end")
    try:
        binds = json.loads(read(path) or "null")
        os.remove(path)
    except (ValueError, OSError):
        binds = None
    if not isinstance(binds, list):
        return [{"id": b["keys"], "keys": b["keys"], "label": b["label"]} for b in foreign_binds(actions())
                if not re.search(r"\+ (SHIFT \+ )?(\d|left|right|up|down)$|mouse", b["keys"])]
    lines, main = read(MAIN).splitlines(), os.path.basename(MAIN)
    named = commands("\n".join(lines))
    rows, where = [], {}
    for b in binds:
        if b["submap"] or b["custom"] or b["mouse"] or "mouse" in b["keys"] or re.search(r"gentoolarp-shell\.lua|canvas\.lua|shell-settings|^\[C\]", b["src"]):
            continue
        origin = b["moved_from"] or b["id"]
        at = b["line"] - 1 if b["src"].endswith(main) and 0 < b["line"] <= len(lines) else -1
        while at > 0 and "hl.bind" not in lines[at]:     # the line may be the call's last one
            at -= 1
        comment = tidy(lines[at - 1]) if at > 0 and re.match(r"\s*--", lines[at - 1]) and "hl." not in lines[at - 1] else ""
        # up to where the call ends, for one that runs a function
        end = at
        if at >= 0 and (not re.search(r"\)\s*(--.*)?$", lines[at]) or re.search(r"function\([^)]*\)\s*$", lines[at])):
            end = next((n for n in range(at + 1, min(at + 25, len(lines))) if re.match(r"(end\s*[,)]|\))", lines[n])), at)
        code = "\n".join(lines[at:end + 1]) if at >= 0 else ""
        inside = next((tidy(l) for l in code.splitlines()[1:] if re.match(r"\s*--", l)), "")
        # one comment above several shortcuts names the lot of them, not each
        shared = comment and at + 1 < len(lines) and re.match(r"\s*hl\.bind", lines[at + 1])
        started = named.get("+".join(sorted(k.strip().lower() for k in origin.split("+"))), "")
        kind = re.search(r"\((\w+)\)", b["dispatcher"])
        action = started or DISPATCHERS.get(kind[1] if kind else "", "") if not (kind and kind[1] == "exec_cmd" and not started) else ""
        rows.append({"id": origin, "keys": False if b["disabled"] else b["keys"], "at": at,
                     "names": [n for n in ((b["description"], deed(code), started, comment, action) if shared or not comment else (b["description"], comment, deed(code), action)) + (inside,) if n]})
        where[at] = where.get(at, 0) + 1
    # rows of keys made in a loop (workspaces, arrows) aren't changed one by one
    rows = [r for r in rows if (r["at"] < 0 or where[r["at"]] < 3) and not re.search(r" \+ (left|right|up|down)$", r["id"], re.I)]
    seen, out = set(), []
    for r in rows:
        names = r["names"] or ["Shortcut"]
        label = next((n for n in names if n not in seen), names[0])
        seen.add(label)
        if r["id"] not in {o["id"] for o in out}:
            out.append({"id": r["id"], "keys": r["keys"], "label": label[:1].upper() + label[1:]})
    return out


def canvas_now():
    """The canvas's current settings, as far as the wizard asks about them."""
    _, out, _ = run("python3", os.path.join(CANVAS, "scripts/canvas_config.py"), "get")
    try:
        now = json.loads(out)
        return {"hold": now["gestures"]["pan"], "magnet": now["magnet"]["enabled"], "draw": now["drawterm"]["enabled"],
                "touch": now["touchcanvas"]["enabled"], "drag": now["gestures"]["drag"], "touchHold": now["gestures"]["touch"]}
    except (ValueError, KeyError, TypeError):
        return None


def processes():
    out = set()
    for path in glob.glob("/proc/[0-9]*/comm"):
        try:
            if os.stat(path).st_uid == os.getuid():
                out.add(read(path).strip())
        except OSError:
            pass
    return out


def other_shells():
    """Desktop shells of somebody else's that run on Quickshell too, by the most telling part of their path.
    There can only be one that shows notifications."""
    out = set()
    for pid in player.here(["qs", "quickshell"]):
        words = read(f"/proc/{pid}/cmdline").split("\0")
        if any(ROOT in w for w in words):
            continue
        which = next((b for a, b in zip(words, words[1:]) if a in ("-p", "--path", "-c", "--config")), "")
        parts = [p for p in which.replace(HOME, "").split("/") if p and not p.startswith(".") and p not in ("etc", "usr", "xdg", "share", "local", "config", "quickshell")
                 and not p.endswith(".qml")]
        out.add(parts[0] if parts else "another Quickshell")
    return out


def canvas_info():
    missing = [c for c in ("git", "make", "g++", "pkg-config") if not shutil.which(c)]
    if not missing and run("pkg-config", "--exists", "hyprland")[0]:
        missing.append("Hyprland headers")
    if run("python3", "-c", "import evdev")[0]:
        missing.append("python-evdev")
    tools = packages().get("tools", {})
    return {"installed": canvas_ready(), "missing": missing, "url": CANVAS_URL, "author": CANVAS_URL.split("/")[-2],
            "fixable": all(m in tools for m in missing) and bool(not missing or shutil.which("pkexec")), "input": "input" in groups(session=False)}


def packages():
    release = read("/etc/os-release")
    for key in ("ID", "ID_LIKE"):
        found = re.search(rf"^{key}=(.*)$", release, re.M)
        for name in found[1].strip("\"'").split() if found else []:
            if name in PACKAGES:
                return PACKAGES[name]
    return {}


def installed_apps():
    return {kind: [[c, n] for c, n in known if shutil.which(c)] for kind, known in
            (("terminal", TERMINALS), ("browser", BROWSERS), ("files", FILES))}


class Words(HTMLParser):
    """The readable part of a web page."""
    SKIP = {"script", "style", "noscript", "nav", "header", "footer", "form", "svg", "button", "template", "title"}
    BREAK = {"p", "div", "li", "ul", "ol", "h1", "h2", "h3", "h4", "h5", "h6", "br", "tr", "section", "article", "dt", "dd"}

    def __init__(self):
        super().__init__()
        self.out, self.main, self.inside, self.skipping = [], [], 0, 0

    def add(self, text):
        self.out.append(text)
        if self.inside:
            self.main.append(text)

    def handle_starttag(self, tag, attrs):
        self.skipping += tag in self.SKIP
        self.inside += tag == "main"
        if tag in self.BREAK:
            self.add("\n\u2022 " if tag == "li" else "\n" if tag == "br" else "\n\n")

    def handle_endtag(self, tag):
        self.skipping = max(0, self.skipping - (tag in self.SKIP))
        if tag in self.BREAK:
            self.add("\n")
        self.inside = max(0, self.inside - (tag == "main"))

    def handle_data(self, data):
        if not self.skipping:
            self.add(re.sub(r"\s+", " ", data))

    def text(self):
        text = "".join(self.main if len("".join(self.main)) > 1000 else self.out)
        text = re.sub(r"[ \t]*\n[ \t]*", "\n", text)
        text = re.sub(r"\u2022\n+(?=[^\u2022\s])", "\u2022 ", text)
        text = re.sub(r"^[\u2022\s]*$", "", text, flags=re.M)      # lists of nothing but pictures
        return re.sub(r"\n{3,}", "\n\n", text).strip()


def terms(package):
    """The terms of a proprietary app, as text: there may be no browser to read them in."""
    request = urllib.request.Request(CLOSED[package][2], headers={"User-Agent": "Mozilla/5.0", "Accept-Language": "en"})
    with urllib.request.urlopen(request, timeout=15) as page:
        words = Words()
        words.feed(page.read(4_000_000).decode("utf-8", "replace"))
    if not words.text():
        raise Trouble("Nothing to read there")
    return words.text()


def offers():
    """Apps that could be installed: {kind: [[package, command, name, what it is like, [why closed, licence, terms] or None]]}."""
    if not shutil.which("pkexec"):
        return {}
    names = dict(TERMINALS + BROWSERS + FILES)
    return {kind: [[p, c, names.get(c, c), about, CLOSED.get(p)] for p, c, about in found] for kind, found in packages().get("apps", {}).items()}


def canvas_stamp():
    return CANVAS_COMMIT + " " + hashlib.sha256(read(CANVAS_PATCH).encode(errors="replace")).hexdigest()[:16]


def canvas_ready():
    # one that was built here from an older patch is built again; somebody's own is theirs
    if os.path.isdir(CANVAS_SOURCE) and read(CANVAS_SOURCE, ".built") != canvas_stamp():
        return False
    return os.path.exists(os.path.join(CANVAS, "canvas.lua")) and bool(glob.glob(os.path.join(CANVAS, "lib/*.so")))


def groups(session):
    import grp
    if session:
        ids = set(os.getgroups())
        return {g.gr_name for g in grp.getgrall() if g.gr_gid in ids}
    user = pwd.getpwuid(os.getuid())
    return {g.gr_name for g in grp.getgrall() if user.pw_name in g.gr_mem or g.gr_gid == user.pw_gid}


def autologin():
    """Whether this user is logged in without a password at the start, and whether that can be had here."""
    user = pwd.getpwuid(os.getuid()).pw_name
    on = read("/etc/gentoolarp-autologin").strip() == user
    return {"on": on, "can": on or bool(shutil.which("pkexec")) and run(os.path.join(ROOT, "scripts/autologin"), "check", user)[0] == 0}


def external_brightness():
    """True when a monitor would need the udev rule before its brightness can be changed."""
    if os.path.exists("/etc/udev/rules.d/70-gentoolarp-shell-brightness.rules"):
        return False
    return any(read(s).strip() == "connected" and not re.search(r"-(eDP|LVDS|DSI)-", s)
               for s in glob.glob(SYSFS + "/class/drm/card*-*/status"))


def missing_programs():
    try:
        sys.path.insert(0, ROOT)
        import admin
        return [p.split(" (")[0] for p in admin.problems()]
    except Exception:       # only a hint, never a reason not to start
        return []


def info():
    main = read(MAIN)
    ours = actions()
    xkb = xkb_list()
    running = processes()
    user = pwd.getpwuid(os.getuid())
    status = hyprctl("status")
    return {
        "lua": "configProvider: lua" in status, "stock": is_stock(main), "handmade": handmade(main), "own": owned(main),
        "off": [what for what in OWN if switch(main, what, True) != main],
        "ownBinds": own_binds(), "canvasNow": canvas_now() if canvas_ready() else None,
        "name": (user.pw_gecos.split(",")[0] or user.pw_name).split(" ")[0],
        "machine": machine(), "options": options(), "monitors": monitors(),
        "xkb": xkb, "systemLayout": system_layout({e[0] for e in xkb}),
        "apps": installed_apps(), "offers": offers(),
        "actions": ours, "binds": foreign_binds(ours),
        "swipe": bool(re.search(r"^(?!\s*--)\s*hl\.gesture\(", main, re.M)),
        "canvas": canvas_info(), "yin": yin_info(), "externalBrightness": external_brightness(), "autologin": autologin(),
        "rivals": sorted(running & RIVALS | other_shells()), "agent": bool(running & AGENTS), "pkexec": bool(shutil.which("pkexec")),
        "cliphist": bool(shutil.which("cliphist") and shutil.which("wl-paste")),
        "setup": load_json(os.path.join(CONFIG, "gentoolarp-setup.json")),
        "settings": load_json(os.path.join(CONFIG, "shell-settings.json")),
        "missing": missing_programs(),
    }


# ---- carrying it out ------------------------------------------------------------------------

def say(step, state, note=""):
    try:
        print(json.dumps({"step": step, "state": state, "note": note}), flush=True)
    except BrokenPipeError:     # the wizard is gone; what was begun still gets finished
        os.dup2(os.open(os.devnull, os.O_WRONLY), 1)


def keep_copies():
    folder = os.path.join(STATE, time.strftime("before-setup-%Y%m%d-%H%M%S"))
    os.makedirs(folder, exist_ok=True)
    kept = {}
    for path in [MAIN, SHELL_CONFIG, CANVAS_CONFIG] + [os.path.join(CONFIG, n) for n in (
            "gentoolarp-setup.json", "gentoolarp-setup.lua", "shell-settings.json", "shell-settings.lua", "shell-settings-pre.lua")]:
        kept[path] = read(path, default=None)
        if kept[path] is None and os.path.exists(path):
            raise Trouble("Can't read " + path)      # and so neither change it nor put it back
        if kept[path] is not None:
            shutil.copy2(path, os.path.join(folder, os.path.basename(path)))
    # the first one, from before the wizard ever ran, stays
    for old in sorted(glob.glob(os.path.join(STATE, "before-setup-*")))[1:-4]:
        shutil.rmtree(old, ignore_errors=True)
    return kept


def put_back(kept):
    for path, text in kept.items():
        if text is None:
            if os.path.exists(path):
                os.remove(path)
        elif read(path) != text:
            write(path, text)


def config_errors():
    """The errors, by what they are without line numbers: our lines move the ones that were there before."""
    return {re.sub(r"(\.lua):\d+:", r"\1:", line.strip()): line.strip() for line in hyprctl("configerrors").splitlines() if line.strip()}


def new_errors(before, now):
    """Those that weren't there before; or all, when hyprland.lua stops at one and never gets to our lines."""
    if any(re.search(r"hyprland\.lua:.*( in main chunk$| near ['<])", e) for e in now):
        return set(now.values())
    return {line for e, line in now.items() if e not in before}


def reload_hyprland():
    """Load the new config; returns the errors it has."""
    if not hyprctl("reload").strip().startswith("ok"):
        return {}
    # any `hyprctl eval`, like the wizard's own, empties the list: look at once, and again for late ones
    errors = config_errors()
    time.sleep(0.6)
    return {**config_errors(), **errors}


def allow(wanted):
    """The things only root can do, with one password prompt for all."""
    code, _, err = run("pkexec", os.path.join(ROOT, "scripts/setup-root"), *wanted, timeout=300)
    if code == 0:
        return "done", ""
    return "skip", "No password given" if code in (126, 127) else (err.strip().splitlines() or ["Didn't work"])[-1][:120]


def install(wanted, accepted=(), uses=(), lean=False):
    """Have the distribution's package manager install these, telling how far it is. "" or what went wrong."""
    known = packages()
    allowed = {p for found in known.get("apps", {}).values() for p, _, _ in found} | set(" ".join(known.get("tools", {}).values()).split())
    wanted = [p for p in wanted if p in allowed]
    if not wanted:
        return "Nothing to install"
    closed = [p for p in wanted if p in CLOSED]
    if any(CLOSED[p][1] not in accepted for p in closed):
        return "Proprietary: accept its terms first"
    terms = [f"--accept={p}={CLOSED[p][1]}" for p in closed] + [f"--use={p}={flag}" for p, flag in uses] + ["--lean"] * lean
    say("install", "busy", "Waiting for your password")
    child = subprocess.Popen(["pkexec", os.path.join(ROOT, "scripts/setup-root"), "packages", *terms, *wanted], stdin=subprocess.DEVNULL,
                             stdout=subprocess.PIPE, stderr=subprocess.STDOUT, encoding="utf-8", errors="replace")
    lines, started = [], False
    for line in child.stdout:
        line = re.sub(r"\x1b\[[\d;]*m", "", line).strip()
        if not line:
            continue
        lines = (lines + [line])[-200:]
        if not started:
            started = True
            say("install", "busy", "Looking up packages")
        step = re.search(r">>> (?:Emerging|Installing)(?: binary)? \((\d+) of (\d+)\) (?:[\w+-]+/)?([\w+.-]+?)(?:-\d[\w.-]*)?(?:::|\s|$)", line)
        if step:
            say("install", "busy", f"{step[3]}, {step[1]} of {step[2]}")
        step = re.match(r"(?:\(\s*(\d+)/(\d+)\) )?(?:installing|upgrading|reinstalling) ([\w@.+-]+?)(?:\.\.\.|$)", line)       # pacman
        if step:
            say("install", "busy", step[3] + (f", {step[1]} of {step[2]}" if step[1] else ""))
        step = re.match(r"\[\s*(\d+)/(\d+)\] (?:Installing|Upgrading) ([\w.+-]+?)-(?:\d+:)?\d", line)       # dnf
        if step:
            say("install", "busy", f"{step[3]}, {step[1]} of {step[2]}")
        step = re.match(r"Setting up ([\w.+-]+)", line)       # apt
        if step:
            say("install", "busy", step[1])
    code = child.wait()
    if code == 0:
        return ""
    if code in (126, 127):
        return "No password given"
    text = "\n".join(lines)
    found = re.search(r"^(.+)\. All of it is in (\S+)$", text, re.M)       # install/cave.py
    if found:
        return f"{found[1]}. See {found[2]}"
    if re.search(r"error: 404|failed retrieving file|target not found|could not satisfy dependencies", text):
        return "Update the system first (sudo pacman -Syu), then try again"
    if re.search(r"No match for argument|Unable to locate package|Error 404|404  Not Found|Unable to fetch some archives", text):
        return "Update the system first, then try again"
    if re.search(r"unable to lock database|Could not get lock", text):
        return "Another package manager is busy, try again when it is done"
    if re.search(r"USE changes are necessary|built with USE flags to satisfy|keyword changes|license changes|are masked|have been masked|REQUIRED_USE", text):
        need = re.search(r'to satisfy "?([^"\s]+)', text) or re.search(r"^[>=~]*([\w-]+/\S+ \S+)", text, re.M)
        return "Portage wants changes in /etc/portage first" + (": " + need[1].strip('".') if need else "")
    return next((l.lstrip("*! ") for l in lines if re.search(r"error|failed", l, re.I)), lines[-1] if lines else "Didn't work")[:140]


def style_terminals(names):
    """The shell's look, for the ones without settings of their own."""
    for name in names:
        try:
            terminals.style(name)
        except (OSError, ValueError, KeyError) as e:
            print("terminals:", e, file=sys.stderr)


def install_tools(missing):
    known = packages()
    tools, uses = known.get("tools", {}), known.get("use", {})
    return install(list(dict.fromkeys(p for m in missing if m in tools for p in tools[m].split())), uses=[(tools[m], uses[m]) for m in missing if m in uses], lean=True)


@contextmanager
def one_at_a_time(name):
    """The wizard, its last step and the Settings window can all ask for the same thing."""
    os.makedirs(STATE, exist_ok=True)
    os.environ["GIT_TERMINAL_PROMPT"] = "0"
    with open(os.path.join(STATE, name + ".lock"), "w") as f:
        fcntl.flock(f, fcntl.LOCK_EX)
        yield


def fetch_canvas():
    """Get the infinite canvas from its author and build it; nothing uses it until it is switched on."""
    with one_at_a_time("canvas"):
        return "" if canvas_ready() else get_canvas()


def get_canvas():
    missing = canvas_info()["missing"]
    if missing:
        problem = install_tools(missing)
        left = canvas_info()["missing"]
        if problem or left:
            return problem or "Still needs " + ", ".join(left)
    say("canvas", "busy", "Downloading")
    if not os.path.exists(os.path.join(CANVAS_SOURCE, "install.sh")) or read(CANVAS_SOURCE, ".gentoolarp-shell") != canvas_stamp():
        part = CANVAS_SOURCE + ".part"
        shutil.rmtree(part, ignore_errors=True)
        os.makedirs(os.path.dirname(part), exist_ok=True)
        for command in (["git", "clone", "--quiet", "--no-checkout", CANVAS_URL, part],
                        ["git", "-C", part, "checkout", "--quiet", "--detach", CANVAS_COMMIT],
                        ["git", "-C", part, "apply", CANVAS_PATCH]):
            code, _, err = run(*command, timeout=300)
            if code:
                shutil.rmtree(part, ignore_errors=True)
                return (err.strip().splitlines() or ["Download failed"])[-1][:140]
        write(os.path.join(part, ".gentoolarp-shell"), canvas_stamp())
        shutil.rmtree(CANVAS_SOURCE, ignore_errors=True)
        os.rename(part, CANVAS_SOURCE)
    say("canvas", "busy", "Building")
    return build_canvas()


def build_canvas():
    log = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.join(HOME, ".cache"), "infinite-canvas-build.log")
    try:
        os.remove(log)
    except OSError:
        pass
    total = len(glob.glob(os.path.join(CANVAS_SOURCE, "plugins/*/main.cpp"))) or 5
    result = {}

    def work():
        result["out"] = run("bash", os.path.join(CANVAS_SOURCE, "install.sh"), timeout=1800)
    worker = threading.Thread(target=work)
    worker.start()
    shown = 0
    while worker.is_alive():
        worker.join(0.5)
        now = len(re.findall(r"^== ", read(log), re.M))
        if now != shown:
            shown = now
            say("canvas", "busy", f"Building, {now} of {total}")
    code, out, err = result["out"]
    if not code:
        write(os.path.join(CANVAS_SOURCE, ".built"), canvas_stamp())
    if code or not canvas_ready():
        lines = [re.sub(r"\x1b\[[\d;]*m", "", l) for l in (err + out).splitlines() if l.strip()]
        why = next((l for l in lines if "missing:" in l or "failed" in l), lines[-1] if lines else "")
        return re.sub(r"^!!\s*", "", why)[:160] or "Didn't build"
    return ""


def yin_stamp():
    return YIN_COMMIT + " " + hashlib.sha256(read(YIN_PATCH).encode(errors="replace")).hexdigest()[:16]


def yin_built():
    return os.path.exists(os.path.join(YIN, "release/yin")) and read(YIN, ".gentoolarp-shell") == yin_stamp()


def yin_info():
    nvidia = player.nvidia()
    built = yin_built()
    missing = [c for c in ("git", "g++", "pkg-config", "meson") if not shutil.which(c)]
    libs = {**YIN_NEEDS, "ffnvcodec": "nv-codec-headers"} if nvidia else YIN_NEEDS
    # without pkg-config there is no telling, so all of them: what is there already isn't installed again
    missing += [name for lib, name in libs.items() if "pkg-config" in missing or run("pkg-config", "--exists", lib)[0]]
    hwaccel = "cuda" if nvidia else "vaapi"
    if hwaccel not in run("ffmpeg", "-hide_banner", "-hwaccels")[1].split():
        missing = [m for m in missing if m != "ffmpeg"] + [FFMPEG[hwaccel]]
    tools = packages().get("tools", {})
    fixable = all(m in tools for m in missing) and bool(not missing or shutil.which("pkexec"))
    other = bool(shutil.which("yin") and shutil.which("yinctl"))
    return {"installed": built or other and not fixable, "missing": missing, "url": YIN_URL, "author": YIN_URL.split("/")[-2],
            "fixable": fixable, "why": ("Installs " if fixable else "Needs ") + ", ".join(missing) if missing else ""}


def fetch_yin():
    """Get yin from its author, patch it and build it, inside the user's own files."""
    with one_at_a_time("yin"):
        return "" if yin_built() else get_yin()


def get_yin():
    missing = yin_info()["missing"]
    if missing:
        problem = install_tools(missing)
        left = yin_info()["missing"]
        if problem or left:
            return problem or "Still needs " + ", ".join(left)
    say("yin", "busy", "Downloading")
    part = YIN + ".part"
    shutil.rmtree(part, ignore_errors=True)
    os.makedirs(os.path.dirname(part), exist_ok=True)
    release = os.path.join(part, "release")
    try:
        for doing, command in (("", ["git", "clone", "--quiet", "--no-checkout", YIN_URL, part]),
                               ("", ["git", "-C", part, "checkout", "--quiet", "--detach", YIN_COMMIT]),
                               ("Patching", ["git", "-C", part, "apply", YIN_PATCH]),
                               ("Building", ["meson", "setup", release, part, "--buildtype=release", f"-Denable_cuda={str(player.nvidia()).lower()}"]),
                               ("", ["meson", "compile", "-C", release])):
            if doing:
                say("yin", "busy", doing)
            code, out, err = run(*command, timeout=900)
            if code:
                lines = [line for line in (out + err).splitlines() if line.strip()]
                return next((line for line in lines if re.search(r"error", line, re.I)), lines[-1] if lines else "Didn't work")[:140]
        write(os.path.join(part, ".gentoolarp-shell"), yin_stamp())
        shutil.rmtree(YIN, ignore_errors=True)
        os.rename(part, YIN)
    finally:
        shutil.rmtree(part, ignore_errors=True)
    if load_json(SHELL_CONFIG).get("wallpaper") == "yin":       # an older one, or the built-in in its place
        with player.alone():
            player.yin_stop()
        run("python3", os.path.join(ROOT, "theme-picker/themes.py"), "start", timeout=60)
    return ""


def canvas_settings(want, setup, taken):
    """Our choices in the canvas's own settings file; the rest of it stays."""
    mod = setup.get("mod", "SUPER")
    always = want.get("mode") != "toggle"
    if owned(read(MAIN))["canvas"]:     # set up by hand: only what the wizard asked about
        now, out = canvas_now() or {}, {}
        for name, section, key in (("magnet", "magnet", "enabled"), ("draw", "drawterm", "enabled"), ("touch", "touchcanvas", "enabled")):
            if name in want and want[name] != now.get(name):
                out[section] = {key: want[name]}
        if want.get("hold") != now.get("hold"):
            out["gestures"] = {"pan": want["hold"], "zoom": want["hold"]}
        return out
    keys = {"zoom_in": f"{mod} + SPACE + X", "zoom_out": f"{mod} + SPACE + Z", "zoom_reset": f"{mod} + SPACE + C"}
    for d in ("left", "right", "up", "down"):
        keys.update({f"nav_{d}": f"{mod} + {d}", f"move_{d}": f"{mod} + SHIFT + {d}", f"resize_{d}": f"{mod} + CTRL + {d}"})
    if not setup.get("windows"):        # the user's own window shortcuts go first
        keys = {name: False if combo.lower() in taken else combo for name, combo in keys.items()}
    chosen = setup.get("keys", {}).get("canvas", f"{mod} + Y")
    keys["tile_toggle"] = chosen if always else False
    has_mouse = setup.get("windows") or any("mouse:272" in k for k in taken)
    return {
        "general": {"all_floating": always, "auto_layout": always, "mouse_binds": not has_mouse},
        "gestures": {"pan": want.get("hold", "SUPER ALT"), "zoom": want.get("hold", "SUPER ALT"), "touch": want.get("hold", "SUPER ALT"),
                     "drag": mod, "resize": mod},
        "keys": keys,
        "magnet": {"enabled": want.get("magnet", True)},
        "drawterm": {"enabled": want.get("draw", True), "command": os.path.join(ROOT, "scripts/open") + " terminal"},
        "touchcanvas": {"enabled": want.get("touch", False)},
    }


def canvas_daemons():
    """The canvas's own program, the one that sees the mouse, where it runs."""
    out = []
    for path in glob.glob("/proc/[0-9]*/cmdline"):
        try:
            if os.stat(path).st_uid == os.getuid() and CANVAS_DAEMON in read(path).split("\0")[:3]:
                out.append(int(path.split("/")[2]))
        except OSError:
            pass
    return out


def write_settings(plan):
    setup = plan["setup"]
    text = original = read(MAIN)
    start = setup.get("autostart", {})
    for what, on in (("lock", start.get("lock")), ("clipboard", start.get("clipboard")), ("polkit", start.get("polkit")),
                     ("canvas", setup.get("canvas", {}).get("enabled"))):
        text = switch(text, what, bool(on))
    shown = plan.get("shell", {}).get("wallpaper")
    if shown:       # one wallpaper program at a time
        text = switch(text, "wallpaper", shown == "off")
    if text != original:
        write(MAIN, text)
    own = setup["own"] = owned(text)
    # a config that starts the bar by itself only gets our part when something in it is wanted
    ours = not own["bar"] or loads(text, "hypr/gentoolarp-shell.lua") >= 0 or any(
        setup.get(k) for k in ("monitors", "motion", "borders", "borderColor", "swipe", "media")) or any(
        start.get(k) and not own[k] for k in ("lock", "clipboard", "polkit")) or bool(
        setup.get("canvas", {}).get("enabled") and not own["canvas"])
    if ours:
        write(os.path.join(CONFIG, "gentoolarp-setup.json"), json.dumps(setup, indent=2) + "\n")
        write(os.path.join(CONFIG, "gentoolarp-setup.lua"),
              "-- Written by the setup wizard (quickshell/setup.qml), read by quickshell/hypr/gentoolarp-shell.lua.\n"
              "return " + lua(setup) + "\n")
    write(os.path.join(CONFIG, "shell-settings.json"), json.dumps(plan["settings"], indent=2) + "\n")
    write(os.path.join(CONFIG, "shell-settings.lua"), plan["settingsLua"])
    link(ours)


def apply(plan):
    lua_config = plan.get("lua", True)
    setup = plan.setdefault("setup", {})
    canvas = plan.get("canvas", {})
    relogin = False
    taken = {b["keys"].lower() for b in foreign_binds(actions())}

    wanted = [p for p in plan.get("permissions", []) if p in ("brightness", "input", "autologin", "autologin-off")]
    if wanted:
        say("permissions", "busy")
        state, note = allow(wanted)
        say("permissions", state, note)
        relogin = state == "done" and "input" in wanted

    if lua_config and setup.get("canvas", {}).get("enabled"):
        say("canvas", "busy")
        problem = "" if canvas_ready() else fetch_canvas()
        if problem:
            setup["canvas"]["enabled"] = False
            say("canvas", "fail", problem)
        else:
            say("canvas", "done")

    say("settings", "busy")
    kept = {}
    try:
        kept = keep_copies()
        before = config_errors() if lua_config else {}
        if lua_config:
            write_settings(plan)
            if setup.get("canvas", {}).get("enabled"):
                changes = canvas_settings(canvas, setup, taken)
                code, _, err = run("python3", os.path.join(CANVAS, "scripts/canvas_config.py"), "set",
                                   json.dumps(changes)) if changes else (0, "", "")
                if code:
                    raise Trouble("Canvas settings: " + (err.strip().splitlines() or ["not saved"])[-1])
            errors = new_errors(before, reload_hyprland())
            if setup.get("swipe") and any("overshadowed" in e for e in errors):
                setup["swipe"] = False      # an included file already has that gesture
                write_settings(plan)
                errors = new_errors(before, reload_hyprland())
            if errors:
                raise Trouble(sorted(errors)[0][:200])
        write(SHELL_CONFIG, json.dumps(plan["shell"], indent=2) + "\n")
    except Exception as e:      # whatever it is, nothing stays half done
        put_back(kept)
        if lua_config:
            reload_hyprland()
        say("settings", "fail", str(e))
        say("end", "fail")
        return
    say("settings", "done")

    if plan.get("theme"):
        say("theme", "busy")
        code, out, _ = run("python3", os.path.join(ROOT, "theme-picker/themes.py"), "apply", plan["theme"], timeout=130)
        say("theme", "done" if code == 0 else "fail", "" if code == 0 else "Pick one with the theme switcher")

    chosen = os.path.basename((plan.get("shell", {}).get("terminal") or "").split(" ")[0])
    style_terminals([chosen] if chosen else [name for name, _ in installed_apps()["terminal"][:1]])

    if lua_config:
        on, running = setup.get("canvas", {}).get("enabled"), canvas_daemons()
        if on and "input" not in groups(session=True):
            relogin = True
        elif on and not running:
            command = f"python3 '{CANVAS_DAEMON}' > \"$XDG_RUNTIME_DIR/infinite-canvas.log\" 2>&1"
            hyprctl("dispatch", "hl.dsp.exec_cmd(" + lua(command) + ")")
        elif not on:
            for pid in running:
                try:
                    os.kill(pid, signal.SIGTERM)
                except ProcessLookupError:
                    pass
    done()
    say("end", "done", "relogin" if relogin else "")


def reads_conf(before=(0, 57)):
    """Hyprland before 0.57 still takes hyprland.conf; a leftover one means nothing to later ones.
    Before 0.55 there is nothing else."""
    # 0.53 wants XDG_RUNTIME_DIR even for this, and an installation may have none
    runtime = "XDG_RUNTIME_DIR=" + (os.environ.get("XDG_RUNTIME_DIR") or "/tmp")
    version = re.search(r"Hyprland v?(\d+)\.(\d+)", run("env", runtime, "Hyprland", "--version")[1])
    return bool(version) and (int(version[1]), int(version[2])) < before


CONF = os.path.join(CONFIG, "hyprland.conf")


def on_raye():
    return bool(re.search(r"^ID=[\"']?raye[\"']?$", read("/etc/os-release"), re.M))


def conf_text():
    """The hyprland.conf for a Hyprland too old for hyprland.lua, where there was none."""
    tilde = lambda path: path.replace(HOME, "~", 1) if path.startswith(HOME + "/") else path
    shell = tilde(ROOT)
    raye = "\n# Raye Linux's cursor, keyboard, screens and automatic lock\nsource = " + shell + "/hypr/raye.conf\n" if on_raye() else ""
    return ("# Loads gentoolarp-shell. Put your own Hyprland settings at the end of this file.\n"
            "monitor = , preferred, auto, auto\n" + raye +
            "\n# The shell: bar, blur and shortcuts\nsource = " + shell + "/hypr/gentoolarp-shell.conf\n"
            "\n# Settings from the shell's Settings window\nsource = " + tilde(CONFIG) + "/shell-settings.conf\n"
            "\n# ---- yours ----\n")


def prepare_conf():
    kept = read(CONF, default=None)
    if kept is not None and not re.search(r"^\s*autogenerated\s*=\s*(1|true)", kept, re.M):
        return False
    if kept is not None:        # Hyprland's own example, which nobody has touched
        shutil.copy2(CONF, CONF + time.strftime(".before-%Y%m%d-%H%M%S"))
    if os.path.exists(MAIN):    # means nothing to this Hyprland, but the Settings window would go by it
        os.rename(MAIN, MAIN + time.strftime(".before-%Y%m%d-%H%M%S"))
    needed = [os.path.join(CONFIG, "shell-settings.conf")]
    if on_raye():       # its session writes them at login, but Hyprland's own check wants them now
        needed += [os.path.join(os.path.dirname(CONFIG), "raye-hyprland", n) for n in ("keyboard.conf", "monitors.conf")]
    for path in needed:
        if not os.path.exists(path):
            write(path, "")
    write(CONF, conf_text())
    return True


def prepare():
    if reads_conf((0, 55)) and prepare_conf():
        style_terminals([name for name, _ in installed_apps()["terminal"][:1]])
        write(PENDING, "")
        print("The wizard opens when the bar starts next")
        return
    if not os.path.exists(MAIN) and os.path.exists(os.path.join(CONFIG, "hyprland.conf")) and reads_conf():
        # a hyprland.lua next to it would take over from it
        write(PENDING, "")
        print("You use hyprland.conf. Add this line to it, and the wizard opens at the next login:\n"
              f'exec-once = MALLOC_CONF=narenas:2,background_thread:true,dirty_decay_ms:1000,muzzy_decay_ms:0 qs -p {ROOT}/shell.qml')
        return
    kept = keep_copies()
    before = config_errors()
    try:
        link(not handmade(read(MAIN)))
    except OSError as e:
        put_back(kept)
        raise Trouble(f"Can't change your Hyprland config: {e}")
    if new_errors(before, reload_hyprland()):
        put_back(kept)
        reload_hyprland()
        raise Trouble("Hyprland found errors in the new config, so it was put back")
    # before the first window of it: foot doesn't change its padding or font while it is open
    style_terminals([name for name, _ in installed_apps()["terminal"][:1]])
    write(PENDING, "")
    print("The wizard opens when the bar starts next")


def done():
    if os.path.exists(PENDING):
        os.remove(PENDING)


def main():
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")      # whatever the locale
    name = sys.argv[1] if len(sys.argv) == 2 else ""
    if sys.argv[1:2] == ["install"] and len(sys.argv) > 2:
        problem = install([a for a in sys.argv[2:] if not a.startswith("--")], [a[9:] for a in sys.argv[2:] if a.startswith("--accept=")])
        if not problem:
            style_terminals([c for p, c, _ in packages()["apps"]["terminal"] if p in sys.argv[2:]])
        say("install", "fail" if problem else "done", problem)
        print(json.dumps({"step": "end", "apps": installed_apps()}))
        return
    if sys.argv[1:2] == ["terms"] and len(sys.argv) == 3 and sys.argv[2] in CLOSED:
        print(terms(sys.argv[2]))
        return
    if sys.argv[1:2] == ["sample"] and len(sys.argv) == 3:
        print(json.dumps(terminals.sample(sys.argv[2])))
        return
    if name == "canvas":
        problem = fetch_canvas()
        say("canvas", "fail" if problem else "done", problem)
        print(json.dumps({"step": "end", "canvas": canvas_info(), "canvasNow": canvas_now() if canvas_ready() else None}))
        return
    if name == "yin":
        problem = fetch_yin()
        say("yin", "fail" if problem else "done", problem)
        print(json.dumps({"step": "end", "yin": yin_info()}))
        return
    if name == "info":
        print(json.dumps(info()))
    elif name == "apply":
        apply(json.load(sys.stdin.buffer))
    elif name == "prepare":
        prepare()
    elif name == "done":
        done()
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    try:
        main()
    except Trouble as e:
        sys.exit(str(e))
