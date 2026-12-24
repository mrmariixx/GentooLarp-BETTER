# The Exherbo half of the installation. install.sh runs it as root, through root.sh.
# Uses say, shell (the folder), gpus, jobs, log and plan_only from there.

paludis=/var/db/paludis/repositories
options=/etc/paludis/options.conf.d/gentoolarp-shell.conf

packages="compositor/Hyprland dev-libs/hyprland-guiutils wayland-apps/quickshell x11-libs/qtmultimedia:6 x11-libs/qtsvg:6
	media/pipewire media/wireplumber sys-apps/rtkit sys-auth/polkit sys-apps/upower sys-apps/pciutils
	media-sound/cava wayland-apps/cliphist wayland-apps/wl-clipboard wayland-apps/wtype wayland-apps/grim wayland-apps/slurp
	media-gfx/ImageMagick media/ffmpeg:9 app-text/jq dev-python/Pillow dev-python/evdev media-sound/mpc
	fonts/nerd-fonts-jetbrains-mono fonts/inter gnome-desktop/adwaita-icon-theme x11-libs/libnotify x11-apps/xdg-utils
	sys-apps/xdg-desktop-portal sys-apps/xdg-desktop-portal-hyprland dev-scm/git"

has() { [ -d "$paludis/installed/data/$(echo "$1" | sed 's|/|---|')" ]; }

# The stages of December 2026 lost their setuid bits. Without them nobody but root can use
# su, sudo or passwd, and the lock screen can't check a password.
mend_setuid() {
	fixed=
	for p in su sudo passwd mount umount chsh chfn chage gpasswd newgrp unix_chkpwd; do
		p=/usr/host/bin/$p
		[ -f "$p" ] && [ ! -u "$p" ] || continue
		# with file capabilities it does without
		chmod u+s "$p" && fixed="$fixed ${p##*/}"
	done
	helper=/usr/host/libexec/dbus-daemon-launch-helper
	if [ -f "$helper" ] && [ ! -u "$helper" ]; then
		chmod 4750 "$helper" && fixed="$fixed ${helper##*/}"
	fi
	[ -z "$fixed" ] || say "Setuid bits were missing, put back:$fixed"
}

# elogind 252 refuses to build with the kernel headers of 7.4, which have two names for some errors
mend_elogind() {
	! has sys-apps/systemd || return 0
	! grep -qs 'sys-auth/elogind' /etc/paludis/bashrc || return 0
	cat >>/etc/paludis/bashrc <<-'EOF'

		# elogind 252 stops on error names that kernel headers 7.4 define twice (added by gentoolarp-shell's installer)
		if [[ ${CATEGORY}/${PN} == sys-auth/elogind ]]; then
		    x86_64_pc_linux_gnu_CFLAGS+=" -Wno-error=override-init"
		fi
	EOF
}

# without this option elogind only lets root power off and restart
permit_power() {
	! has sys-apps/systemd || return 0
	! grep -qsE '^sys-auth/elogind.* polkit' /etc/paludis/options.conf "${options%/*}"/*.conf || return 0
	echo "sys-auth/elogind polkit" >>"$options"
}

own_repository() {
	# a copy only root can change: what is in there runs as root
	rm -rf "$paludis/gentoolarp"
	cp -R "$shell/exherbo" "$paludis/gentoolarp"
	chown -R root:root "$paludis/gentoolarp"
	chmod -R u=rwX,go=rX "$paludis/gentoolarp"
	cat >/etc/paludis/repositories/gentoolarp.conf <<-EOF
		# Quickshell, a current Hyprland and a few small things, copied from gentoolarp-shell by its installer
		format = e
		location = \${root}/var/db/paludis/repositories/gentoolarp
		importance = 10
	EOF
	cave fix-cache >/dev/null 2>&1 || true
}

choose_options() {
	mkdir -p "${options%/*}"
	[ -e "$options" ] && return
	{
		echo "# Written by gentoolarp-shell's installer, which adds what Paludis asks for"
		echo "*/* X wayland"
		if ! has sys-apps/systemd; then
			echo "*/* -systemd -journald"
			echo "*/* PROVIDERS: -systemd -systemd-logind elogind eudev"
		fi
		echo "x11-libs/qtbase glib gui vulkan"
		echo "x11-libs/qtmultimedia qml ffmpeg pipewire pulseaudio vaapi"
		echo "media/pipewire alsa dbus"
		echo "media/ffmpeg vaapi"
		echo "media-sound/cava pipewire"
		echo "virtual/notification-daemon PROVIDERS: -notification-daemon quickshell"
		drivers="gallium-swrast"
		for g in $gpus; do
			case $g in
			amd) drivers="$drivers radeon" ;;
			intel) drivers="$drivers iris crocus" ;;
			nvidia) drivers="$drivers nouveau" ;;
			virtual) drivers="$drivers virtio-gpu vmware" ;;
			esac
		done
		echo "x11-dri/mesa llvm VIDEO_DRIVERS: $drivers"
		case " $gpus " in *" amd "* | *" nvidia "*) echo "x11-dri/mesa vaapi" ;; esac
	} >"$options.new"
	chmod 644 "$options.new"
	mv "$options.new" "$options"
}

install_packages() {
	mend_setuid
	say "Updating Exherbo's package lists"
	cave sync >>"$log" 2>&1 || say "Some lists couldn't be updated, going on with what is there"
	own_repository
	choose_options
	permit_power
	mend_elogind
	has sys-apps/systemd || packages="$packages sys-auth/elogind"
	for g in $gpus; do
		case $g in
		amd) folder=amdgpu ;;
		intel) folder=i915 ;;
		*) continue ;;
		esac
		has firmware/linux-firmware || [ -d "/lib/firmware/$folder" ] || packages="$packages firmware/linux-firmware"
	done
	case " $gpus " in *" intel "*) packages="$packages x11-drivers/intel-media-driver" ;; esac
	say "Working out what to install. Exherbo builds everything from source: on a small laptop that takes most of a day"
	if [ -n "${plan_only:-}" ]; then
		# shellcheck disable=SC2086
		python3 "$shell/install/cave.py" --lean --plan --now="x11-dri/mesa -vaapi" --now="sys-auth/elogind -polkit" $packages
		return
	fi
	# Mesa's video decoding needs libva, and that needs Mesa: the first one goes without
	has x11-libs/libva || python3 "$shell/install/cave.py" --lean --jobs="$jobs" --now="x11-dri/mesa -vaapi" x11-libs/libva
	# The same between elogind and polkit
	has sys-apps/systemd || has sys-auth/polkit || python3 "$shell/install/cave.py" --lean --jobs="$jobs" --now="sys-auth/elogind -polkit" sys-auth/polkit
	# Now with it. That one is only built again if its options changed, so not on the next run
	# shellcheck disable=SC2086
	python3 "$shell/install/cave.py" --lean --jobs="$jobs" x11-dri/mesa $packages
	mend_setuid
}
