#!/usr/bin/env python3
"""Stands in for setup.py in tools/try-setup: a computer with nothing set up yet, where whatever
reaches beyond the home folder is only played. The rest is setup_real.py's own work."""
import json
import os
import shutil
import sys
import time

import setup_real as real

NOTES = os.path.join(real.HOME, "played.json")       # what was "installed" so far
REAL_HOME = os.environ["TRY_REAL_HOME"]
say = real.say
real_groups, real_apps, real_apply, real_canvas = real.groups, real.installed_apps, real.apply, real.canvas_info


def played():
    return real.load_json(NOTES).get("got", [])


def got(*names):
    real.write(NOTES, json.dumps({"got": played() + list(names)}))


def installed_apps():
    if os.environ.get("TRY_REAL_APPS") or not shutil.which("foot"):
        found = real_apps()
    else:
        found = {"terminal": [["foot", "Foot"]], "browser": [], "files": []}
    names = dict(real.TERMINALS + real.BROWSERS + real.FILES)
    for kind, offers in real.packages().get("apps", {}).items():
        have = [c for c, _ in found[kind]]
        found[kind] += [[c, names.get(c, c)] for p, c, _ in offers if p in played() and c not in have]
    return found


def install(wanted, accepted=(), uses=(), lean=False):
    say("install", "busy", "Waiting for your password")
    time.sleep(1)
    say("install", "busy", "Looking up packages")
    time.sleep(1)
    for n, package in enumerate(wanted, 1):
        say("install", "busy", f"{package.split('/')[-1]}, {n} of {len(wanted)}")
        time.sleep(1.5)
    got(*wanted)
    return ""


def fetch_canvas():
    say("canvas", "busy", "Downloading")
    time.sleep(1.2)
    for n in range(1, 6):
        say("canvas", "busy", f"Building, {n} of 5")
        time.sleep(0.6)
    source = os.path.join(REAL_HOME, ".local/share/infinite-canvas")
    if not os.path.isdir(source):
        return "This test needs a canvas that is installed here"
    shutil.copytree(source, real.CANVAS, dirs_exist_ok=True)      # for its options; it is never switched on
    return ""


def canvas_info():
    return {**real_canvas(), "missing": [], "fixable": True, "why": "", "input": "input" in played()}


def fetch_yin():
    for note in ("Downloading", "Patching", "Building"):
        say("yin", "busy", note)
        time.sleep(1.2)
    got("yin")
    return ""


def yin_info():
    return {"installed": "yin" in played(), "missing": [], "url": real.YIN_URL, "author": real.YIN_URL.split("/")[-2], "fixable": True, "why": ""}


def apply(plan):
    relogin = False
    wanted = plan.pop("permissions", None) or []
    if wanted:
        say("permissions", "busy")
        time.sleep(1.2)
        say("permissions", "done")
        relogin = "input" in wanted
        got(*wanted)
    canvas = plan.get("setup", {}).get("canvas", {})
    if canvas.get("enabled"):
        say("canvas", "busy")
        problem = "" if real.canvas_ready() else fetch_canvas()
        time.sleep(0.6)
        say("canvas", "fail" if problem else "done", problem)
        canvas["enabled"] = False
    if plan.get("shell", {}).get("wallpaper") == "yin":
        plan["shell"]["wallpaper"] = "shell"
    if os.environ.get("TRY_FAIL"):
        say("settings", "busy")
        time.sleep(1)
        say("settings", "fail", "Only a test")
        say("end", "fail")
        return
    real.say = lambda step, state, note="": say(step, state, "relogin" if step == "end" and state == "done" and relogin else note)
    real_apply(plan)


real.installed_apps, real.install, real.fetch_canvas, real.canvas_info = installed_apps, install, fetch_canvas, canvas_info
real.fetch_yin, real.yin_info, real.apply = fetch_yin, yin_info, apply
real.external_brightness = lambda: "brightness" not in played()
real.autologin = lambda: {"on": "autologin" in played(), "can": True}
real.groups = lambda session: real_groups(session) - (set() if "input" in played() else {"input"})

if __name__ == "__main__":
    try:
        real.main()
    except real.Trouble as e:
        sys.exit(str(e))
