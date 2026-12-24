#!/usr/bin/env python3
"""System facts for the bar's "About this System" page (SystemInfo.qml), as JSON.

Everything is read without root; a fact that can't be found is left out
rather than guessed, so the page just skips that row.
"""
import glob
import json
import os
import platform
import pwd
import re
import shutil
import subprocess


def read(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read().strip()
    except OSError:
        return ""


def run(*cmd, timeout=3):
    if not shutil.which(cmd[0]):
        return ""
    try:
        out = subprocess.run(cmd, capture_output=True, text=True, errors="replace", timeout=timeout)
        return out.stdout.strip() if out.returncode == 0 else ""
    except (OSError, subprocess.SubprocessError):
        return ""


def os_release():
    info = {}
    for line in read("/etc/os-release").splitlines():
        key, sep, value = line.partition("=")
        if sep:
            info[key.strip()] = value.strip().strip("'\"")
    return info


def gib(n_bytes):
    return f"{n_bytes / 1024 ** 3:.1f} GiB"


def profile():
    target = os.path.realpath("/etc/portage/make.profile")
    m = re.search(r"/profiles/(.+)$", target)
    if not m:       # Exherbo's
        m = re.search(r"^\s*profiles\s*=\s*\S*/profiles/(\S+)", read("/etc/paludis/repositories/arbor.conf"), re.M)
    return m.group(1) if m else ""


def packages():
    """Installed packages per package manager, e.g. "1204 (pacman)"."""
    counts = {
        "emerge": len([p for p in glob.glob("/var/db/pkg/*/*") if not os.path.basename(p).startswith("-MERGING-")]),
        "cave": len(glob.glob("/var/db/paludis/repositories/installed/data/*/*")),
        "pacman": len(glob.glob("/var/lib/pacman/local/*/")),
        "dpkg": len(re.findall(r"^Status: install ok installed$", read("/var/lib/dpkg/status"), re.M)),
        "xbps": len(run("xbps-query", "-l").splitlines()),
        "apk": len(re.findall(r"^P:", read("/lib/apk/db/installed"), re.M)),
    }
    # Other distros can have rpm installed as a tool, with an empty database.
    if not any(counts.values()):
        counts["rpm"] = len(run("rpm", "-qa", timeout=8).splitlines())
    return ", ".join(f"{n} ({name})" for name, n in counts.items() if n)


def qt_version():
    for lib in ["/usr/lib64/libQt6Core.so.6", "/usr/lib/libQt6Core.so.6", *glob.glob("/usr/lib/*/libQt6Core.so.6"),
                "/usr/host/lib/libQt6Core.so.6"]:
        m = re.search(r"\.so\.(\d+\.\d+\.\d+)$", os.path.realpath(lib))
        if m:
            return m.group(1)
    return run("qmake6", "-query", "QT_VERSION")


def hyprland_version():
    try:
        return json.loads(run("hyprctl", "version", "-j")).get("version", "")
    except ValueError:
        return ""


def quickshell_version():
    m = re.search(r"Quickshell\s+(\S+)", run("qs", "--version"))
    return m.group(1) if m else ""


def init_system():
    """What runs as PID 1, not what happens to be installed."""
    if os.path.isdir("/run/systemd/system"):
        m = re.match(r"systemd (\d+)", run("systemctl", "--version"))
        return "systemd" + (" " + m.group(1) if m else "")
    comm = read("/proc/1/comm")
    if comm == "dinit":
        m = re.search(r"(\d+(?:\.\d+)+)", run("dinit", "--version"))
        return "dinit" + (" " + m.group(1) if m else "")
    if comm.startswith("runit"):
        return "runit"
    if comm.startswith("s6"):
        return "s6"
    # OpenRC usually sits on top of sysvinit
    if os.path.isdir("/run/openrc"):
        m = re.search(r"\)\s*(\d[\w.]*)", run("openrc", "--version"))
        return "OpenRC" + (" " + m.group(1) if m else "")
    return comm


def cpu():
    models = re.findall(r"^model name\s*:\s*(.+)$", read("/proc/cpuinfo"), re.M)
    if not models:
        return ""
    name = re.sub(r"\s+", " ", models[0]).strip()
    return f"{len(models)} × {name}"


def memory():
    m = re.search(r"^MemTotal:\s+(\d+) kB", read("/proc/meminfo"), re.M)
    return gib(int(m.group(1)) * 1024) + " of RAM" if m else ""


def gpus():
    """One line per GPU; NVIDIA cards get their name and VRAM from nvidia-smi."""
    out = []
    nvidia = run("nvidia-smi", "--query-gpu=name,memory.total", "--format=csv,noheader,nounits")
    for line in nvidia.splitlines():
        name, _, mem = (s.strip() for s in line.partition(","))
        try:
            out.append(f"{name} ({gib(int(mem) * 1024 ** 2)})")
        except ValueError:
            out.append(name)
    for line in run("lspci", "-mm").splitlines():
        fields = re.findall(r'"([^"]*)"', line)
        if len(fields) < 3 or not re.search(r"VGA|3D|Display", fields[0]):
            continue
        vendor, device = fields[1], fields[2]
        if "NVIDIA" in vendor and nvidia:
            continue
        # "Granite Ridge [Radeon Graphics]" -> "AMD Radeon Graphics (Granite Ridge)"
        m = re.match(r"(.*?)\s*\[(.+)\]$", device)
        short = {"Advanced Micro Devices, Inc. [AMD/ATI]": "AMD", "NVIDIA Corporation": "NVIDIA",
                 "Intel Corporation": "Intel"}.get(vendor, vendor)
        if m:
            name = m.group(2) if m.group(2).startswith(short) else f"{short} {m.group(2)}"
            out.append(f"{name} ({m.group(1)})" if m.group(1) else name)
        else:
            out.append(f"{short} {device}")
    return out


def board():
    dmi = "/sys/class/dmi/id/"
    vendor = read(dmi + "sys_vendor") or read(dmi + "board_vendor")
    product = read(dmi + "product_name")
    # Desktop boards often leave the product as a placeholder; the board name is the real one.
    if not product or re.search(r"system product name|to be filled|default string|not specified", product, re.I):
        product = read(dmi + "board_name")
    return vendor, product


def uptime():
    try:
        seconds = int(float(read("/proc/uptime").split()[0]))
    except (IndexError, ValueError):
        return ""
    days, rest = divmod(seconds, 86400)
    hours, rest = divmod(rest, 3600)
    minutes = rest // 60
    parts = [f"{days}d"] if days else []
    if days or hours:
        parts.append(f"{hours}h")
    parts.append(f"{minutes}m")
    return " ".join(parts)


def main():
    rel = os_release()
    vendor, product = board()
    try:
        user = pwd.getpwuid(os.getuid())
        login = user.pw_name
    except KeyError:
        login = os.environ.get("USER", "")
    kernel = platform.release()
    bits = "64-bit" if platform.architecture()[0] == "64bit" else platform.architecture()[0]
    hypr = hyprland_version()
    qs = quickshell_version()
    qt = qt_version()

    software = [
        ["Profile", profile()],
        ["Kernel Version", f"{kernel} ({bits})" if kernel else ""],
        ["Init System", init_system()],
        ["Compositor", f"Hyprland {hypr}" if hypr else ""],
        ["Desktop Shell", f"Quickshell {qs}" if qs else ""],
        ["Qt Version", qt],
        ["Graphics Platform", "Wayland" if os.environ.get("WAYLAND_DISPLAY") else "X11"],
        ["Packages", packages()],
    ]
    hardware = [["Processors", cpu()], ["Memory", memory()]]
    cards = gpus()
    for i, card in enumerate(cards):
        label = "Graphics Processor" if len(cards) == 1 else f"Graphics Processor {i + 1}"
        hardware.append([label, card])
    hardware += [["Manufacturer", vendor], ["Product Name", product]]
    system = [
        ["Hostname", platform.node()],
        ["User", login],
        ["Uptime", uptime()],
    ]

    print(json.dumps({
        "name": rel.get("PRETTY_NAME") or rel.get("NAME") or platform.system(),
        "version": rel.get("VERSION_ID") or rel.get("VERSION", ""),
        "url": rel.get("HOME_URL", ""),
        "id": rel.get("ID", ""),
        "sections": [
            {"title": "Software", "rows": [r for r in software if r[1]]},
            {"title": "Hardware", "rows": [r for r in hardware if r[1]]},
            {"title": "System", "rows": [r for r in system if r[1]]},
        ],
    }))


if __name__ == "__main__":
    main()
