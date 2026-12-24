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

It never exits, so it stays small: only light modules (json, glob, subprocess and
socket bring megabytes along), and the bar starts it with -I -S.
"""
import _socket
import fcntl
import os
import select
import sys
import threading
import time

SYSFS = os.environ.get("SHELL_SYSFS", "/sys")
I2C_SLAVE = 0x0703
DDC_ADDRESS = 0x37
LUMINANCE = 0x10
out_lock = threading.Lock()


def say(**message):
    # only numbers and true/false in here
    line = ", ".join('"%s": %s' % (k, str(v).lower()) for k, v in message.items())
    with out_lock:
        print("{" + line + "}", flush=True)


def read(*path):
    try:
        with open(os.path.join(*path)) as f:
            return f.read().strip()
    except OSError:
        return ""


def entries(*path):
    """Full paths of what a directory holds."""
    folder = os.path.join(*path)
    try:
        return [os.path.join(folder, name) for name in os.listdir(folder)]
    except OSError:
        return []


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
        self.raw = self.next = int(read(path, "brightness"))

    def get(self):
        self.raw = int(read(self.path, "brightness"))
        return round(self.raw * 100 / self.top)

    def moved(self):
        """True when the level is no longer the one we set."""
        value = read(self.path, "brightness")
        return value != "" and int(value) not in (self.raw, self.next)

    def put(self, percent):
        # the kernel tells of a change before the write returns, and maybe of an older one still
        self.next = raw = max(1, round(percent * self.top / 100))
        try:
            with open(os.path.join(self.path, "brightness"), "w") as f:
                f.write(str(raw))
        except PermissionError:
            import subprocess
            try:
                subprocess.run(
                    ["dbus-send", "--system", "--print-reply", "--dest=org.freedesktop.login1",
                     "/org/freedesktop/login1/session/auto", "org.freedesktop.login1.Session.SetBrightness",
                     "string:backlight", "string:" + self.name, "uint32:%d" % raw],
                    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=2, check=True)
            except subprocess.SubprocessError as error:
                raise OSError(str(error))
        self.raw = raw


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
        return min(100, round((r[8] << 8 | r[9]) * 100 / self.top))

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
                if self.stop and self.wish is None:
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
            except (OSError, ValueError):
                pass        # asleep or unplugged; the next hotplug sorts it out
            time.sleep(self.screen.pause)


def ddcci(path):
    """The ddcci kernel driver shows external monitors as backlights too."""
    return os.path.basename(path).startswith("ddcci")


def panels():
    """Laptop backlights, best first. Several drivers can offer the same panel."""
    def rank(path):
        kinds = ("firmware", "platform", "raw")
        kind = read(path, "type")
        # a hybrid laptop's second card also has one, for a panel it isn't driving
        idle = read(path, "device", "enabled") == "disabled"
        return ddcci(path), idle, kinds.index(kind) if kind in kinds else 3, path
    return sorted(entries(SYSFS, "class/backlight"), key=rank)


def graphics_buses():
    nodes = [p for p in entries(SYSFS, "class/i2c-dev") if os.path.basename(p).startswith("i2c-")]
    for path in sorted(nodes, key=lambda p: int(p.rsplit("-", 1)[1])):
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
        if screens and not ddcci(path):
            continue        # the same panel again
        try:
            light = Backlight(path)
            screens.append((light, light.get()))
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

    if not any(ddcci(p) for p in lights):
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
        self.most = 0
        self.scan()

    def scan(self):
        for w in self.workers:
            w.ask(stop=True)
        for w in self.workers:
            w.join(3)       # two at once on one cable garble each other
        screens, blocked = find()
        self.workers = [Worker(s, level, self.was_read) for s, level in screens]
        for w in self.workers:
            w.offset = w.level - self.workers[0].level
        say(displays=len(screens), level=self.workers[0].level if self.workers else 0, blocked=blocked)

    def missing(self):
        """True, once, when a screen that was here did not answer: it may still be waking up."""
        fewer = len(self.workers) < self.most
        self.most = len(self.workers)
        return fewer

    def was_read(self, worker):
        if not self.workers:
            return
        first = self.workers[0]
        if worker is first:
            say(level=first.level, key=False)
            for w in self.workers[1:]:
                self.fit(w)
        else:
            self.fit(worker)

    def fit(self, worker):
        """A new difference, unless it only looks different for having hit an end of the range."""
        first = self.workers[0]
        expected = max(worker.screen.lowest, min(100, first.level + worker.offset))
        if abs(worker.level - expected) > 1:
            worker.offset = worker.level - first.level

    def set(self, percent):
        for w in self.workers:
            w.ask(wish=percent + w.offset)

    def light_changed(self, key):
        for w in self.workers:
            try:
                if not w.screen.moved():
                    continue
                w.level = w.screen.get()
            except (OSError, ValueError):
                continue        # just went away
            if w is self.workers[0]:
                say(level=w.level, key=key)


def main():
    service = Service()
    service.missing()
    if "--once" in sys.argv:
        return
    events = select.poll()
    events.register(0, select.POLLIN)
    try:
        # the kernel's own announcements: backlight changes and monitors coming and going
        news = _socket.socket(_socket.AF_NETLINK, _socket.SOCK_DGRAM | _socket.SOCK_CLOEXEC, 15)
        news.bind((0, 1))
        events.register(news.fileno(), select.POLLIN)
    except OSError:
        news = None
    pending, rescan = b"", None
    while True:
        wait = None if rescan is None else max(0, rescan - time.monotonic()) * 1000
        for fd, _ in events.poll(wait):
            if fd == 0:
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
            if service.missing():
                rescan = time.monotonic() + 10


if __name__ == "__main__":
    try:
        main()
    except (KeyboardInterrupt, BrokenPipeError):
        pass
