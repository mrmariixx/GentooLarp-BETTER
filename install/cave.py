#!/usr/bin/env python3
"""Installs packages on Exherbo without anyone at the keyboard. Run as root:

    cave.py [--plan] [--lean] [--jobs=N] [--now=OPTIONS] [--with=PACKAGE=OPTION]... PACKAGE...

`cave resolve` says what it still needs: a repository that isn't set up, an option that has to be
on, a permission to go back a version. This does the harmless ones and asks again until it is happy:

  - official repositories are added (never the unofficial ones, except those in REPOSITORIES)
  - options go to /etc/paludis/options.conf.d/gentoolarp-shell.conf, nowhere else
  - only Python modules may go back a version, for others that don't take the newest yet

--lean leaves out what packages only recommend. --with switches an option on for good, --now is for
options that only count this time, to get around packages that need each other. Without --jobs it is as many as fit in memory.
Archives that arrive in another format than they are named after are packed again, see REPACK.
Anything else is printed and left to you. Everything cave says ends up in LOG.
"""
import glob
import os
import re
import signal
import subprocess
import sys
import time

OPTIONS = "/etc/paludis/options.conf.d/gentoolarp-shell.conf"
TEMPORARY = "/etc/paludis/options.conf.d/zz-gentoolarp-install.conf"
HOOK = "/etc/paludis/hooks/fetch_post/gentoolarp-shell.bash"
# Since December 2026 freedesktop.org's GitLab sends gzip for every .tar.bz2 it is asked for, and then
# Wayland, PipeWire and many more don't unpack. Packs those again as what they are called.
# Now and then it also adds the commit to the name of the folder inside, which xkeyboard-config can't take.
REPACK = r"""
for f in /var/cache/paludis/distfiles/*.tar.bz2; do
    [[ -f ${f} && $(od -An -tx1 -N2 "${f}" | tr -d ' ') == 1f8b ]] || continue
    if (set -o pipefail; gzip -dc <"${f}" | bzip2 >"${f}.repack"); then
        chown --reference="${f}" "${f}.repack"
        chmod --reference="${f}" "${f}.repack"
        mv "${f}.repack" "${f}"
    else
        rm -f "${f}.repack"
    fi
done
for f in /var/cache/paludis/distfiles/xkeyboard-config-*.tar.bz2; do
    [[ -f ${f} ]] || continue
    top=$(tar tjf "${f}" 2>/dev/null | head -n 1)
    top=${top%%/*}
    [[ ${top} =~ ^(.*[0-9])-[0-9a-f]{40}$ ]] || continue
    name=${BASH_REMATCH[1]}
    dir=$(mktemp -d) || continue
    if tar xjf "${f}" -C "${dir}" --no-same-owner && mv "${dir}/${top}" "${dir}/${name}" &&
        tar cjf "${f}.repack" -C "${dir}" --owner=0 --group=0 "${name}"; then
        chown --reference="${f}" "${f}.repack"
        chmod --reference="${f}" "${f}.repack"
        mv "${f}.repack" "${f}"
    else
        rm -f "${f}.repack"
    fi
    rm -rf "${dir}"
done
true
"""
LOG = "/var/log/gentoolarp-shell-install.log"
REPOSITORIES = {"mixi"}         # belongs to an Exherbo developer: foot and wl-clipboard
OFFICIAL = "/var/db/paludis/repositories/unavailable"
INSTALLED = "/var/db/paludis/repositories/installed/data"
KIND = re.compile(r"^([a-z<>()!~-]+)\s+([a-z0-9-]+/[\w+.-]+)(?::\S+?)?::(\S+)")
TTY = sys.stdout.isatty()


def read(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read()
    except OSError:
        return ""


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path + ".new", "w", encoding="utf-8") as f:
        f.write(text)
    os.chmod(path + ".new", 0o644)      # Paludis reads it as another user
    os.replace(path + ".new", path)


def installed(package):
    return bool(glob.glob(os.path.join(INSTALLED, package.replace("/", "---"), "*")))


def cave(*args):
    done = subprocess.run(["cave", "--colour", "no", *args], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, text=True, errors="replace")
    with open(LOG, "a", encoding="utf-8") as f:
        f.write(f"\n$ cave {' '.join(args)}\n{done.stdout}")
    return done.returncode, done.stdout


def remember(package, words):
    """Add options for a package, one line each, in place of what this file said before."""
    lines = read(OPTIONS).splitlines()
    for word in words:
        group, flag = word.rpartition(" ")[::2]
        opposite = flag[1:] if flag.startswith("-") else "-" + flag
        both = {" ".join(filter(None, (package, group, f))) for f in (flag, opposite)}
        lines = [line for line in lines if line not in both] + [" ".join(filter(None, (package, group, flag)))]
    write(OPTIONS, "\n".join(lines) + "\n")


def changes(text):
    """{package: ["wayland", "PROVIDERS: elogind"]} from what cave says has to change."""
    out, package = {}, ""
    for line in text.splitlines():
        found = KIND.match(line)
        if found:
            package = found[2]
        found = re.search(r"You need to change: (.*?)(?: No changes needed:.*)?$", line)
        if not found or not package:
            continue
        prefix, before = "", ""
        for word in found[1].split():
            if word.endswith(":"):
                prefix = word + " "
            elif before == "->":
                word = prefix + word.strip("()")
                if word not in out.setdefault(package, []):
                    out[package].append(word)
            before = word
    return out


def missing_repositories(text):
    wanted = set(re.findall(r"::unavailable(?:-unofficial)? \(in ::([\w-]+)\)", errors(text)))
    return {r for r in wanted if (r in REPOSITORIES or os.path.exists(f"{OFFICIAL}/{r}.repository"))
            and not os.path.exists(f"/etc/paludis/repositories/{r}.conf")}


def errors(text):
    found = re.search(r"I encountered the following errors.*?(?=\nI encountered the following ignorable|\nI cannot proceed|\nThese are the actions|\Z)", text, re.S)
    return found[0] if found else ""


def refusals(text):
    """What cave won't do without being allowed to: [(package, reason)]."""
    out, package = [], ""
    for line in text[text.find("I cannot proceed"):].splitlines() if "I cannot proceed" in text else []:
        found = KIND.match(line)
        if found:
            package = found[2]
        found = re.search(r"Cannot proceed without: (.*)", line)
        if found:
            out.append((package, found[1]))
    return out


def add_repositories(names):
    names = sorted(n for n in names if not os.path.exists(f"/etc/paludis/repositories/{n}.conf"))
    if not names:
        return
    print("Adding Exherbo's repositories: " + ", ".join(names), flush=True)
    code, text = cave("resolve", "-x", "-1", *("repository/" + n for n in names))
    if code:
        stop("Couldn't add them", text)


def stop(why, text=""):
    lines = [l for l in text.splitlines() if l.strip() and not re.match(r"cave@|\s+\.\.\. ", l)]
    print("\n".join(lines[-40:]))
    print(f"\n{why}. All of it is in {LOG}", file=sys.stderr)
    sys.exit(1)


def resolve(packages, lean):
    """Ask until cave has nothing against it; returns the arguments that did it."""
    allowed, before = [], None
    for _ in range(25):
        args = ["resolve", "--suggestions", "ignore", "--recommendations", "ignore" if lean else "take", "--keep-targets", "if-same", *(word for pair in allowed for word in pair), *packages]
        code, text = cave(*args)
        repositories, flags, refused = missing_repositories(text), changes(text), refusals(text)
        if not code and not repositories and not flags and not refused and not errors(text):
            return args, text
        state = (sorted(repositories), str(flags), list(allowed))
        if state == before:
            break
        before = state
        if repositories:
            add_repositories(repositories)
            continue
        for package, words in flags.items():
            print(f"  {package}: {', '.join(words)}", flush=True)
            remember(package, words)
        for package, reason in refused:
            for permit in re.findall(r"--permit-(?:downgrade|old-version)", reason):
                if package.startswith("dev-python/") and (permit, package) not in allowed:
                    allowed.append((permit, package))
    stop("Paludis can't work this out by itself", (errors(text) + "\n" + text[text.find("I cannot proceed"):]) if "I cannot proceed" in text else errors(text) or text)


def wrong(line):
    return re.search(r"\berror: |\*\*\* |undefined reference|not found|No such file|^ERROR", line) and not re.search(r"warning: |cave@|WARNING", line)


def execute(args):
    """The long part. One line per package; the rest goes to the log."""
    child = subprocess.Popen(["cave", "--colour", "no", *args[:1], "-x", "--continue-on-failure", "if-independent", *args[1:]], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                             stderr=subprocess.STDOUT, text=True, errors="replace")
    tail, failed, started = [], [], time.time()
    with open(LOG, "a", encoding="utf-8") as log:
        for line in child.stdout:
            log.write(line)
            tail = (tail + [line.rstrip()])[-60:]
            found = re.search(r"\* (?:Install|Fetch) failed for '([^':]+)", line)
            if found:       # what went wrong stands around this line
                failed.append((found[1], [l for l in tail[:-1] if wrong(l)][-3:]))
            elif failed and len(failed[-1][1]) < 8 and wrong(line):
                failed[-1][1].append(line.rstrip())
            step = re.match(r"(?:.*\])?(\d+) of (\d+)(?:, \d+ failed)?: Starting install (?:to \S+ )?for =?([a-z0-9-]+/[\w+.-]+?)-\d", line)
            if step:
                log.flush()
                minutes = int((time.time() - started) / 60)
                # the wizard reads these too, see install() in setup.py
                print(f"{chr(13) + chr(27) + '[K' if TTY else ''}>>> Installing ({step[1]} of {step[2]}) {step[3]}" + (f"  {minutes} min" if TTY and minutes else ""),
                      end="" if TTY else "\n", flush=True)
    code = child.wait()
    if TTY:
        print()
    if code:
        for package, why in failed:
            print(f"\n{package}:\n  " + "\n  ".join(line[:300] for line in why))
        names = ", ".join(dict.fromkeys(package for package, _ in failed))
        stop(f"Didn't install: {names}. Run this again to carry on from there" if names else "A package didn't install. Run this again to carry on from there",
             "" if names else "\n".join(tail))


def fitting_jobs():
    """As many as there is memory for, 2 GB each: with one per core, Firefox runs a laptop out of it."""
    found = re.search(r"^MemTotal:\s+(\d+)", read("/proc/meminfo"), re.M)
    cores = len(os.sched_getaffinity(0))
    return max(1, min(cores, round(int(found[1]) / 2 ** 21))) if found else cores


def main():
    options = [a for a in sys.argv[1:] if a.startswith("--")]
    packages = [a for a in sys.argv[1:] if not a.startswith("--")]
    if not packages:
        sys.exit(__doc__)
    now = "".join(o[6:] + "\n" for o in options if o.startswith("--now="))
    jobs = next((o[7:] for o in options if o.startswith("--jobs=")), "") or str(fitting_jobs())
    extra = os.environ.get("GENTOOLARP_CAVE", "").split()      # for testing: more arguments for cave resolve
    for s in (signal.SIGTERM, signal.SIGHUP):
        signal.signal(s, lambda *_: sys.exit(1))       # so that the temporary file goes
    try:
        # only while this runs: no test suites, whose dependencies double the list
        write(TEMPORARY, "*/* build_options: -recommended_tests" + (f" jobs={jobs}" if jobs else "") + "\n" + now)
        for option in options:
            if option.startswith("--with="):
                package, flag = option[7:].split("=", 1)
                remember(package, [flag])
        write(HOOK, REPACK)
        args, text = resolve(packages, "--lean" in options)
        total = re.search(r"^Total: .*", text, re.M)
        print(total[0] if total else "Everything is there already", flush=True)
        if "--plan" in options:
            print("\n".join("  " + name for name in re.findall(r"^[nsurd<>-]+\s+([a-z0-9-]+/[\w+.-]+)", text, re.M)))
        elif total:
            execute(args[:1] + extra + args[1:])
    finally:
        for path in (TEMPORARY, HOOK):
            if os.path.exists(path):
                os.remove(path)


if __name__ == "__main__":
    main()
