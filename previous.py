#!/usr/bin/env python3
"""The settings from before this shell: which there are, and which of them stay in use.

    scan                what was found and what is kept, as JSON
    set                 keep these, as JSON on stdin: {"source": ID, "keep": {"monitors": true, ...}, "apps": {"alacritty": true}}
    ask                 the same as a question in the terminal, for dotfiles/install.sh

Hyprland's are the hypr.before-DATE folders dotfiles/install.sh leaves, the hyprland.lua.before-DATE and
hyprland.conf files next to the config in use, and nothing in them is ever changed. hypr/previous.lua runs
the chosen one next to the new config and lets only the kept parts through. Other programs' settings
(alacritty, fastfetch) trade places with the ones that came with the dotfiles, and back.
"""
import glob
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parent
HOME = Path.home()
CONFIG = Path(os.environ.get("XDG_CONFIG_HOME") or HOME / ".config")
HYPR = CONFIG / "hypr"
MAIN = HYPR / "hyprland.lua"
CHOICE = HYPR / "gentoolarp-previous.lua"
STATE = Path(os.environ.get("XDG_STATE_HOME") or HOME / ".local/state") / "gentoolarp-shell"
SAVED = STATE / "previous.json"             # once this exists, nobody asks again
PARTS = ("monitors", "input", "binds", "look", "animations", "rules", "env", "autostart")
APPS = ("alacritty", "fastfetch")
LINE = 'pcall(dofile, os.getenv("HOME") .. "/.config/quickshell/hypr/previous.lua")'


def read(path):
    try:
        return Path(path).read_text(errors="replace")
    except OSError:
        return ""


def write(path, text):
    """Whole or not at all; a link stays a link."""
    path = Path(os.path.realpath(path))
    path.parent.mkdir(parents=True, exist_ok=True)
    part = path.with_name(f"{path.name}.{os.getpid()}.part")
    part.write_text(text)
    if path.exists():
        shutil.copymode(path, part)
    part.replace(path)


def saved():
    try:
        data = json.loads(read(SAVED) or "{}")
        return data if isinstance(data, dict) else {}
    except ValueError:
        return {}


# ---- what is there -----------------------------------------------------------------------------

def lua_text(main):
    """A config with the files it is made of, without comments."""
    text, seen, queue = "", set(), [main]
    while queue:
        path = queue.pop(0)
        if path in seen or len(seen) > 60:
            continue
        seen.add(path)
        part = re.sub(r"--[^\n]*", "", read(path))
        text += part + "\n"
        for name in re.findall(r"""require\s*\(?\s*["']([\w./-]+)["']""", part):
            queue.append(main.parent / ((name if "/" in name else name.replace(".", "/")) + ".lua"))
        for name in re.findall(r"""dofile[^\n]*?/hypr/([\w./-]+\.lua)["']""", part):
            if not name.startswith(("shell-settings", "gentoolarp-", "previous")):
                queue.append(main.parent / name)
    return text


def conf_lines(main):
    """A hyprland.conf with what it sources, as clean lines."""
    seen = set()

    def walk(path, depth=0):
        path = Path(path)
        if path in seen or depth > 8:
            return
        seen.add(path)
        for line in read(path).splitlines():
            line = re.sub(r"(?<!#)#(?!#).*", "", line).replace("##", "#").strip()
            m = re.match(r"source\s*=\s*(.+)", line)
            if m:
                wanted = os.path.expandvars(os.path.expanduser(m[1].strip()))
                wanted = str(path.parent / wanted)
                # it moved along with its folder
                if str(HYPR) in wanted and path.parent != HYPR:
                    wanted = wanted.replace(str(HYPR), str(main.parent), 1)
                for p in sorted(glob.glob(wanted)):
                    if "/quickshell/" not in p:
                        yield from walk(p, depth + 1)
            elif line:
                yield line
    yield from walk(main)


def contents(text, conf):
    """How much there is of every part, roughly: it is only for showing."""
    if conf:
        count = lambda pattern: len(re.findall(r"^\s*(?:" + pattern + ")", text, re.M))
        found = {"monitors": count(r"monitor(v2)?\b"), "input": count(r"input\b|device\b|kb_\w+|gesture"), "binds": count(r"bind\w*\s*="),
                 "look": count(r"general\b|decoration\b"), "animations": count(r"animation\s*=|bezier\s*="), "rules": 0,
                 "env": count(r"env\s*="), "autostart": count(r"exec-once\s*=")}
    else:
        count = lambda pattern: len(re.findall(pattern, text))
        found = {"monitors": count(r"hl\.monitor\s*\("), "input": count(r"\binput\s*=|hl\.(device|gesture)\b|kb_layout"), "binds": count(r"\b(hl\.)?bind\s*\("),
                 "look": count(r"\b(general|decoration)\s*="), "animations": count(r"hl\.(animation|curve)\s*\("),
                 "rules": count(r"hl\.(window|layer|workspace)_rule\s*\("), "env": count(r"hl\.env\s*\("), "autostart": count(r"hyprland\.start")}
    return {k: v for k, v in found.items() if v}


KNOWN = (("serpantinum", "Serpantinum"), ("caelestia", "Caelestia"), ("noctalia", "Noctalia"), ("hyprpanel", "HyprPanel"), ("waybar", "Waybar"),
         ("illogical", "illogical-impulse"), ("omarchy", "Omarchy"), ("eww", "Eww"), ("ags", "AGS"))


def sources():
    """Every earlier Hyprland config, the newest first."""
    paths = [Path(d) / n for d in glob.glob(glob.escape(str(CONFIG)) + "/hypr.before-*") + glob.glob(glob.escape(str(CONFIG)) + "/hypr.bak*")
             for n in ("hyprland.lua", "hyprland.conf")]
    paths += [Path(f) for f in glob.glob(glob.escape(str(HYPR)) + "/hyprland.*.before-*")]
    if MAIN.exists():
        paths.append(HYPR / "hyprland.conf")        # Hyprland reads the .lua instead
    out, seen = [], set()
    for path in paths:
        text = read(path)
        if not text.strip():
            continue
        conf = ".conf" in path.name
        whole = "\n".join(conf_lines(path)) if conf else lua_text(path)
        mark = hashlib.sha256(whole.encode()).hexdigest()
        if mark in seen or not (parts := contents(whole, conf)):
            continue
        seen.add(mark)
        dated = re.search(r"before-(\d{8})-?(\d{4})?", str(path))
        when = time.mktime(time.strptime(dated[1] + (dated[2] or "0000"), "%Y%m%d%H%M")) if dated else path.stat().st_mtime
        # an earlier copy of these dotfiles: what was changed in it is mostly the screens and the keyboard
        ours = "config/canvas" in text
        out.append({"id": str(path), "when": int(when), "conf": conf, "parts": parts, "ours": ours,
                    "name": "GentooLarp" if ours else next((n for word, n in KNOWN if re.search(r"\b" + word, whole, re.I)), "Hyprland")})
    # somebody else's setup first: an older copy of this one is less likely to be missed
    return sorted(out, key=lambda s: (s["ours"], -s["when"]))


def defaults(source):
    return {p: not source["ours"] or p in ("monitors", "input", "rules") for p in source["parts"]}


def same(a, b):
    return subprocess.run(["diff", "-rq", str(a), str(b)], capture_output=True).returncode == 0


def apps(state):
    """Programs whose earlier settings are still there."""
    out = {}
    for name in APPS:
        kept = state.get("apps", {}).get(name)
        if kept is not None and (STATE / "previous" / name).exists():
            out[name] = bool(kept)
            continue
        copies = sorted(glob.glob(glob.escape(str(CONFIG / name)) + ".before-*"), reverse=True)
        if any(not same(c, CONFIG / name) for c in copies[:1]):
            out[name] = False
    return out


def scan():
    state, found = saved(), sources()
    chosen = next((s for s in found if s["id"] == state.get("source")), found[0] if found else None)
    return {"asked": bool(state), "sources": found, "source": chosen["id"] if chosen else "",
            "keep": state["keep"] if chosen and chosen["id"] == state.get("source") else {}, "defaults": {s["id"]: defaults(s) for s in found},
            "apps": apps(state), "notes": state.get("notes", [])}


# ---- a hyprland.conf, in Lua ---------------------------------------------------------------------

def lua(value):
    """A value as Lua. JSON's quoting is Lua's too, apart from \\u, which ensure_ascii=False avoids."""
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, dict):
        return "{ " + ", ".join(f"[{lua(k)}] = {lua(v)}" for k, v in value.items()) + " }"
    return json.dumps(value, ensure_ascii=False)


def plain(text):
    text = text.strip()
    if text.lower() in ("true", "yes", "on", "false", "no", "off"):
        return text.lower() in ("true", "yes", "on")
    for kind in (int, float):
        try:
            return kind(text)
        except ValueError:
            pass
    return text


def gradient(text):
    """rgba(..) rgba(..) 45deg, which Lua wants in pieces; anything else as it is."""
    words = text.split() if isinstance(text, str) else []
    colors = [w for w in words if re.fullmatch(r"rgba?\([^()]*\)|0x[0-9a-fA-F]+", w)]
    angle = re.fullmatch(r"(-?\d+)deg", words[-1]) if words else None
    if not colors or len(colors) + bool(angle) != len(words) or len(words) == 1:
        return None
    return "{ colors = { " + ", ".join(lua(c) for c in colors) + " }, angle = " + (angle[1] if angle else "0") + " }"


def number(text, fallback=None):
    v = plain(text)
    return v if isinstance(v, (int, float)) and not isinstance(v, bool) else fallback


def dispatcher(name, rest):
    """hl.dsp for a dispatcher of old, or None."""
    rest = rest.strip()
    way = {"l": "left", "r": "right", "u": "up", "d": "down", "t": "up", "b": "down"}.get(rest, rest)
    special = re.fullmatch(r"special(?::(.*))?", rest)
    simple = {"killactive": "hl.dsp.window.close()", "forcekillactive": "hl.dsp.window.kill()", "pseudo": "hl.dsp.window.pseudo()", "pin": "hl.dsp.window.pin()",
              "togglefloating": 'hl.dsp.window.float({ action = "toggle" })', "centerwindow": "hl.dsp.window.center()", "exit": "hl.dsp.exit()",
              "togglesplit": 'hl.dsp.layout("togglesplit")', "togglegroup": "hl.dsp.group.toggle()",
              "fullscreen": f'hl.dsp.window.fullscreen({{ mode = "{"maximized" if rest == "1" else "fullscreen"}", action = "toggle" }})'}
    if name in simple:
        return simple[name]
    if name == "exec":
        return f"hl.dsp.exec_cmd({lua(re.sub(r'^\[[^\]]*\]\s*', '', rest))})"
    if name == "workspace" and rest:
        return f"hl.dsp.focus({{ workspace = {lua(rest)} }})"
    if name in ("movetoworkspace", "movetoworkspacesilent") and rest and "," not in rest:
        return f"hl.dsp.window.move({{ workspace = {lua(rest)}{', follow = false' if name.endswith('silent') else ''} }})"
    if name == "togglespecialworkspace":
        return f"hl.dsp.workspace.toggle_special({lua(special[1] or '') if special else lua(rest)})"
    if name == "movefocus":
        return f"hl.dsp.focus({{ direction = {lua(way)} }})"
    if name in ("movewindow", "swapwindow") and way in ("left", "right", "up", "down"):
        return f"hl.dsp.window.{'move' if name == 'movewindow' else 'swap'}({{ direction = {lua(way)} }})"
    if name == "resizeactive" and re.fullmatch(r"-?\d+\s+-?\d+", rest):
        x, y = rest.split()
        return f"hl.dsp.window.resize({{ x = {x}, y = {y}, relative = true }})"
    if name == "layoutmsg":
        return f"hl.dsp.layout({lua(rest)})"
    return None


def translate(main):
    """The Lua for a hyprland.conf, and the lines that have no translation here."""
    out, missed, names, where = ["-- Made from " + str(main).replace("\n", " ") + " by previous.py", "local function try(f, ...) pcall(f, ...) end"], [], {}, []
    starts = []
    for line in conf_lines(main):
        for name in sorted(names, key=len, reverse=True):
            if not line.startswith("$"):
                line = line.replace("$" + name, names[name])
        if line == "}":
            where = where[:-1]
            continue
        if line.endswith("{"):
            where.append(line[:-1].strip())
            continue
        key, sign, value = (p.strip() for p in line.partition("="))
        if not sign:
            continue
        if key.startswith("$"):
            for name in sorted(names, key=len, reverse=True):
                value = value.replace("$" + name, names[name])
            names[key[1:]] = value
            continue
        field = [f.strip() for f in value.split(",")]
        if key == "monitor":
            spec = {"output": field[0]}
            if field[1:2] == ["disable"]:
                spec["disabled"] = True
            else:
                for name, v in zip(("mode", "position", "scale"), field[1:4]):
                    spec[name] = number(v, v) if name == "scale" else v
                for name, v in zip(field[4::2], field[5::2]):
                    spec[name] = plain(v)
            out.append(f"try(hl.monitor, {lua(spec)})")
        elif key in ("env", "envd") and len(field) > 1:
            out.append(f"try(hl.env, {lua(field[0])}, {lua(value.partition(',')[2].strip())})")
        elif key == "exec-once":
            starts.append(f"  hl.exec_cmd({lua(re.sub(r'^\[[^\]]*\]\s*', '', value))})")
        elif key == "bezier" and len(field) == 5:
            points = [number(v, 0) for v in field[1:]]
            out.append(f'try(hl.curve, {lua(field[0])}, {{ type = "bezier", points = {{ {{{points[0]}, {points[1]}}}, {{{points[2]}, {points[3]}}} }} }})')
        elif key == "animation" and len(field) >= 2:
            spec = {"leaf": field[0], "enabled": bool(plain(field[1]))}
            if len(field) > 3:
                spec |= {"speed": number(field[2], 5), "bezier": field[3]}
            if len(field) > 4:
                spec["style"] = field[4]
            out.append(f"try(hl.animation, {lua(spec)})")
        elif re.fullmatch(r"bind[a-z]*", key) and not where:
            flags = key[4:]
            parts = [p.strip() for p in value.split(",", 4 if "d" in flags else 3)]
            label = parts.pop(2) if "d" in flags and len(parts) > 3 else ""
            if len(parts) < 3:
                missed.append(line)
                continue
            keys = " + ".join([m for m in re.split(r"[\s_+&]+", parts[0].upper()) if m] + [parts[1]])
            rest = parts[3] if len(parts) > 3 else ""
            action = ({"movewindow": "hl.dsp.window.drag()", "resizewindow": "hl.dsp.window.resize()"}.get(parts[2]) if "m" in flags else dispatcher(parts[2], rest))
            if not action:
                missed.append(line)
                continue
            opts = {name: True for flag, name in (("m", "mouse"), ("l", "locked"), ("e", "repeating"), ("r", "release"), ("n", "non_consuming")) if flag in flags}
            if label:
                opts["description"] = label
            out.append(f"try(hl.bind, {lua(keys)}, {action}, {lua(opts)})")
        elif key in ("bind", "submap", "exec", "windowrule", "windowrulev2", "layerrule", "workspace", "plugin", "gesture") or where and where[0].startswith(("device", "plugin", "windowrule", "monitorv2")):
            missed.append(line)
        else:
            path = [p for w in where for p in w.split(":")] + key.split(":")
            nested = gradient(value) or lua(plain(value))
            for name in reversed(path):
                nested = f"{{ [{lua(name)}] = {nested} }}"
            out.append(f"try(hl.config, {nested})")
    if starts:
        out += ['hl.on("hyprland.start", function()'] + starts + ["end)"]
    return "\n".join(out) + "\n", missed


# ---- putting it to use -----------------------------------------------------------------------------

def hooked(text):
    """hyprland.lua with the line that loads the kept parts: after everything but the Settings window's file."""
    if "hypr/previous.lua" in text:
        return text
    lines = text.splitlines()
    at = next((i for i, l in enumerate(lines) if "shell-settings.lua" in l and not l.lstrip().startswith("--")), len(lines))
    while at and lines[at - 1].lstrip().startswith("--"):
        at -= 1
    return "\n".join(lines[:at] + ["-- What you kept of your settings from before (logo > Earlier settings)", LINE] + lines[at:]) + "\n"


def trade(name, on):
    """The settings in use and the other ones change places, so what was edited in either stays."""
    here, other = CONFIG / name, STATE / "previous" / name
    if not other.exists():
        copies = sorted(glob.glob(glob.escape(str(here)) + ".before-*"), reverse=True)
        if not on or not copies:
            return False
        other.parent.mkdir(parents=True, exist_ok=True)
        shutil.copytree(copies[0], other, symlinks=True) if os.path.isdir(copies[0]) else shutil.copy2(copies[0], other)
    spare = other.with_name(name + ".moving")
    if here.exists() or here.is_symlink():
        shutil.move(here, spare)
    shutil.move(other, here)
    if spare.exists() or spare.is_symlink():
        shutil.move(spare, other)
    return True


def hyprctl(*command):
    try:
        return subprocess.run(["hyprctl", *command], capture_output=True, text=True, timeout=10).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return ""


def errors():
    return {l for l in hyprctl("configerrors").splitlines() if l.strip() and l.strip() != "no errors"}


def use(path, keep):
    """Write down which parts of the config at `path` stay; previous.lua reads it."""
    if keep:
        write(CHOICE, "-- Written by previous.py: what stays of the settings from before the shell.\nreturn " + lua({"source": path, "keep": keep}) + "\n")
        if MAIN.exists() and hooked(read(MAIN)) != read(MAIN):
            write(MAIN, hooked(read(MAIN)))
    else:
        CHOICE.unlink(missing_ok=True)


def put(want):
    state, notes, problem = saved(), [], ""
    source = next((s for s in sources() if s["id"] == want.get("source")), None)
    keep = {p: True for p in PARTS if source and p in source["parts"] and want.get("keep", {}).get(p) is True}
    path = source["id"] if source else ""
    if keep and source["conf"]:
        text, missed = translate(Path(path))
        path = str(STATE / "previous" / (hashlib.sha256(path.encode()).hexdigest()[:16] + ".lua"))
        write(path, text)
        notes = missed[:40]
    before = {p: read(p) if p.exists() else None for p in (MAIN, CHOICE)}
    running = bool(os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"))
    old = errors() if running else set()        # before anything is written: Hyprland reloads by itself

    def broken(parts):
        use(path, parts)
        hyprctl("reload")
        time.sleep(0.3)
        return sorted(errors() - old)
    if not running:
        use(path, keep)
    elif new := broken(keep):
        # Usually one part has a line this Hyprland no longer takes: the others can stay without it
        problem = new[0]
        less = next((rest for out in keep if (rest := {p: True for p in keep if p != out}) and not broken(rest)), None)
        if less:
            keep = less
        else:
            # better the way it was than half a desktop
            for file, text in before.items():
                file.unlink(missing_ok=True) if text is None else write(file, text)
            hyprctl("reload")
            keep, source, notes = state.get("keep", {}), {"id": state.get("source", "")}, state.get("notes", [])
    now, app = apps(state), dict(state.get("apps", {}))
    for name, on in want.get("apps", {}).items():
        if name in APPS and isinstance(on, bool) and now.get(name, on) != on and trade(name, on):
            app[name] = on
    write(SAVED, json.dumps({"source": source["id"] if source else "", "keep": keep, "apps": app, "notes": notes}, indent=2) + "\n")
    return {"ok": not problem, "error": problem} | scan()


def translated():
    """The words of i18n, in the language of the shell or else of the system."""
    try:
        chosen = json.loads(read(ROOT / "config.json") or "{}").get("language")
    except (ValueError, AttributeError):
        chosen = ""
    code = chosen or (os.environ.get("LC_ALL") or os.environ.get("LC_MESSAGES") or os.environ.get("LANG") or "")[:2]
    texts = json.loads(read(ROOT / "i18n" / f"{code}.json") or "{}") if re.fullmatch("[a-z]{2}", str(code)) else {}
    return lambda text: texts.get(text, text)


def ask():
    """In the terminal. Enter keeps them."""
    found = scan()
    if not found["sources"] and not found["apps"]:
        return
    say = translated()
    names = {"monitors": "Screens", "input": "Keyboard, mouse", "binds": "Shortcuts", "look": "Look", "animations": "Animations",
             "rules": "Window rules", "env": "Environment", "autostart": "Autostart"}
    print()
    want = {"source": found["source"], "keep": {}, "apps": {a: True for a in found["apps"]}}
    if found["sources"]:
        s = found["sources"][0]
        want["keep"] = found["defaults"][s["id"]]
        print(say("Your earlier Hyprland settings") + f" ({s['name']}, {time.strftime('%d/%m/%Y', time.localtime(s['when']))}): "
              + ", ".join(say(names[p]).lower() for p, on in want["keep"].items() if on))
    if found["apps"]:
        print(say("Also:") + " " + ", ".join(found["apps"]))
    try:
        with open("/dev/tty") as terminal:
            print(say("Keep them? You can change this later from the logo. [Enter/n]") + " ", end="", flush=True)
            answer = terminal.readline().strip().lower()
    except OSError:
        return                      # nobody there: the shell asks once it is up
    if answer.startswith("n"):
        want["keep"], want["apps"] = {}, {}
    done = put(want)
    print(done["error"] or (say("Kept") if want["keep"] or want["apps"] else say("Not used. The files are still there")))


if __name__ == "__main__":
    what = sys.argv[1] if len(sys.argv) == 2 else ""
    if what == "scan":
        print(json.dumps(scan()))
    elif what == "set":
        print(json.dumps(put(json.load(sys.stdin))))
    elif what == "ask":
        ask()
    else:
        sys.exit(__doc__)
