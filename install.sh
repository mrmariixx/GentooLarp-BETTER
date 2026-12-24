#!/bin/sh
# Installs gentoolarp-shell on CachyOS (or Arch), Fedora, Raye Linux, Gentoo or Exherbo, with everything it needs, also
# on a system that was only just installed:
#
#   sh install.sh             as yourself (it uses doas, sudo or su) or as root
#
#   --user NAME   who it is for, when run as root; the user is made if there is none yet
#   --yes         don't ask, go
#   --binary      on Gentoo: take its ready-made packages where they fit, instead of building it all
#   --plan        only work out what would be installed. Adds the repositories, installs nothing else
#   --no-login    leave the login alone: don't start the desktop on the first console
#
# It can be run again: what is done is skipped, and an installation that stopped carries on.
set -eu
umask 022
url=https://github.com/mrmariixx/GentooLarp-BETTER

say() { printf '\033[1;35m::\033[0m %s\n' "$*"; }
fail() {
	printf '\033[1;31m!!\033[0m %s\n' "$*" >&2
	exit 1
}
ask() { # question, default
	[ "$yes" = 0 ] || { answer=$2; return 0; }
	printf '%s ' "$1"
	read -r answer </dev/tty || answer=
	answer=${answer:-$2}
}

yes=0 plan=0 binary=0 login=1 user= part=all rest=
while [ $# -gt 0 ]; do
	case $1 in
	--yes) yes=1 ;;
	--plan) plan=1 ;;
	--binary) binary=1 ;;
	--no-login) login=0 ;;
	--user) shift; user=${1:?--user needs a name} ;;
	--home-part) part=home ;;
	-h | --help) sed -n '2,/^set -eu/{/^#/s/^# \{0,1\}//p;}' "$0"; exit 0 ;;
	*) fail "Don't know $1. See --help" ;;
	esac
	shift
done

here=$(CDPATH='' cd -- "$(dirname -- "$0")" 2>/dev/null && pwd -P) || here=
[ -f "$here/shell.qml" ] && [ -f "$here/install/root.sh" ] || here=

# ---- in the user's home, as that user --------------------------------------------------------

# the same shell, apart from what it writes itself
same() {
	diff -rq -x .git -x __pycache__ -x config.json -x colors.json "$1" "$2" >/dev/null 2>&1
}

put_in_home() {
	config=${XDG_CONFIG_HOME:-$HOME/.config}
	target=$config/quickshell
	mkdir -p "$config"
	# not once this is in use: the latest copy is what Raye goes back to
	if raye_dots; then
		[ -e "$config/raye-hyprland/dots-active" ] || raye-hyprland-config dots backup >/dev/null || fail "Raye couldn't save your settings, so nothing was changed"
	fi
	if [ "$(readlink -f "$target")" != "$here" ] && ! same "$here" "$target"; then
		# whole or not at all, also when this is stopped halfway
		new=$target.gentoolarp-new
		rm -rf "$new"
		# as a clone it can be updated from Settings > Admin
		if [ -d "$here/.git" ]; then
			cp -R "$here" "$new"
		elif ! GIT_TERMINAL_PROMPT=0 git clone --quiet "$url.git" "$new" 2>/dev/null; then
			rm -rf "$new"
			cp -R "$here" "$new"
		fi
		# an earlier version of this shell: its settings stay
		if [ -f "$target/.gentoolarp-shell-release" ]; then
			for f in config.json colors.json; do
				[ ! -f "$target/$f" ] || cp "$target/$f" "$new/$f"
			done
		fi
		if [ -e "$target" ] || [ -L "$target" ]; then
			old=$target.before-$(date +%Y%m%d-%H%M%S)
			[ ! -e "$old" ] || old=$old-$$
			mv "$target" "$old"
			say "Your earlier $target is now $old"
		fi
		mv "$new" "$target"
	fi
	python3 "$target/setup.py" prepare
	if raye_dots; then
		raye-hyprland-config dots use
		say "Pick \"Raye (Hyprland)\" on your login screen. Back to Raye's own desktop: raye-hyprland-config dots off"
		return
	fi
	[ "$login" = 0 ] || start_at_login
}

# Raye Linux's own way to use somebody else's Hyprland setup, and to go back
raye_dots() {
	[ "$(. /etc/os-release && echo "${ID:-}")" = raye ] && command -v raye-hyprland-config >/dev/null
}

display_manager() {
	for d in sddm gdm lightdm greetd ly lxdm lemurs emptty; do
		for f in "/etc/runlevels/default/$d" "/etc/dinit.d/boot.d/$d" "/etc/systemd/system/display-manager.service"; do
			[ ! -e "$f" ] || return 0
		done
	done
	[ -e /etc/runlevels/default/display-manager ]
}

start_at_login() {
	if display_manager; then
		say "Pick Hyprland on your login screen"
		return
	fi
	session='$HOME/.config/quickshell/scripts/session'
	[ "$config" = "$HOME/.config" ] || session=$target/scripts/session
	line='[ -n "$WAYLAND_DISPLAY$DISPLAY" ] || [ "$(tty)" != /dev/tty1 ] || . "'$session'"'
	case $(basename "$(getent passwd "$(id -un)" | cut -d: -f7)") in
	bash) for file in .bash_profile .bash_login .profile; do [ ! -f "$HOME/$file" ] || break; done
		[ -f "$HOME/$file" ] || file=.bash_profile ;;
	zsh) file=.zprofile ;;
	fish)
		file=.config/fish/conf.d/gentoolarp-shell.fish
		case $config in "$HOME"/*) file=${config#"$HOME"/}/fish/conf.d/gentoolarp-shell.fish ;; esac
		line='status is-login; and test -z "$WAYLAND_DISPLAY$DISPLAY"; and test (tty) = /dev/tty1; and sh "'$session'"; and exit' ;;
	*) file=.profile ;;
	esac
	# they may start it themselves already
	if grep -qsiE '^[^#]*(hyprland|quickshell/scripts/session)' "$HOME/$file"; then
		return
	fi
	mkdir -p "$(dirname "$HOME/$file")"
	printf '\n# gentoolarp-shell: the desktop starts when you log in on the first console\n%s\n' "$line" >>"$HOME/$file"
	say "The desktop starts when you log in on the first console (~/$file)"
}

if [ "$part" = home ]; then
	put_in_home
	exit 0
fi

# ---- before anything happens -----------------------------------------------------------------

[ -r /etc/os-release ] || fail "There is no /etc/os-release to tell which distribution this is"
distro=$(. /etc/os-release && echo " ${ID:-} ${ID_LIKE:-} ")
case $distro in
*" gentoo "*) distro=gentoo name=Gentoo ;;
*" exherbo "*) distro=exherbo name=Exherbo ;;
*" arch "*) distro=arch name=$(. /etc/os-release && echo "${NAME:-Arch}") ;;
*" raye "*) distro=raye name="Raye Linux" ;;
*" rhel "* | *" centos "*) fail "RHEL and its relatives don't have what this needs. Fedora does" ;;
*" fedora "*) distro=fedora name=$(. /etc/os-release && echo "${NAME:-Fedora}") ;;
*) fail "Only CachyOS, Arch, Fedora, Raye Linux, Gentoo and Exherbo for now. The manual says what to install by hand elsewhere" ;;
esac
version=$(. /etc/os-release && echo "${VERSION_ID:-0}")
if [ $distro = fedora ]; then
	[ ! -e /run/ostree-booted ] || fail "This Fedora is an image that packages can't simply be added to (Silverblue, Kinoite, Bazzite...). Only the ordinary one works"
	case $version in
	rawhide | *[!0-9]*) ;;
	*) [ "$version" -ge 44 ] || fail "It needs Fedora 44 or newer, and this is $version" ;;
	esac
elif [ $distro = raye ]; then
	codename=$(. /etc/os-release && echo "${VERSION_CODENAME:-}")
	[ "$codename" = resolute ] || fail "Only for the Raye Linux 3 made from Ubuntu 26.04 (resolute) so far, and this is ${codename:-another one}"
fi
[ "$(uname -m)" = x86_64 ] || fail "Only for x86_64 so far"

[ $binary = 0 ] || [ $distro = gentoo ] || fail "--binary is only for Gentoo"

me=$(id -u)
if [ "$me" = 0 ]; then
	if [ -z "$user" ]; then
		found=$(getent passwd | awk -F: '$3 >= 1000 && $3 < 60000 && $7 !~ /(nologin|false)$/ { print $1 }')
		case $(echo "$found" | grep -c .) in
		1) user=$found ;;
		0)
			[ "$yes" = 0 ] || fail "There is no user yet: say who with --user"
			ask "Name for your user:" ""
			user=$answer ;;
		*) fail "Say who it is for with --user: $(echo "$found" | tr '\n' ' ')" ;;
		esac
	fi
	# one that is there can be called something else
	[ "$(id -un -- "$user" 2>/dev/null)" = "$user" ] || echo "$user" | grep -qE '^[a-z_][a-z0-9_-]*$' || fail "Not a user name: $user"
	[ "$user" != root ] || fail "The desktop shouldn't run as root. Say who it is for with --user"
	how=
else
	[ -z "$user" ] || [ "$user" = "$(id -un)" ] || fail "--user is for running it as root"
	user=$(id -un)
	works() { p=$(command -v "$1") && [ -u "$(readlink -f "$p")" ]; }
	how=
	if works doas && [ -f /etc/doas.conf ]; then
		how=doas
	elif works sudo; then
		how=sudo
	elif works su; then
		how=su
	else
		fail "Neither doas, sudo nor su works here. Log in as root and run: sh $0 --user $user"
	fi
	# there, but not for this user
	if [ $how = doas ]; then
		case $(doas -C /etc/doas.conf sh 2>/dev/null) in deny*) ! works su || how=su ;; esac
	elif [ $how = sudo ] && works su && ! id -nG | tr ' ' '\n' | grep -qxE 'wheel|sudo' && ! sudo -n true 2>/dev/null; then
		how=su
	fi
fi

gpus=
for d in /sys/bus/pci/devices/*; do
	case $(cat "$d/class" 2>/dev/null) in 0x03*) ;; *) continue ;; esac
	case $(cat "$d/vendor") in
	0x1002) g=amd ;;
	0x8086) g=intel ;;
	0x10de) g=nvidia ;;
	0x1af4 | 0x15ad | 0x1234 | 0x1b36 | 0x80ee) g=virtual ;;
	*) continue ;;
	esac
	case " $gpus " in *" $g "*) ;; *) gpus="${gpus:+$gpus }$g" ;; esac
done

cat <<EOF

  gentoolarp-shell on $name

  For         $user$(id "$user" >/dev/null 2>&1 || echo " (new)")
  Root with   ${how:-you are root}
  Graphics    ${gpus:-none found}
  Installs    Hyprland, Quickshell, PipeWire, fonts and what they need
EOF
if [ $distro = gentoo ]; then
	[ $binary = 1 ] && echo "  Packages    ready-made where they fit" || echo "  Packages    built from source (--binary for ready-made ones)"
	echo "  Adds        the guru and hyproverlay overlays, masked except for what is needed"
	echo "  Settings    /etc/portage/package.*/gentoolarp-shell"
elif [ $distro = arch ]; then
	echo "  Packages    ready-made, from the repositories you have"
elif [ $distro = fedora ]; then
	echo "  Packages    ready-made, from Fedora"
	echo "  Adds        the Copr repository lionheartp/Hyprland, for Hyprland and Quickshell only"
	echo "              JetBrainsMono Nerd Font, from its authors on GitHub"
elif [ $distro = raye ]; then
	echo "  Packages    ready-made, from Raye and Ubuntu"
	echo "  Adds        the PPA duxlabs/dux-repo, for Quickshell only"
	echo "              JetBrainsMono Nerd Font, from its authors on GitHub"
	echo "  Session     \"Raye (Hyprland)\" shows this desktop instead of Raye's; one command brings that back"
else
	echo "  Adds        Exherbo's own repositories where needed, mixi, and one from this folder"
	echo "  Settings    /etc/paludis/options.conf.d/gentoolarp-shell.conf"
fi
case " $gpus " in
*" nvidia "*) [ -e /proc/driver/nvidia/version ] || if [ $distro = arch ]; then echo "  NVIDIA      its driver isn't loaded; on CachyOS: chwd -a"; elif [ $distro = fedora ]; then echo "  NVIDIA      starts on nouveau; its own driver is in RPM Fusion"; else echo "  NVIDIA      starts on nouveau; its own driver depends on your kernel, so that is up to you"; fi ;;
esac
echo
if [ $plan = 0 ]; then
	ask "Go on? [Y/n]" y
	case $answer in [yY]*) ;; *) exit 1 ;; esac
fi

# ---- the files, if this came alone -----------------------------------------------------------

work=
trap '[ -z "$work" ] || rm -rf "$work"' EXIT
trap 'exit 130' INT TERM
if [ -z "$here" ]; then
	work=$(mktemp -d)
	chmod 755 "$work"
	say "Downloading gentoolarp-shell"
	if command -v curl >/dev/null; then
		curl -fsSL "$url/archive/refs/heads/main.tar.gz" -o "$work/shell.tar.gz" || fail "Couldn't download it"
	else
		wget -qO "$work/shell.tar.gz" "$url/archive/refs/heads/main.tar.gz" || fail "Couldn't download it"
	fi
	mkdir "$work/shell"
	tar -xzf "$work/shell.tar.gz" -C "$work/shell" --strip-components=1
	here=$work/shell
	[ -f "$here/install/root.sh" ] || fail "The download isn't complete"
fi

# ---- as root, then as the user ---------------------------------------------------------------

root_part() {
	set -- sh "$here/install/root.sh" "$distro" "$user" "$plan" "$gpus" "$binary"
	case $how in
	'') "$@" ;;
	doas | sudo) "$how" "$@" ;;
	su)
		say "The root password, please"
		su root -c "sh '$(printf %s "$here" | sed "s/'/'\\\\''/g")/install/root.sh' $distro '$user' $plan '$gpus' $binary" ;;
	esac
}
root_part || fail "Stopped. Once that is solved, run this again and it carries on"
[ $plan = 0 ] || exit 0

[ $login = 1 ] || rest=--no-login
if [ "$me" = 0 ]; then
	# the user may not be allowed to look into where root has it
	# (without a terminal: on the first console their own profile would start the desktop here)
	copy=$(mktemp -d /var/tmp/gentoolarp-shell.XXXXXX)
	cp -R "$here" "$copy/shell"
	chown -R "$user:" "$copy"
	su - "$user" -s /bin/sh -c "sh '$copy/shell/install.sh' --home-part $rest" </dev/null || fail "Couldn't set it up in $user's home. The files are in $copy"
	rm -rf "$copy"
else
	sh "$here/install.sh" --home-part $rest || fail "Couldn't set it up in your home. Once that is solved, run this again"
fi

echo
if [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
	say "Done. Log out and in again, and the setup wizard opens"
else
	say "Done. Restart the computer and log in as $user, and the setup wizard opens"
fi
