# The Fedora half of the installation. install.sh runs it as root, through root.sh.
# Uses say, fail, log and plan_only from there. Fedora has no Hyprland and its Quickshell is too
# old, so those two come from a Copr repository, which is only allowed to bring in what is listed
# in "includepkgs". Everything else is Fedora's own.

. "$shell/install/nerd-font.sh"

copr=/etc/yum.repos.d/gentoolarp-shell-hyprland.repo
packages="hyprland hyprland-guiutils quickshell xorg-x11-server-Xwayland qt6-qtmultimedia qt6-qtsvg qt6-qtwayland
	mesa-dri-drivers mesa-vulkan-drivers
	pipewire pipewire-pulseaudio pipewire-alsa wireplumber rtkit polkit upower pciutils
	cava cliphist wl-clipboard wtype grim slurp ImageMagick jq python3 python3-pillow python3-evdev mpc
	rsms-inter-fonts google-noto-color-emoji-fonts fontconfig libnotify xdg-utils
	xdg-desktop-portal xdg-desktop-portal-gtk xdg-desktop-portal-hyprland git-core curl tar xz util-linux"

add_copr() {
	install -m 644 "$shell/install/keys/copr-lionheartp-hyprland.asc" /etc/pki/rpm-gpg/RPM-GPG-KEY-gentoolarp-shell-hyprland
	cat >"$copr" <<-'EOF'
		# Added by gentoolarp-shell: Hyprland and Quickshell.
		# https://copr.fedorainfracloud.org/coprs/lionheartp/Hyprland
		[gentoolarp-shell-hyprland]
		name=Hyprland and Quickshell (Copr lionheartp/Hyprland)
		baseurl=https://download.copr.fedorainfracloud.org/results/lionheartp/Hyprland/fedora-$releasever-$basearch/
		gpgcheck=1
		gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-gentoolarp-shell-hyprland
		includepkgs=hypr*,aquamarine*,quickshell*,xdg-desktop-portal-hyprland*,glaze*
		enabled=1
	EOF
}

install_packages() {
	export LC_ALL=C.UTF-8
	# RPM Fusion's complete ffmpeg does the job too, and the two can't be there together
	command -v ffmpeg >/dev/null || packages="$packages ffmpeg-free"
	missing=
	for p in $packages; do
		rpm -q --whatprovides "$p" >/dev/null 2>&1 || missing="$missing $p"
	done
	# Fedora's own Quickshell is older than the shell can use
	if rpm -q quickshell >/dev/null 2>&1; then
		case $(rpm -q --qf '%{VERSION}' quickshell) in 0.[012] | 0.[012][.^~]*) missing="$missing quickshell" ;; esac
	fi
	if [ -n "$missing" ]; then
		say "To install:$missing"
	else
		say "All packages are there already"
	fi
	if [ -n "$missing" ] && [ -z "$plan_only" ]; then
		add_copr
		# Without the weak dependencies: Hyprland's are another launcher and terminal
		# shellcheck disable=SC2086
		if ! dnf -y --setopt=install_weak_deps=False install $missing </dev/null >"$log.dnf" 2>&1; then
			cat "$log.dnf" >>"$log"
			tail -15 "$log.dnf"
			fail "dnf couldn't install everything. Update the system first (dnf upgrade), then run this again"
		fi
		cat "$log.dnf" >>"$log"
	fi
	nerd_font
}
