#!/bin/sh
# What needs root, in one go so there is one password to type. install.sh runs it:
#   root.sh arch|fedora|raye|gentoo|exherbo USER PLAN-ONLY GRAPHICS-CARDS BINARY
set -eu
umask 022
[ "$(id -u)" = 0 ] || { echo "install.sh runs this" >&2; exit 1; }
distro=$1 user=$2 plan_only=$3 gpus=$4 binary=${5:-0}
[ "$plan_only" = 1 ] || plan_only=
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/usr/host/bin:/opt/bin
HOME=/root
export PATH HOME
shell=$(dirname "$(dirname "$(readlink -f "$0")")")
log=/var/log/gentoolarp-shell-install.log

say() { printf '\033[1;35m::\033[0m %s\n' "$*"; }
fail() {
	printf '\033[1;31m!!\033[0m %s\n   Everything it said is in %s\n' "$*" "$log" >&2
	exit 1
}

exec 9>/run/gentoolarp-shell-install.lock
if command -v flock >/dev/null && ! flock -n 9; then fail "It is already running"; fi
echo "==== $(date)" >>"$log"

# one job per core, but C++ this size takes up to 2 GB for each
memory=$(awk '/^MemTotal/ { print int($2 / 1900000) }' /proc/meminfo)
jobs=$(nproc)
[ "$memory" -ge "$jobs" ] || jobs=$((memory > 0 ? memory : 1))

if [ -z "$plan_only" ]; then
	free=$(df -Pk /var | awk 'NR == 2 { print int($4 / 1048576) }')
	need=25
	[ "$binary" = 0 ] || need=12
	case $distro in arch) need=3 ;; fedora | raye) need=4 ;; esac
	# carrying on, with a part of it there already
	[ $need -lt 5 ] || ! grep -qsx "enough space" "$log" || need=5
	[ "$free" -ge "$need" ] || fail "It needs about $need GB on /var, and there is $free"
	echo "enough space" >>"$log"
fi

online() { curl -fsS --max-time 15 -o /dev/null "$1" 2>/dev/null || wget -q -T 15 -O /dev/null "$1" 2>/dev/null; }
online https://codeberg.org || online https://github.com || fail "No internet connection"

# In a chroot, /run and process 1 can belong to the other system: go by what is installed there
chrooted() { [ "$(stat -Lc %d:%i /proc/1/root/. 2>/dev/null)" != "$(stat -Lc %d:%i /)" ]; }
uses_systemd() { if chrooted; then command -v systemctl >/dev/null; else [ -d /run/systemd/system ]; fi; }

# ---- packages ----

. "$shell/install/$distro.sh"
install_packages
[ -z "$plan_only" ] || exit 0

# ---- the user ----

if ! id "$user" >/dev/null 2>&1; then
	say "Making the user $user"
	useradd -m -s /bin/bash "$user"
	if [ -t 0 ]; then
		until passwd "$user"; do :; done
	else
		say "Give $user a password with: passwd $user"
	fi
else
	case $(getent shadow "$user" | cut -d: -f2) in '' | '!'* | '*'*) say "$user has no password yet, which logging in needs: passwd $user" ;; esac
fi
# whoever installs this may administer the computer from the desktop too
admins=wheel
[ "$distro" != raye ] || admins=sudo
id -nG "$user" | tr ' ' '\n' | grep -qx $admins || usermod -aG $admins "$user"

# ---- services ----

# PulseAudio is only there for its library: PipeWire does the sound
if command -v pulseaudio >/dev/null; then
	mkdir -p /etc/pulse/client.conf.d
	echo "autospawn = no" >/etc/pulse/client.conf.d/gentoolarp-shell.conf
fi

service_failed() { say "Couldn't switch on $1. The desktop needs it, so have a look at that"; }
if uses_systemd; then
	systemctl --global disable pulseaudio.service pulseaudio.socket >>"$log" 2>&1 || true
	systemctl --global enable pipewire.socket pipewire-pulse.socket wireplumber.service >>"$log" 2>&1 || service_failed "sound"
elif command -v rc-update >/dev/null; then
	rc-update add dbus default >>"$log" 2>&1 || service_failed dbus
	[ ! -e /etc/init.d/elogind ] || rc-update add elogind boot >>"$log" 2>&1 || service_failed elogind
	# not from inside a chroot, where nothing runs
	if [ -e /run/openrc/softlevel ] && ! chrooted; then
		rc-service dbus start >>"$log" 2>&1 9>&- || service_failed dbus
		[ ! -e /etc/init.d/elogind ] || rc-service elogind start >>"$log" 2>&1 9>&- || service_failed elogind
	fi
elif command -v dinitctl >/dev/null; then
	for s in dbus elogind; do
		for d in /etc/dinit.d /usr/lib/dinit.d /lib/dinit.d /usr/local/lib/dinit.d; do
			[ -e "$d/$s" ] || continue
			[ ! -L "/etc/dinit.d/boot.d/$s" ] || break
			dinitctl enable "$s" >>"$log" 2>&1 || dinitctl --offline enable "$s" >>"$log" 2>&1 || service_failed $s
			break
		done
	done
fi
if ! uses_systemd && [ ! -S /run/dbus/system_bus_socket ] && [ -d /sys/class/tty ]; then
	say "D-Bus isn't running yet. See that your init starts it"
fi

if [ -z "$(ls /dev/dri 2>/dev/null)" ]; then
	say "Your kernel has no driver for the graphics card loaded (/dev/dri is missing). The desktop won't start without one"
fi
