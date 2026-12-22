#!/usr/bin/env python3
"""Screen brightness for the bar: laptop panels through sysfs, monitors over DDC/CI.

Runs for as long as the shell does. Reads commands on stdin:
    set N      every screen to N percent (screens keep their difference to the first)
    refresh    read the levels again; monitors don't tell when their own menu changes them
and prints one JSON object per line:
    {"displays": 2, "level": 66, "blocked": false}    found screens, at start and after a hotplug
    {"level": 40, "key": true}                        changed by something else; key: a firmware hotkey

Needs no other program. Only the graphics card's own I2C buses are ever touched,
and on those only the monitor's address. Monitors need the access described in
udev/70-gentoolarp-shell-brightness.rules; laptop panels work without it.
"""
import fcntl
import glob
import json
import os
import selectors
import socket
import subprocess
import sys
import threading
import time

SYSFS = os.environ.get("SHELL_SYSFS", "/sys")
I2C_SLAVE = 0x0703
DDC_ADDRESS = 0x37
LUMINANCE = 0x10
out_lock = threading.Lock()


def say(**message):
    with out_lock:
        print(json.dumps(message), flush=True)


def read(*path):
    try:
        with open(os.path.join(*path)) as f:
            return f.read().strip()
    except OSError:
        return ""


class Backlight:
    """A laptop panel. Falls back to logind when the file isn't ours to write."""

    pause = 0.0
    lowest = 1          # many panels go fully dark at 0

    def __init__(self, path):
        self.path = path
        self.name = os.path.basename(path)
        self.top = int(read(path, "max_brightness") or 0)
        if self.top <= 0:
            raise OSError("no range")
        self.raw = int(read(path, "brightness"))

    def get(self):
        self.raw = int(read(self.path, "brightness"))
        return round(self.raw * 100 / self.top)

    def moved(self):
        """True when the level is no longer the one we set."""
        value = read(self.path, "brightness")
        return value != "" and int(value) != self.raw

    def put(self, percent):
        self.raw = max(1, round(percent * self.top / 100))
        try:
            with open(os.path.join(self.path, "brightness"), "w") as f:
                f.write(str(self.raw))
        except PermissionError:
            subprocess.run(
                ["dbus-send", "--system", "--print-reply", "--dest=org.freedesktop.login1",
                 "/org/freedesktop/login1/session/auto", "org.freedesktop.login1.Session.SetBrightness",
                 "string:backlight", "string:" + self.name, "uint32:%d" % self.raw],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=2, check=True)


class Monitor:
    """An external monitor, spoken to over DDC/CI."""

    pause = 0.06        # the standard asks for 50 ms between messages
    lowest = 0

    def __init__(self, node):
        self.node = node
        self.top = 100

    def talk(self, message, answer=0):
        packet = [0x51, 0x80 | len(message)] + message
        check = DDC_ADDRESS << 1
        for byte in packet:
            check ^= byte
        for attempt in range(3):
            try:
                fd = os.open(self.node, os.O_RDWR | os.O_CLOEXEC)
                try:
                    fcntl.ioctl(fd, I2C_SLAVE, DDC_ADDRESS)
                    os.write(fd, bytes(packet + [check]))
                    if not answer:
                        return b""
                    time.sleep(0.05)
                    reply = os.read(fd, answer)
                finally:
                    os.close(fd)
                verify = 0x50
                for byte in reply:
                    verify ^= byte
                if verify == 0:
                    return reply
            except PermissionError:
                raise
            except OSError:
                if attempt == 2:
                    raise
            time.sleep(self.pause)
        raise OSError("garbled answer")

    def get(self):
        r = self.talk([0x01, LUMINANCE], 11)
        if r[2] != 0x02 or r[3] != 0 or r[4] != LUMINANCE:
            raise OSError("no brightness control")
        self.top = (r[6] << 8 | r[7]) or 100
        return round((r[8] << 8 | r[9]) * 100 / self.top)

    def moved(self):
        return False

    def put(self, percent):
        raw = round(percent * self.top / 100)
        self.talk([0x03, LUMINANCE, raw >> 8, raw & 0xFF])


class Worker(threading.Thread):
    """Owns one screen. Only the newest wish counts, so fast scrolling never queues up."""

    def __init__(self, screen, level, on_read):
        super().__init__(daemon=True)
        self.screen, self.level, self.on_read = screen, level, on_read
        self.offset = 0
        self.wish = None
        self.look = False
        self.stop = False
        self.wake = threading.Condition()
        self.start()

    def ask(self, wish=None, look=False, stop=False):
        with self.wake:
            if wish is not None:
                self.wish = wish
            self.look = self.look or look
            self.stop = self.stop or stop
            self.wake.notify()

    def run(self):
        while True:
            with self.wake:
                while self.wish is None and not self.look and not self.stop:
                    self.wake.wait()
                if self.stop:
                    return
                wish, self.wish = self.wish, None
                look, self.look = self.look and wish is None, False
            try:
                if wish is not None:
                    self.level = max(self.screen.lowest, min(100, wish))
                    self.screen.put(self.level)
                elif look:
                    self.level = self.screen.get()
                    self.on_read(self)
            except (OSError, ValueError, subprocess.SubprocessError):
                pass        # asleep or unplugged; the next hotplug sorts it out
            time.sleep(self.screen.pause)


def panels():
    """Laptop backlights, best first. Several drivers can offer the same panel."""
    def rank(path):
        kinds = ("firmware", "platform", "raw")
        kind = read(path, "type")
        # a hybrid laptop's second card also has one, for a panel it isn't driving
        idle = read(path, "device", "enabled") == "disabled"
        return idle, kinds.index(kind) if kind in kinds else 3, path
    return sorted(glob.glob(SYSFS + "/class/backlight/*"), key=rank)


def graphics_buses():
    for path in sorted(glob.glob(SYSFS + "/class/i2c-dev/i2c-*"), key=lambda p: int(p.rsplit("-", 1)[1])):
        parent = os.path.realpath(path)
        while len(parent) > 1:
            kind = read(parent, "class")
            if kind.startswith("0x"):
                if kind.startswith("0x03"):
                    yield "/dev/" + os.path.basename(path)
                break
            parent = os.path.dirname(parent)


def find():
    screens, found, refused = [], {}, []
    lights = panels()
    for path in lights:
        try:
            light = Backlight(path)
            screens.append((light, light.get()))
            break
        except (OSError, ValueError):
            continue

    def probe(node):
        monitor = Monitor(node)
        try:
            found[node] = (monitor, monitor.get())
        except PermissionError:
            refused.append(node)
        except OSError:
            pass

    # the ddcci kernel driver already shows monitors as backlights
    if not any(os.path.basename(p).startswith("ddcci") for p in lights):
        nodes = list(graphics_buses())
        probes = [threading.Thread(target=probe, args=(n,)) for n in nodes]
        for p in probes:
            p.start()
        for p in probes:
            p.join()
        screens += [found[n] for n in nodes if n in found]
    return screens, bool(refused) and not screens


class Service:
    def __init__(self):
        self.workers = []
        self.scan()

    def scan(self):
        for w in self.workers:
            w.ask(stop=True)
        screens, blocked = find()
        self.workers = [Worker(s, level, self.was_read) for s, level in screens]
        for w in self.workers:
            w.offset = w.level - self.workers[0].level
        say(displays=len(screens), level=self.workers[0].level if self.workers else 0, blocked=blocked)

    def was_read(self, worker):
        if not self.workers:
            return
        first = self.workers[0]
        if worker is first:
            say(level=first.level, key=False)
        else:
            worker.offset = worker.level - first.level

    def set(self, percent):
        for w in self.workers:
            w.ask(wish=percent + w.offset)

    def light_changed(self, key):
        for w in self.workers:
            if w.screen.moved():
                w.level = w.screen.get()
                if w is self.workers[0]:
                    say(level=w.level, key=key)


def main():
    service = Service()
    if "--once" in sys.argv:
        return
    events = selectors.DefaultSelector()
    events.register(0, selectors.EVENT_READ, "commands")
    try:
        # the kernel's own announcements: backlight changes and monitors coming and going
        news = socket.socket(socket.AF_NETLINK, socket.SOCK_DGRAM, 15)
        news.bind((0, 1))
        events.register(news, selectors.EVENT_READ, "news")
    except OSError:
        news = None
    pending, rescan = b"", None
    while True:
        wait = None if rescan is None else max(0, rescan - time.monotonic())
        for key, _ in events.select(wait):
            if key.data == "commands":
                data = os.read(0, 4096)
                if not data:
                    return
                *lines, pending = (pending + data).split(b"\n")
                for line in lines:
                    words = line.decode(errors="replace").split()
                    if len(words) == 2 and words[0] == "set" and words[1].isdigit():
                        service.set(int(words[1]))
                    elif words == ["refresh"]:
                        for w in service.workers:
                            w.ask(look=True)
            else:
                try:
                    fields = news.recv(16384).split(b"\0")
                except OSError:
                    continue
                changed = b"ACTION=change" in fields
                if b"SUBSYSTEM=backlight" in fields and changed:
                    service.light_changed(b"SOURCE=hotkey" in fields)
                elif (b"SUBSYSTEM=drm" in fields and b"HOTPLUG=1" in fields) or \
                        ((b"SUBSYSTEM=backlight" in fields or b"SUBSYSTEM=i2c-dev" in fields) and not changed):
                    rescan = time.monotonic() + 2.5     # a monitor needs a moment to answer
        if rescan is not None and time.monotonic() >= rescan:
            rescan = None
            service.scan()


if __name__ == "__main__":
    try:
        main()
    except (KeyboardInterrupt, BrokenPipeError):
        pass
