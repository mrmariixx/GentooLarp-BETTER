> The manual of [gentoolarp-shell](https://gitlab.com/gentoolarp-dev/gentoolarp-shell), adapted to this version.
> "I" below is its original author.

# CAUTION: THIS IS VIBECODED SLOP
this is _heavily_ AI assisted, almost everything except for the original status bar has been assisted with AI, this is therefore completely your responsibility to run. I'll be honest here: I have no idea what half of this code does, and therefore you need to run it with that info in mind, I run all of this code personally on my machines, but you can still expect a ton of issues. Thank you :)

## small note:
_this is a pre-release version and is therefore even more unstable / unreliable than the state I plan on getting it to in the future, running into issues is extremely likely and should be expected._

# gentoolarp-shell

A desktop shell for Hyprland, built with Quickshell, currently supports Gentoo and Exherbo officially, with ports for CachyOS, Arch, Fedora and Raye Linux (although you can try on anything of course, welcome to open source).
There is one big status bar, and
everything else grows out of it: the bar itself morphs into the app menu, the
notification centre, the screenshot editor and so on, then settles back.

## What's in it

- **Setup wizard** when starting it for the first time, you'll be greeted by an installer that will guide you through setting it up, this wizard can also be triggered from the settings panel after setup.
- **Infinite canvas** by [sarodscommits](https://codeberg.org/sarodscommits/hyprland-infinite-canvas), if you want it: an infinite canvas mode that'll let you freely pan and zoom. I have not commited anything to this project myself, full credits to my wife sarods2d
- **Bar**: workspaces, clock, system tray with an overflow folder, memory, CPU, temperature, battery and screen brightness, a live audio wave, microphone and notifications
- **App menu** with search, most used first
- **Volume**: the level, outputs and inputs, and a slider for every app that plays
- **Wi-Fi**: the networks around you, strongest nearest to the middle; click one to connect
- **Performance center**: processor, graphics, memory and temperature, what the shell itself uses, the power profile, and switches for the effects that cost the most
- **Earlier settings**: finds the Hyprland settings from before the shell and keeps the parts you want
- **Six languages**: English, Italian, Spanish, French, German and Portuguese
- **Notifications** with history, action buttons and do not disturb
- **Calendar** with marked days, notes and reminders (DeepSeek actually made this :O)
- **Media controls** for MPRIS players and mpd, with cover art and seeking
- **Clipboard history** with image previews
- **Screenshots**: pick a window, a monitor or a region, then crop, blur, draw and save or copy
- **Themes**: still or live wallpapers that recolour the whole shell, and an editor to make your own from any picture or video
- **Game mode**: no effects, and no bar behind a fullscreen game, while notifications, screenshots and the menus still open on top of the game
- **Settings** window for the shell and for Hyprland, including a shortcut editor
- **Lock screen** and **password prompt** (polkit) in _roughly_ the same style

## Installation

On CachyOS, Arch, Fedora, Raye Linux, Gentoo and Exherbo, should work even if you're on a TTY right after installing the OS:

    curl -fsSLO https://raw.githubusercontent.com/mrmariixx/GentooLarp-BETTER/main/install.sh
    sh install.sh

Run it as yourself or as root. It uses `doas`, `sudo` or `su`, whichever works, and asks for the
password once. As root on a system without users it makes one. It shows what it is about to do and
asks before it starts; `sh install.sh --plan` works out the whole list of packages without
installing any. If it stops halfway, run it again and it carries on.

It installs Hyprland, Quickshell, PipeWire, the fonts and everything below, switches on D-Bus and
elogind, puts the shell in `~/.config/quickshell` and, if there is no login screen, has the desktop
start when you log in on the first console (`--no-login` leaves that out). A `~/.config/quickshell`
that is there already is renamed, not overwritten. Restart, log in, and the setup wizard opens.
It handles OpenRC, dinit and systemd. The kernel is up to you, it needs a driver for your graphics
card. NVIDIA cards start on nouveau, since NVIDIA's own driver has to match your kernel.

**Gentoo**: Will use source based ebuilds by default, although the --binary flag will target binaries wherever possible.
It adds the `guru` and `hyproverlay` overlays with everything in them masked except what is needed.
What Portage wants changed goes to files called `gentoolarp-shell` in `/etc/portage/package.*`.

**CachyOS and Arch**: everything comes ready-made from the repositories you have, nothing from the AUR.
It doesn't
update the system by itself: if it says the package lists are out of date, run `sudo pacman -Syu` first.
On a login screen (SDDM) pick Hyprland there. Turn off any other shell that `hyprland.lua` starts
(waybar, Noctalia, DankMaterialShell...), the wizard says which ones are running.

**Fedora** (44 and newer, not the image-based ones): Hyprland and Quickshell come from the Copr repository
`lionheartp/Hyprland`, in `/etc/yum.repos.d/gentoolarp-shell-hyprland.repo`, which may bring in only those and
what they are made of. Everything else is Fedora's own. An `ffmpeg` from RPM Fusion that is there already stays.
NVIDIA's own driver is in RPM Fusion.

**Raye Linux** (3, made from Ubuntu 26.04): Quickshell comes from the PPA `duxlabs/dux-repo`, which may bring in
nothing else (`/etc/apt/preferences.d/gentoolarp-shell.pref`). The shell is used through Raye's own way to run
somebody else's setup: `raye-hyprland-config dots off` goes back to Raye's desktop, `dots restore` also puts your
settings back, and if Hyprland stops right after login Raye goes back by itself. Raye's cursor, keyboard,
screens, saved passwords and automatic lock carry over (`hypr/raye.conf`). Its Hyprland 0.53 reads
`hyprland.conf`: see below.

**Exherbo**: everything is built from source, around 260 packages on a new system. That took about two
hours on a fast 8-core desktop; expect most of a day on a laptop. It adds Exherbo's own repositories where needed, `mixi`, and
`::gentoolarp` from the `exherbo` folder here, which has Quickshell and a current Hyprland.
Options go to `/etc/paludis/options.conf.d/gentoolarp-shell.conf`. To get newer versions from
`::gentoolarp` after updating the shell, run the installer again. The stages of
December 2026 lack the setuid bits that `su`, `sudo` and `passwd` need; the installer puts them
back, but on such a system you have to run it as root.

### What it needs

The installer gets all of this. For other distributions:

- Hyprland with a Lua config (`hyprland.lua`). 0.53 and 0.54, which only read `hyprland.conf`, work without the infinite canvas and the shortcut editor; `prepare` writes a `hyprland.conf` that loads `hypr/gentoolarp-shell.conf`, or leaves yours alone and says what to add
- [Quickshell](https://quickshell.org/docs/guide/install-setup/) 0.3 or newer, with PipeWire, PAM, polkit and tray support
- Qt 6 Multimedia with its QML module, and the Qt 6 SVG plugin
- PipeWire and WirePlumber
- Python 3
- Fonts: JetBrainsMono Nerd Font (icons, clock) and Inter

These each add one feature, and the rest works without it:

| Program | For |
| --- | --- |
| `cava` | the audio wave |
| `cliphist`, `wl-clipboard`, `wtype` | clipboard history and pasting from it |
| `grim`, ImageMagick (`magick`) | screenshots |
| `ffmpeg` | theme previews, transitions, and matching colours to a wallpaper |
| `mpc` | controlling mpd |
| Pillow (Python) | small clipboard thumbnails |
| `jq` | bringing back windows parked in the tray |
| `git`, `g++`, `make`, `pkg-config`, Hyprland's headers, `python-evdev` | the infinite canvas |

### By hand

    git clone https://github.com/mrmariixx/GentooLarp-BETTER.git ~/.config/quickshell

If you already have a `~/.config/quickshell`, move it out of the way first.

Then, from within Hyprland:

    ~/.config/quickshell/setup.py prepare

Log out and in again, and the setup wizard opens. Stop other bars and notification
daemons (waybar, mako, dunst) first, since only one program can show notifications.

`prepare` adds the lines that load the shell to your `hyprland.lua`. The wizard sits beside
your desktop and shows what you pick right away; if you leave before Apply, it all goes back.
Apply copies your files to `~/.local/state/gentoolarp-shell` first, and puts them back if Hyprland
finds a mistake in the result. Open the wizard again from Settings > Shell > Setup wizard.

If your `hyprland.lua` already starts the shell itself, the wizard lists your own shortcuts
to change. What you turn off there that `hyprland.lua` starts (the lock at boot, the canvas,
clipboard history) is commented out, and comes back when you turn it on.

To do without the wizard, add this line to the end of `~/.config/hypr/hyprland.lua`
yourself. To only try the bar, run `qs`.

    dofile(os.getenv("HOME") .. "/.config/quickshell/hypr/gentoolarp-shell.lua")

### Infinite canvas

Made by [sarodscommits](https://codeberg.org/sarodscommits/hyprland-infinite-canvas) and not
part of this repository. The wizard's Fetch button downloads one tested version of it to
`~/.local/share/gentoolarp-shell/infinite-canvas`, applies `patches/infinite-canvas.patch` and builds
it, which takes a minute or two. It is built again after each Hyprland update. It needs Hyprland
0.57 with a Lua config. Its mouse gestures need your user in the `input` group. The wizard asks
for your password to do that, and programs you run can then read the keyboard and mouse
directly.

### Installing apps

The wizard can install a terminal, browser or file manager from a short list, and whatever the
infinite canvas or yin needs to build. This uses the distribution's package manager and
asks for your password. It works on CachyOS, Arch, Fedora, Raye Linux, Gentoo and Exherbo. On Exherbo options that are needed go to
`/etc/paludis/options.conf.d/gentoolarp-shell.conf`. On Gentoo, if a package needs
USE or keyword changes, the wizard says which and stops. It edits `/etc/portage` in two cases:

- a proprietary app (Chrome, Vivaldi) is marked as such, and accepting its terms is written to
  `package.license/gentoolarp-shell`
- `nvenc` or `vaapi` for ffmpeg and `wayland` for libva, when yin needs them, go to
  `package.use/gentoolarp-shell`

### Terminals

foot, kitty, Ghostty and Alacritty get the shell's look if they have no settings of their own
yet: font, padding, glass and the theme's colours, which change along with it. It is a file called
`gentoolarp-shell` next to their config, included from there. Take that line out and the shell leaves
the terminal alone. A config you already have is never changed.

### Brightness of external monitors

A laptop's own screen works right away. Most external monitors can be controlled
too (DDC/CI, sometimes a switch in the monitor's menu), but need your permission first.
The wizard can do this for you, or by hand:

As root (`doas` or `sudo`):

    doas cp ~/.config/quickshell/udev/70-gentoolarp-shell-brightness.rules /etc/udev/rules.d/
    doas modprobe i2c-dev
    doas udevadm control --reload
    doas udevadm trigger -c add -s i2c-dev

This lets programs run by whoever is logged in at the computer use the graphics
card's I2C buses. The dot appears on the bar a few seconds later. It needs
`elogind` or `systemd-logind`.

## Shortcuts

| Keys | |
| --- | --- |
| Super+D | App menu |
| Super+N | Notifications |
| Super+C | Clipboard history |
| Super+I | Media controls |
| Super+P | Themes |
| Super+W | Wallpapers |
| Super+Shift+V | Volume |
| Super+Shift+W | Wi-Fi |
| Super+Shift+P | Performance center |
| Print | Screenshot |
| Super+L | Lock |
| Super+G | Game mode |
| Volume and brightness keys | Change the level, with a big readout |

They can be changed in the wizard, or under logo > Settings > Keyboard & mouse > Keybinds.

The wizard can also set up shortcuts for windows:

| Keys | |
| --- | --- |
| Super+T, Super+B, Super+E | Terminal, browser, files |
| Super+Q, Super+Shift+Q | Close window, force quit |
| Super+F, Super+V, Super+J | Fullscreen, float, turn the split |
| Super+1 to 0, with Shift | Go to a workspace, take the window along |
| Super+arrows, with Shift | Focus, move the window |
| Super+drag, left or right | Move, resize |
| Super+M | Log out |
| Super+Y | Infinite canvas on or off |

On the bar:

- **Logo**: system info, app menu, settings, power
- **Clock**: calendar
- **Glowing dot**: scroll to change the brightness, click for the big readout
- **Volume wave**: scroll to change the volume, click for media controls; click the speaker for the volume panel, right-click it to mute
- **Wi-Fi sign**: the networks
- **Memory, CPU, temperature**: performance center
- **Bell**: click for do not disturb, right-click for the notification history
- **Tray icon**: click to open the app, right-click for its menu

## Settings

Logo > Settings > Shell has the language, the bar's monitor, number of workspaces, clock
format, readings, brightness, battery, scroll step, terminal, browser, file manager, locking and
turning the screens off when left alone, screenshots folder and logo. They are
kept in `~/.config/quickshell/config.json`, which you can also edit by hand;
`ShellConfig.qml` lists every option.

### Languages

The language is chosen on the first page of the setup wizard, and can be changed under Settings > Shell. Without
a choice the shell speaks the system's language, or English. To add one, copy `i18n/it.json` to `i18n/CODE.json`,
translate the right-hand side, and add the code to `all` in `Lang.qml`. `tools/lang` says what is missing.

### Earlier settings

The first time, the shell looks for the Hyprland settings you had before it (`hyprland.lua` or `hyprland.conf`,
in `hypr.before-...` folders too) and asks which parts to keep: screens, keyboard and mouse, shortcuts, look,
animations, window rules, environment and autostart. What you keep is active at once. Change it later under
logo > Earlier settings. The old files are only read, and a part that Hyprland reports errors in is left out.

### Performance center

Click the readings on the bar. The switches for blur, animations and the live wallpaper last until you turn
them back on. **Live wallpaper** off shows the video's first frame instead, without a video player.

### Hyprland

The other pages change Hyprland itself, live. They write their own file next to
your `hyprland.lua` and never rewrite yours; to load that file at login, the
window offers to add the lines for you.

## Updating and backups

Settings > Admin checks for updates and installs them, restarts the bar, shows
what's missing and keeps backups. It backs up before every update, and goes back
by itself if the new version won't start. The same from a terminal:

    ~/.config/quickshell/admin.py check
    ~/.config/quickshell/admin.py update

Updates need the folder to be a git clone, as in the installation above. If you
edited the shell's files, updating stops and leaves them alone.

## Themes

Settings > Themes, the wizard and Super+P all show the same themes. Three come with the shell.

**Your own** takes a picture or video, copies it, and works out matching colours from it. Then,
or later with the pencil, you can change them: take another colour from the wallpaper, build
everything around one accent, or set each part by itself. The shell wears the changes as you
make them; nothing is kept until Save. Changing a theme that came with the shell makes a copy.

Each one is a folder in `~/.config/themes` with a `colors.json` and a wallpaper, so they can
also be made, shared and edited by hand. From a terminal:

    ~/.config/quickshell/theme-picker/themes.py create ~/Pictures/hills.jpg
    ~/.config/quickshell/theme-picker/themes.py apply hills

### Wallpapers

Super+W shows them all. Type to search: a name, a colour, or a word such as "sea" or "night" in your language.
Ctrl+F marks a favourite, Ctrl+R jumps to one at random, and Ctrl+U or Esc clears the search.

The shell draws the wallpaper itself, still or video. Videos stop playing behind a fullscreen
window. Under "Shown by" you can choose something else:

- **[yin](https://github.com/SaverinOnRails/yin)** by SaverinOnRails (GPL 3), a separate
  player for live wallpapers, and the better choice: with the same 1440p video it took 2.1% of
  one core instead of 4.7%, and 191 MB of memory instead of 368. The wizard and Settings fetch
  one tested version, apply `patches/yin.patch` and build it in `~/.local/share/gentoolarp-shell/yin`.
  The patch makes it lighter, fixes colours and proportions, and lets it decode on NVIDIA cards
  through the driver's own CUDA, so NVIDIA's CUDA toolkit isn't needed. If something else is
  missing it is installed first; that can mean building ffmpeg again with `nvenc` or
  `vaapi`. If yin can't show something, the built-in player steps in.
- **Something else** leaves the wallpaper to you. This is also what happens by itself when
  another wallpaper program is running. To have it follow the theme, make an executable
  `~/.config/themes/on-switch`; it gets the theme's name and the path of its wallpaper:

      #!/bin/sh
      awww img "$2"

Only one program draws the wallpaper. When you pick Built-in or yin, the wizard comments out
the line in `hyprland.lua` that starts another one, and any that still runs is closed.

## Game mode

Super+G stops live wallpapers and turns off blur, shadows, gaps and animations. The bar stays on
the desktop and goes away while a window is fullscreen.
Notifications, screenshots, the app menu, clipboard, media controls and the volume readout still
work, over a fullscreen game too; in between, the shell draws nothing. Press it again to go back.
It lasts through a reload of Hyprland's config. `hypr/gamemode.lua` has what it changes. From
a script: `qs ipc call gamemode on`, `off` or `toggle`.

## Scripting

Every panel can be driven from outside, for example:

    qs ipc call launcher toggle
    qs ipc call notifications dnd
    qs ipc call brightness set 40
    qs ipc show        # lists everything

## If something is off

`qs log` shows what the shell has to say. A reading that is missing from the bar
means its sensor wasn't found; please open an issue with the output of
`grep . /sys/class/hwmon/hwmon*/name`.

No brightness dot on the bar? `qs ipc call brightness get` answers `no access` when the
permission above is missing, and `none` when no screen can be controlled.

## Licence

GPL 2.0, see `LICENSE`. The infinite canvas is sarodscommits' work
under the MIT licence, and `patches/infinite-canvas.patch` changes it under the same terms. yin is SaverinOnRails' work
under the GPL 3, and so is `patches/yin.patch`. The emoji in
`media/devil.png` is from Noto Emoji (SIL Open Font License 1.1). The Gentoo logo belongs to the Gentoo Foundation and is
used under its own [terms](https://www.gentoo.org/inside-gentoo/foundation/name-logo-guidelines.html).
The Exherbo zebrapig (`exherbo-logo.png`, `exherbo-zebrapig.png`) is © 2008 Ida Jensen, after a drawing by
Christel Dahlskjaer, under [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/); the first is cropped from it.
The packages in `exherbo/` started from ones by Exherbo's contributors, who are named in each file.


