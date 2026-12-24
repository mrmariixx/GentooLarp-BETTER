# The Gentoo half of the installation. install.sh runs it as root, through root.sh.
# Uses say, user, shell (the folder), gpus and log from there.

packages="gui-wm/hyprland gui-apps/quickshell dev-qt/qtmultimedia dev-qt/qtsvg
	media-video/pipewire media-video/wireplumber sys-auth/rtkit sys-auth/polkit sys-power/upower sys-apps/pciutils
	media-sound/cava app-misc/cliphist gui-apps/wl-clipboard gui-apps/wtype gui-apps/grim gui-apps/slurp
	media-gfx/imagemagick media-video/ffmpeg app-misc/jq dev-python/pillow dev-python/evdev media-sound/mpc
	media-fonts/nerdfonts media-fonts/inter media-fonts/noto-emoji x11-libs/libnotify x11-misc/xdg-utils
	sys-apps/xdg-desktop-portal sys-apps/xdg-desktop-portal-gtk gui-libs/xdg-desktop-portal-hyprland dev-vcs/git"

# package.use and the like can be a file or a folder; prints where our lines go
conf() {
	if [ -f "/etc/portage/$1" ]; then
		echo "/etc/portage/$1"
	else
		mkdir -p "/etc/portage/$1"
		echo "/etc/portage/$1/gentoolarp-shell"
	fi
}

# the last line of a file may not have ended
end_line() { [ -z "$(tail -c 1 "$1" 2>/dev/null)" ] || echo >>"$1"; }

# conf FILE lines on stdin: the ones that aren't there yet
remember() {
	file=$(conf "$1")
	touch "$file"
	end_line "$file"
	while read -r line; do
		[ -z "$line" ] || grep -qsxF -- "$line" "$file" || echo "$line" >>"$file"
	done
	chmod 644 "$file"
}

provided() {
	file=/etc/portage/profile/package.provided
	[ ! -d "$file" ] || file=$file/gentoolarp-shell
	end_line "$file"
	echo "$1" >>"$file"
}

add_overlay() {
	[ -d "/var/db/repos/$1/profiles" ] && return
	if [ -z "$(portageq get_repo_path / "$1" 2>/dev/null)" ]; then
		repos=/etc/portage/repos.conf
		if [ -f "$repos" ]; then
			end_line "$repos"
		else
			mkdir -p "$repos"
			repos=$repos/$1.conf
			rm -f "$repos"
		fi
		grep -qsF "[$1]" "$repos" || cat >>"$repos" <<-EOF
			[$1]
			location = /var/db/repos/$1
			sync-type = git
			sync-uri = $2
		EOF
		# only what the shell needs comes from there, nothing else gets replaced
		echo "*/*::$1" | remember package.mask
		for p in $3; do echo "$p::$1"; done | remember package.unmask
	fi
	say "Adding the $1 overlay"
	emaint sync -r "$1" >>"$log" 2>&1 || fail "Couldn't download the $1 overlay"
}

run_emerge() {
	ready_made=
	if [ "$binary" = 1 ] && [ -e /etc/portage/binrepos.conf ]; then
		[ -d /etc/portage/gnupg ] || getuto >>"$log" 2>&1 || true
		ready_made="--getbinpkg=y --binpkg-respect-use=y"
	fi
	emerge --ask=n --noreplace --color=n --nospinner --quiet-build=y --jobs="$parallel" --load-average="$(nproc)" $ready_made "$@" </dev/null
}

# Built from source, some packages need each other. Portage says which one can do with less at first.
# That goes into package.use with this mark, until everything is there and it can be built in full
mark="# gentoolarp-shell: only during the installation"
marked() { grep -shF "$mark" "$(conf package.use)" | sed 's/ .*//' | sort -u; }
unmark() { sed -i "/$mark\$/d" "$(conf package.use)"; }

# the first of its suggestions, one that changes nothing else if there is any
break_circle() {
	sed -n '/^It might be possible to break this cycle/,/^Note that/p' "$log.plan" | awk '
		/^- .*\(Change USE: / { if (one != "") exit; one = $0; if (any == "") any = $0; next }
		/might require USE changes on parent/ { one = "" }
		END { print one != "" ? one : any }' |
		sed -nE 's/^- ([a-z0-9-]+\/[A-Za-z0-9+_.-]+)-[0-9][^ -]*(-r[0-9]+)? \(Change USE: ([^)]*)\)$/\1 \3/p' | tr -d ','
}

hyprland_from_overlay="gui-wm/hyprland gui-libs/aquamarine gui-libs/hyprcursor gui-libs/hyprutils gui-libs/hyprwire gui-libs/hyprtoolkit
	gui-libs/hyprland-guiutils gui-libs/xdg-desktop-portal-hyprland dev-libs/hyprgraphics dev-libs/hyprlang dev-libs/hyprland-protocols
	dev-util/hyprwayland-scanner dev-cpp/glaze"
others_from_guru="gui-apps/quickshell app-misc/cliphist gui-apps/wtype media-fonts/nerdfonts media-fonts/inter"

install_packages() {
	if [ ! -d /var/db/repos/gentoo/profiles ] || [ -z "$(find /var/db/repos/gentoo/metadata/timestamp.chk -mtime -7 2>/dev/null)" ]; then
		say "Updating Gentoo's package list"
		# which refuses to touch one that comes with git
		case $(portageq repos_config / 2>/dev/null | sed -n '/^\[gentoo\]/,/^$/s/^sync-type = //p') in
		'' | rsync | webrsync) emerge-webrsync >>"$log" 2>&1 ;;
		*) emaint sync -r gentoo >>"$log" 2>&1 ;;
		esac || fail "Couldn't download Gentoo's package list"
	fi
	parallel=$(((jobs + 3) / 4))
	# unless Portage was told already: not more at once than there is memory for
	[ -n "$(portageq envvar MAKEOPTS)" ] || export MAKEOPTS="-j$jobs -l$(nproc)"
	# scripts/setup-root does the same as here for what the wizard installs
	if [ -z "${plan_only:-}" ]; then
		mkdir -p /var/lib/gentoolarp-shell
		rm -f /var/lib/gentoolarp-shell/binary
		[ "$binary" = 0 ] || touch /var/lib/gentoolarp-shell/binary
	fi

	if ! command -v git >/dev/null; then
		say "Installing git"
		run_emerge dev-vcs/git >>"$log" 2>&1 || fail "Couldn't install git"
	fi
	add_overlay guru https://github.com/gentoo-mirror/guru.git "$others_from_guru"
	add_overlay hyproverlay https://codeberg.org/hyproverlay/hyproverlay.git "$hyprland_from_overlay"

	for p in $hyprland_from_overlay $others_from_guru; do echo "$p ~amd64"; done | remember package.accept_keywords
	# A system without a desktop has few USE flags on. Take the ones Gentoo's desktop profile has:
	# the binary packages are built with them too
	desktop=$(portageq get_repo_path / gentoo)/profiles/targets/desktop
	if ! portageq envvar USE | tr ' ' '\n' | grep -qx wayland; then
		flags=$(sed -n 's/^USE="\(.*\)"$/\1/p' "$desktop/make.defaults")
		grep -hvE '^[[:space:]]*(#|$)' "$desktop/package.use" | remember package.use
		! uses_systemd || flags=$(echo "$flags" | sed 's/elogind//')
		echo "*/* $flags wayland" | remember package.use
	fi
	remember package.use <<-EOF
		dev-qt/qtbase dbus gui opengl vulkan wayland X
		dev-qt/qtdeclarative opengl svg vulkan wayland
		dev-qt/qtmultimedia ffmpeg opengl pipewire pulseaudio qml vaapi vulkan wayland X
		media-video/pipewire dbus pipewire-alsa sound-server
		media-video/ffmpeg opus pulseaudio vaapi vpx webp x264
		media-gfx/imagemagick jpeg png webp
		media-sound/cava pipewire
		media-fonts/nerdfonts jetbrainsmono
		media-libs/libva wayland X
		media-libs/mesa vulkan wayland X
		x11-libs/libxkbcommon wayland X
		gui-apps/quickshell -bluetooth -networkmanager
	EOF
	# libnotify wants a daemon to show notifications. The shell is one, and another would take them away
	mkdir -p /etc/portage/profile
	grep -rqs "^virtual/notification-daemon" /etc/portage/profile/package.provided ||
		[ -n "$(portageq match / virtual/notification-daemon)" ] || provided virtual/notification-daemon-0
	uses_systemd || remember package.use <<-EOF
		media-video/pipewire elogind
		sys-auth/polkit elogind
		sys-apps/dbus elogind
		sys-auth/pambase elogind
	EOF
	# Gentoo's defaults cover AMD, Intel and nouveau, and the binary packages have the same
	if ! grep -rqsE "VIDEO_CARDS|video_cards_" /etc/portage/make.conf /etc/portage/package.use; then
		case " $gpus " in *" virtual "*) echo "*/* VIDEO_CARDS: virgl vmware" | remember package.use ;; esac
		[ ! -e /proc/driver/nvidia/version ] || echo "*/* VIDEO_CARDS: nvidia" | remember package.use
	fi
	# playing videos on the graphics card
	case " $gpus " in *" amd "*) echo "media-libs/mesa vaapi" | remember package.use ;; esac
	case " $gpus " in *" intel "*) packages="$packages media-libs/libva-intel-media-driver" ;; esac
	uses_systemd || packages="$packages sys-auth/elogind"

	say "Working out what to install"
	# Portage says which USE flags and testing keywords are missing. Accept exactly those, in our own
	# files, and ask again; anything else (masks, licences) is left to whoever owns the computer
	set -- --autounmask=y --autounmask-keep-keywords=y --autounmask-keep-masks=y --autounmask-license=n \
		--autounmask-write=n --autounmask-backtrack=y --backtrack=100
	rounds=0
	unfinished=$(marked)
	# shellcheck disable=SC2086
	until run_emerge "$@" --pretend $packages >"$log.plan" 2>&1; do
		cat "$log.plan" >>"$log"
		testing=$(sed -nE 's/^- ([a-z0-9-]+\/[A-Za-z0-9+_.-]+)-[0-9][^ -]*(-r[0-9]+)?::.*\(masked by: ~amd64 keyword\)$/\1 ~amd64/p' "$log.plan" | sort -u)
		flags=$({
			sed -nE 's/^- ([a-z0-9-]+\/[A-Za-z0-9+_.-]+)-[0-9][^ -]*(-r[0-9]+)?::.*\(Change USE: ([^,)]*)\)$/\1 \3/p' "$log.plan" | sed 's/ +/ /g'
			sed -n '/USE changes are necessary to proceed/,/^$/p' "$log.plan" | grep -E '^[>=~]*[a-z0-9-]+/'
		} | sort -u)
		circle=$(break_circle)
		[ -z "$circle" ] || flags=$(printf '%s\n' "$flags" | sed "\\|^$circle\$|d")
		rounds=$((rounds + 1))
		if [ -z "$testing$flags$circle" ] || [ "$testing$flags$circle" = "${before:-}" ] || [ "$rounds" -gt 40 ]; then
			tail -40 "$log.plan"
			fail "Portage can't work this out by itself"
		fi
		before=$testing$flags$circle
		[ -z "$circle" ] || echo "$circle $mark" | remember package.use
		printf '%s\n' "$testing" "$flags" "${circle:+$circle, at first}" | sed '/./!d; s/^/  /'
		echo "$testing" | remember package.accept_keywords
		echo "$flags" | remember package.use
	done
	say "$(grep -cE '^\[(ebuild|binary)' "$log.plan") packages, $(grep -cE '^\[ebuild' "$log.plan") of them to build"
	if [ -n "${plan_only:-}" ]; then
		[ -n "$unfinished" ] || unmark
		return 0
	fi
	# xdg-desktop-portal is built with it and doesn't say so, so a new system lacks it
	command -v glib-mkenums >/dev/null || run_emerge "$@" --oneshot dev-util/glib-utils 2>&1 | tee -a "$log" | progress
	command -v glib-mkenums >/dev/null || fail "Couldn't install glib-utils"
	# shellcheck disable=SC2086
	run_emerge "$@" $packages 2>&1 | tee -a "$log" | progress
	for p in $packages; do
		[ -n "$(portageq match / "$p")" ] || {
			tail -40 "$log"
			fail "A package didn't install. Run this again to carry on from there"
		}
	done
	# also what an earlier run was at when it stopped
	later=/var/lib/gentoolarp-shell/again
	again=$({ marked; cat "$later" 2>/dev/null; } | sort -u)
	if [ -n "$again" ]; then
		say "Building $(echo $again) in full"
		lines=$(grep -shF "$mark" "$(conf package.use)") || true
		echo "$again" >"$later"
		unmark
		# shellcheck disable=SC2086
		run_emerge --selective=n --oneshot $again >>"$log" 2>&1 || {
			echo "$lines" | remember package.use
			fail "Couldn't build $(echo $again) again. Run this again to carry on from there"
		}
		rm -f "$later"
	fi
}

# ">>> Installing (3 of 120) dev-qt/qtbase-6.12.1::gentoo" is the only interesting kind of line
progress() {
	while read -r line; do
		case $line in
		">>> Installing "* | ">>> Completed "* | *"ERROR: "*) printf '%s\n' "${line%%::*}" ;;
		esac
	done
}
