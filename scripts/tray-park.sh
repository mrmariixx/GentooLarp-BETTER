#!/bin/sh
# Close-to-tray for apps that can't hide their own window on Wayland
# (they ignore the close request and have no way to unmap). Needs jq.
#
#   tray-park.sh park [address]   move the window (default: active) to the
#                                 hidden special:tray workspace
#   tray-park.sh unpark <id>      bring parked windows whose class matches the
#                                 tray item id back to the current workspace
#                                 and focus them (called by the bar's tray)
ws=special:tray

# A Lua config takes hl.dsp.* expressions, a hyprland.conf the classic words.
if hyprctl status 2>/dev/null | grep -q "configProvider: lua"; then
	move() { hyprctl dispatch "hl.dsp.window.move({ workspace = \"$1\", window = \"address:$2\", follow = false })" >/dev/null; }
	focus() { hyprctl dispatch "hl.dsp.focus({ window = \"address:$1\" })" >/dev/null; }
else
	move() { hyprctl dispatch movetoworkspacesilent "$1,address:$2" >/dev/null; }
	focus() { hyprctl dispatch focuswindow "address:$1" >/dev/null; }
fi

case "$1" in
park)
	addr=${2:-$(hyprctl activewindow -j | jq -r '.address // empty')}
	[ -n "$addr" ] || exit 0
	move "$ws" "$addr"
	;;
unpark)
	id=$(printf '%s' "$2" | tr '[:upper:]' '[:lower:]')
	[ -n "$id" ] || exit 0
	# a named workspace has a negative id, which would be taken as a relative number
	cur=$(hyprctl activeworkspace -j | jq -r 'if .id > 0 then .id else "name:" + .name end')
	hyprctl clients -j | jq -r --arg ws "$ws" --arg id "$id" \
		'.[] | select(.workspace.name == $ws and (.class | ascii_downcase) == $id) | .address' |
	while read -r addr; do
		move "$cur" "$addr"
		focus "$addr"
	done
	;;
*)
	echo "usage: $0 park [address] | unpark <tray-id>" >&2
	exit 1
	;;
esac
