# The CachyOS and Arch half of the installation. install.sh runs it as root, through root.sh.
# Uses say, fail, log and plan_only from there. Everything is in the official repositories,
# so nothing is built and no AUR helper is needed.

packages="hyprland hyprland-guiutils quickshell qt6-multimedia qt6-multimedia-ffmpeg qt6-svg
	pipewire pipewire-pulse pipewire-alsa wireplumber rtkit polkit upower pciutils
	cava cliphist wl-clipboard wtype grim slurp imagemagick ffmpeg jq python python-pillow python-evdev mpc
	ttf-jetbrains-mono-nerd inter-font noto-fonts-emoji libnotify xdg-utils
	xdg-desktop-portal xdg-desktop-portal-gtk xdg-desktop-portal-hyprland git"

install_packages() {
	export LC_ALL=C
	# -T prints what isn't there yet; something that provides it counts too (quickshell-git, for one)
	# shellcheck disable=SC2086
	missing=$(pacman -T $packages) || true
	if [ -z "$missing" ]; then
		say "All packages are there already"
		return 0
	fi
	say "To install: $(echo $missing)"
	[ -z "$plan_only" ] || return 0
	# Not -Sy: new packages on a system that isn't updated along with them can break it
	# shellcheck disable=SC2086
	if ! pacman -S --needed --noconfirm --noprogressbar --color never $missing </dev/null >"$log.pacman" 2>&1; then
		cat "$log.pacman" >>"$log"
		tail -15 "$log.pacman"
		! grep -qE 'error: 404|failed retrieving file|target not found|could not satisfy dependencies' "$log.pacman" ||
			fail "The package lists are out of date. Update the system first (pacman -Syu), then run this again"
		fail "pacman couldn't install everything"
	fi
	cat "$log.pacman" >>"$log"
}
