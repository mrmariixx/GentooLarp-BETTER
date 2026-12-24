#!/bin/sh
# Puts Mrmariix's Hyprland, Alacritty and Fastfetch settings in ~/.config.
# Run it after the shell itself is installed (install.sh, one folder up).
# Whatever is there already is kept next to it as NAME.before-DATE.
set -eu
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
config=$HOME/.config
stamp=$(date +%Y%m%d-%H%M%S)-$$

[ -f "$config/quickshell/shell.qml" ] || {
	echo "The shell isn't in $config/quickshell yet. Run install.sh first" >&2
	exit 1
}
if [ "$(. /etc/os-release && echo "${ID:-}")" = raye ]; then
	echo "These need a Hyprland that reads hyprland.lua, and Raye's reads hyprland.conf. The shell works there without them" >&2
	exit 1
fi
for name in hypr alacritty fastfetch; do
	if [ -e "$config/$name" ] || [ -L "$config/$name" ]; then
		mv "$config/$name" "$config/$name.before-$stamp"
		echo "Your earlier $name settings are now $config/$name.before-$stamp"
	fi
	cp -R "$here/$name" "$config/$name"
done
cp "$config/quickshell/hypr/shell-settings-pre.lua" "$config/hypr/"
# the ones from before: keep them on top of these?
rm -f "${XDG_STATE_HOME:-$HOME/.local/state}/gentoolarp-shell/previous.json"
[ ! -f "$config/quickshell/previous.py" ] || python3 "$config/quickshell/previous.py" ask || echo "The shell asks about your earlier settings later on"
echo "Done. Log out and in again"
