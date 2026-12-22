"""Works out a theme's colours: from a wallpaper, or from one colour.

Everything happens in OKLCH (lightness, chroma, hue), where the same numbers look equally
light in every hue, so a blue theme is as readable as a yellow one.
"""
import math
import re
import subprocess


def _linear(v):
    return v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4


def _gamma(v):
    return 12.92 * v if v <= 0.0031308 else 1.055 * v ** (1 / 2.4) - 0.055


LINEAR = [_linear(n / 255) for n in range(256)]


def lch(r, g, b):
    """0..255 each -> lightness 0..1, chroma, hue in degrees."""
    r, g, b = LINEAR[r], LINEAR[g], LINEAR[b]
    l = (0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b) ** (1 / 3)
    m = (0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b) ** (1 / 3)
    s = (0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b) ** (1 / 3)
    a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
    b_ = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
    return 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s, math.hypot(a, b_), math.degrees(math.atan2(b_, a)) % 360


def _rgb(light, chroma, hue):
    a, b = chroma * math.cos(math.radians(hue)), chroma * math.sin(math.radians(hue))
    l = (light + 0.3963377774 * a + 0.2158037573 * b) ** 3
    m = (light - 0.1055613458 * a - 0.0638541728 * b) ** 3
    s = (light - 0.0894841775 * a - 1.2914855480 * b) ** 3
    return (4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
            -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
            -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)


def hex_of(light, chroma, hue):
    """The nearest colour a screen can show, keeping lightness and hue."""
    light = max(0, min(1, light))
    if any(v < -1e-4 or v > 1.0001 for v in _rgb(light, chroma, hue)):
        low, high = 0, chroma
        for _ in range(14):
            mid = (low + high) / 2
            if any(v < -1e-4 or v > 1.0001 for v in _rgb(light, mid, hue)):
                high = mid
            else:
                low = mid
        chroma = low
    return "#" + "".join(f"{round(255 * _gamma(max(0, min(1, v)))):02X}" for v in _rgb(light, chroma, hue))


def parse(text):
    text = text.lstrip("#")
    if not re.fullmatch(r"[0-9a-fA-F]{6}", text):
        raise ValueError("Not a colour: " + text)
    return lch(*bytes.fromhex(text))


def pixels(path, video):
    """A small version of the picture, or of a few moments of the video."""
    width, height = 96, 54
    out = b""
    for at in ("0", "4", "9") if video else (None,):
        seek = ["-ss", at] if at else []
        done = subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", *seek, "-i", str(path), "-frames:v", "1",
                               "-vf", f"scale={width}:{height}", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"],
                              capture_output=True, timeout=25)
        out += done.stdout[:width * height * 3]
    if not out:
        raise ValueError("Can't read this file")
    return [tuple(out[i:i + 3]) for i in range(0, len(out) - 2, 3)]


def accents(path, video):
    """Up to five colours that stand out in the wallpaper, the strongest first."""
    seen = [lch(*p) for p in pixels(path, video)]
    bins = [0.0] * 72
    for light, chroma, hue in seen:
        if chroma > 0.03 and 0.15 < light < 0.97:
            bins[int(hue / 5) % 72] += chroma
    smooth = [sum(bins[(n + d) % 72] * w for d, w in ((-2, 1), (-1, 2), (0, 3), (1, 2), (2, 1))) for n in range(72)]
    found, total = [], sum(smooth)
    for n in sorted(range(72), key=lambda n: -smooth[n]):
        if len(found) == 5 or not total or smooth[n] < total * 0.004:
            break
        if any(min((n - o) % 72, (o - n) % 72) < 6 for o in found):
            continue
        found.append(n)
    out = []
    for n in found:
        near = [(l, c) for l, c, h in seen if c > 0.03 and 0.15 < l < 0.97 and min((h / 5 - n - 0.5) % 72, (n + 0.5 - h / 5) % 72) < 2.5]
        near.sort(key=lambda e: -e[1])
        near = near[:max(1, len(near) // 3)]
        light, chroma = (sum(e[k] for e in near) / len(near) for k in (0, 1))
        out.append(hex_of(max(0.58, min(0.76, light)), max(0.09, min(0.18, chroma * 1.2)), n * 5 + 2.5))
    if len(out) < 5:        # and for a grey wallpaper
        out.append(hex_of(0.70, 0.012, (found[0] * 5 if found else 250)))
    return out


def colours(accent):
    """A whole theme around one colour."""
    light, chroma, hue = parse(accent)
    calm = min(1, chroma / 0.09)        # grey stays grey
    def c(l, k, turn=0):
        return hex_of(l, k * calm, hue + turn)
    def fixed(l, k, h):                 # colours that mean something keep their hue
        return hex_of(l, k, h)
    accent = "#" + accent.lstrip("#").upper()
    lifted = c(max(light, 0.72), max(chroma, 0.12))
    # a warning has to stand out from a theme of the same colour
    warn_hue = 88 if min((hue - 88) % 360, (88 - hue) % 360) > 25 else 65
    red, yellow = fixed(0.69, 0.18, 18), fixed(0.86, 0.15, warn_hue)
    text, soft = c(0.97, 0.014), c(0.86, 0.05)
    good, pill, sky = c(0.84, 0.10), c(0.80, 0.10), c(0.82, 0.09)
    dark, mid = c(0.34, 0.065), c(0.44, 0.09)
    terminal = [dark, red, good, yellow, c(0.72, 0.13, 20), c(0.75, 0.13, 55), c(0.80, 0.11, -30), c(0.95, 0.015),
                soft, fixed(0.77, 0.14, 18), c(0.90, 0.08), fixed(0.90, 0.11, warn_hue), c(0.80, 0.11, 20), c(0.82, 0.10, 55),
                c(0.87, 0.09, -30), c(0.98, 0.008)]
    return {
        "bg": mid, "bgDark": dark, "fg": c(0.95, 0.015), "muted": soft, "cyan": c(0.80, 0.11, -30), "purple": c(0.75, 0.13, 55),
        "red": red, "yellow": yellow, "blue": c(0.72, 0.13, 20), "teal": c(0.78, 0.11, -15), "gray": c(0.92, 0.02),
        "barAccent": accent, "glowPurple": accent, "textPrimary": text, "textSecondary": soft, "dividerColor": c(0.86, 0.07),
        "wsExists": c(0.88, 0.06), "skyBlue": sky, "darkText": c(0.20, 0.03), "critRed": fixed(0.65, 0.21, 18), "warnYellow": yellow,
        "goodGreen": good, "pillTeal": pill, "volumeBlue": c(0.80, 0.11), "mutedGray1": c(0.58, 0.06), "mutedGray2": c(0.70, 0.05),
        "hyprBorderActive": f"rgba({lifted[1:]}ff)", "hyprBorderInactive": f"rgba({c(0.58, 0.04)[1:]}aa)",
        "rmpcBg": c(0.27, 0.05), "rmpcAccent": lifted, "rmpcAccentLight": c(0.88, 0.07), "rmpcAccentBright": c(0.80, 0.13),
        "rmpcText": text, "rmpcMuted": c(0.70, 0.06), "rmpcTrack": c(0.36, 0.06), "rmpcDebug": c(0.70, 0.07),
        "rmpcGrad1": c(0.52, 0.10), "rmpcGrad2": lifted, "rmpcGrad3": c(0.90, 0.06),
        "hlAccent": lifted[1:], "hlTextLight": soft[1:], "hlTextMid": c(0.80, 0.09)[1:], "hlTextBright": c(0.84, 0.11)[1:],
        "hlInputText": text[1:], "nerdpElapsedBg": dark, "terminalPalette": terminal,
    }
