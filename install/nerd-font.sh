# JetBrainsMono Nerd Font, which has the bar's icons, for the distributions that don't package it.
# From its authors, one version, checked against the sum they publish.
nerd_font() {
	version=v3.5.1 sum=04d5e8f903693f9dd13e16f867e994834e681eb3c72c0d337a770dcda09010cf
	fonts=/usr/share/fonts/gentoolarp-shell
	if [ -n "$(fc-list 'JetBrainsMono Nerd Font' 2>/dev/null)" ]; then return 0; fi
	if [ -n "$plan_only" ]; then
		say "To download: JetBrainsMono Nerd Font $version, from github.com/ryanoasis/nerd-fonts"
		return 0
	fi
	say "Downloading JetBrainsMono Nerd Font $version from github.com/ryanoasis/nerd-fonts"
	got=$(mktemp -d)
	if ! curl -fsSL "https://github.com/ryanoasis/nerd-fonts/releases/download/$version/JetBrainsMono.tar.xz" -o "$got/font.tar.xz" 2>>"$log"; then
		rm -rf "$got"
		fail "Couldn't download the font"
	fi
	if ! echo "$sum  $got/font.tar.xz" | sha256sum -c >>"$log" 2>&1; then
		rm -rf "$got"
		fail "The font isn't the file it should be, so it wasn't used"
	fi
	mkdir "$got/font"
	tar -xJf "$got/font.tar.xz" -C "$got/font" --no-same-owner
	mkdir -p "$fonts"
	install -m 644 "$got"/font/JetBrainsMonoNerdFont-*.ttf "$got/font/OFL.txt" "$fonts/"
	rm -rf "$got"
	fc-cache "$fonts" >>"$log" 2>&1 || true
}
