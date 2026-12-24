# The Raye Linux half of the installation. install.sh runs it as root, through root.sh.
# Uses say, fail, log and plan_only from there. Raye brings its own Hyprland session, which stays as
# it is. Only Quickshell is in neither Raye nor the Ubuntu it is made from: it comes from the PPA
# of the people who package it for Ubuntu, and that PPA may bring in nothing else.

. "$shell/install/nerd-font.sh"

packages="raye-hyprland hyprland xwayland quickshell
	qml6-module-qtquick qml6-module-qtquick-window qml6-module-qtquick-effects qml6-module-qtquick-layouts qml6-module-qtquick-shapes
	qml6-module-qtmultimedia qt6-svg-plugins qt6-wayland
	pipewire pipewire-pulse pipewire-alsa wireplumber rtkit polkitd pkexec upower pciutils
	cava cliphist wl-clipboard wtype grim slurp imagemagick ffmpeg jq python3 python3-pil python3-evdev mpc
	fonts-inter fonts-noto-color-emoji fontconfig libnotify-bin xdg-utils foot
	xdg-desktop-portal xdg-desktop-portal-gtk xdg-desktop-portal-hyprland git curl ca-certificates xz-utils"

add_ppa() {
	install -m 644 "$shell/install/keys/dux-repo.asc" /usr/share/keyrings/gentoolarp-shell-dux-repo.asc
	cat >/etc/apt/preferences.d/gentoolarp-shell.pref <<-'EOF'
		# Added by gentoolarp-shell: from this PPA only Quickshell and the one library it needs
		Package: *
		Pin: release o=LP-PPA-duxlabs-dux-repo
		Pin-Priority: -10

		Package: quickshell libcpptrace*
		Pin: release o=LP-PPA-duxlabs-dux-repo
		Pin-Priority: 500
	EOF
	cat >/etc/apt/sources.list.d/gentoolarp-shell.sources <<-EOF
		# Added by gentoolarp-shell: Quickshell. https://launchpad.net/~duxlabs/+archive/ubuntu/dux-repo
		Types: deb
		URIs: https://ppa.launchpadcontent.net/duxlabs/dux-repo/ubuntu
		Suites: $(. /etc/os-release && echo "$VERSION_CODENAME")
		Components: main
		Architectures: amd64
		Signed-By: /usr/share/keyrings/gentoolarp-shell-dux-repo.asc
	EOF
}

apt() {
	if ! DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=120 "$@" </dev/null >"$log.apt" 2>&1; then
		cat "$log.apt" >>"$log"
		tail -15 "$log.apt"
		return 1
	fi
	cat "$log.apt" >>"$log"
}

install_packages() {
	export LC_ALL=C.UTF-8
	missing=
	for p in $packages; do
		[ "$(dpkg-query -W -f '${db:Status-Status}' "$p" 2>/dev/null)" = installed ] || missing="$missing $p"
	done
	if [ -n "$missing" ]; then
		say "To install:$missing"
	else
		say "All packages are there already"
	fi
	if [ -n "$missing" ] && [ -z "$plan_only" ]; then
		add_ppa
		apt update || fail "apt couldn't get the package lists"
		# nothing that is there may go: with --no-remove apt stops instead
		# shellcheck disable=SC2086
		apt install -y --no-install-recommends --no-remove $missing ||
			fail "apt couldn't install everything. Update the system first (Raye's Settings, or apt upgrade), then run this again"
	fi
	nerd_font
}
