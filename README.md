# GentooLarp-BETTER

The GentooLarp desktop for Hyprland, made better and optimised by **[Mrmariix](https://github.com/mrmariixx)**.

It is [gentoolarp-shell](https://gitlab.com/gentoolarp-dev/gentoolarp-shell), a Quickshell desktop where one
bar turns into the app menu, the notifications, the screenshot editor and everything else, with the changes
below and my own Hyprland dotfiles on top.

![Every wallpaper at once, with Super+W](docs/screenshots/papers.jpg)

| | |
| --- | --- |
| ![Desktop](docs/screenshots/desktop.jpg) The bar and a live wallpaper | ![Infinite canvas](docs/screenshots/canvas.jpg) The infinite canvas, zoomed out |
| ![Themes](docs/screenshots/themes.jpg) Themes | ![Calendar](docs/screenshots/calendar.jpg) Calendar |
| ![Terminal](docs/screenshots/terminal.jpg) Alacritty and Fastfetch | |

## What is better

**New**

- **CachyOS and Arch**: the installer and the setup wizard work there too, with packages from the official
  repositories only, nothing from the AUR
- **Fedora** 44 and newer: the installer and the setup wizard work there too
- **Raye Linux** 3: the shell takes the place of Raye's taskbar in its own "Raye (Hyprland)" session, and one
  command brings Raye's desktop back
- **Wallpaper picker** on `Super+W`: every wallpaper at once, filtered by colour, live ones or favourites. The
  whole shell takes the colours of the one you choose
- **Search in the wallpaper picker**: just type. It knows names, colours and ordinary words in your language, and
  forgives typing mistakes
- **Volume panel**: click the speaker on the bar for the level, the outputs and inputs, and every app that plays
- **Wi-Fi panel**: click the Wi-Fi sign to see the networks around you and connect
- **Performance center**: what the computer and the shell use, the power profile, and switches for blur,
  animations and the live wallpaper
- **Your earlier settings**: the shell finds the Hyprland settings you had before and asks whether to keep them.
  You can change your mind later: logo > Earlier settings
- **Your language**: English, Italian, Spanish, French, German or Portuguese, chosen in the setup wizard
- **Paint**, a new transition between wallpapers
- The setup wizard notices other Quickshell desktops that are running and would get in the way
- Volume and brightness keys work on the lock screen

**Lighter**

- The bar takes about 80 MB instead of 135 (it used to need a second program for password prompts), and 1% of a
  core instead of 12% on a charging laptop where nothing plays. With sound it is 9% instead of 23%. Measured on
  one 1440p screen; yours will differ
- Panels are only loaded when you open them, and leave again 15 seconds after you close them
- A live wallpaper that is switched off is a picture, without the video player: about 65 MB instead of 110
- Live wallpapers made for bigger screens than yours are scaled down once, in the background, so there is less
  to decode every time
- The bar doesn't redraw for a silent or unchanged audio wave, and `cava` sleeps when nothing plays
- The clock works out the time once a minute, and its colon no longer keeps the blur behind the bar redrawing

**Fixed**

- A distribution logo that doesn't load falls back to the next one, instead of leaving a gap
- With a Hyprland built on Lua 5.5 the shell didn't know your shortcuts, so Settings couldn't list or move them

## Install

On CachyOS, Arch, Fedora, Raye Linux, Gentoo or Exherbo:

```sh
git clone https://github.com/mrmariixx/GentooLarp-BETTER.git
cd GentooLarp-BETTER
sh install.sh
```

It shows what it is going to do and asks before it starts. An existing `~/.config/quickshell` is renamed, not
overwritten. On CachyOS and Arch, update the system first with `sudo pacman -Syu`.

**Fedora** has no Hyprland, and its Quickshell is too old. Those two come from the Copr repository
[lionheartp/Hyprland](https://copr.fedorainfracloud.org/coprs/lionheartp/Hyprland), which the installer adds and
allows nothing else to come from. Silverblue, Kinoite, Bazzite and the like aren't supported.

**Raye Linux**: Quickshell comes from the PPA
[duxlabs/dux-repo](https://launchpad.net/~duxlabs/+archive/ubuntu/dux-repo), and nothing else does. Afterwards pick
**Raye (Hyprland)** on the login screen. Your settings are saved first, and Raye's own files stay as they are:

```sh
raye-hyprland-config dots off       # Raye's own desktop again, from the next login
raye-hyprland-config dots restore   # and your settings as they were before
```

Raye's Hyprland is 0.53, which reads `hyprland.conf` and not `hyprland.lua`. So the infinite canvas, my dotfiles, and
changing Hyprland's shortcuts in the wizard and Settings don't work there. Your own lines go at the end of
`~/.config/hypr/hyprland.conf`. The terminal is on `Super+Return`; the other keys are the ones in the
[manual](docs/gentoolarp-shell.md).

Both also get JetBrainsMono Nerd Font from [its authors](https://github.com/ryanoasis/nerd-fonts), as neither
packages it. I tried the installer and the shell on a clean Fedora 45 and on Raye 3's packages in a container, not yet
on a real computer.

### My dotfiles too (optional)

```sh
sh dotfiles/install.sh
```

This puts my Hyprland, Alacritty and Fastfetch settings in `~/.config`. Yours are kept next to them as
`NAME.before-DATE`. They need a Hyprland that reads `hyprland.lua` (tried with 0.57.2), and use `alacritty`,
`pavucontrol`, `nmtui` (NetworkManager), `playerctl`, `qt6ct` and `fastfetch`:

```sh
sudo pacman -S --needed alacritty pavucontrol networkmanager playerctl qt6ct fastfetch     # CachyOS, Arch
sudo dnf install alacritty pavucontrol NetworkManager-tui playerctl qt6ct fastfetch        # Fedora
```

The keyboard layout is `us`, and every screen runs at its own best mode at 100%. Change that in
`~/.config/hypr/config/settings.lua` and `monitors.lua`.

### Infinite canvas (optional)

Made by [sarodscommits](https://codeberg.org/sarodscommits/hyprland-infinite-canvas). Switch it on in the setup
wizard: logo > Settings > Shell > Setup wizard. It is downloaded and built there. Then `Super+Y` turns a
workspace into a canvas and back, and `Super+Space+Z`, `X` and `C` zoom out, in and back to normal. Panning and
zooming with the mouse (`Super+Alt`) needs your user in the `input` group, which lets every program you run
read the keyboard and mouse directly.

## Shortcuts in my dotfiles

| Keys | |
| --- | --- |
| Super+Space | App menu |
| Super+W | Wallpapers |
| Super+P | Themes |
| Super+C | Clipboard history |
| Super+Shift+N | Notifications |
| Super+S | Calendar |
| Super+I | Media controls |
| Super+G | Game mode |
| Super+L | Lock |
| Super+Return | Terminal |
| Super+B, Super+E | Browser, files |
| Super+N, Super+V | Wi-Fi, volume |
| Super+A | Performance center |
| Super+Q, Super+Escape | Close window |
| Super+F | Fullscreen |
| Super+Up, Super+Down | Maximize, back to normal |
| Super+Left, Super+Right | Snap to half of the screen |
| Super+Shift+F | Float |
| Super+D, Super+H, Super+M | Hide the window, press again to bring it back |
| Super+1 to 0 | Go to a workspace |
| Super+Ctrl+arrows | Move the window |
| Super+Shift+arrows | Resize the window |
| Print, Super+Shift+S | Screenshot |
| Super+Print | Whole screen, saved and copied |
| Super+R | Reload the shell |

Without my dotfiles the shell uses its own shortcuts. They are in the [manual](docs/gentoolarp-shell.md),
along with everything else about the shell.

## Credits

- **[Mrmariix](https://github.com/mrmariixx)**: this version, its changes and the dotfiles
- **[gentoolarp](https://gitlab.com/gentoolarp-dev)**: the original
  [gentoolarp-shell](https://gitlab.com/gentoolarp-dev/gentoolarp-shell). Its history is kept in this repository
- **[sarodscommits](https://codeberg.org/sarodscommits/hyprland-infinite-canvas)**: the optional infinite canvas

## License

GPL-2.0, like the original. See [LICENSE](LICENSE). Changed by Mrmariix in December 2026; the commits show
what changed in each file.
