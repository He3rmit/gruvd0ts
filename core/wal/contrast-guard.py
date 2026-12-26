#!/usr/bin/env python3
"""Pywal contrast guard + single Gruvbox Dark cold-boot fallback.

Runs after every `wal` invocation (and on cold boot when pywal has never run):

1. Loads ~/.cache/wal/colors.json (or the Gruvbox Dark fallback if missing/broken).
2. Raises the foreground to a minimum WCAG contrast (7.0) against the background,
   and the accent palette (color1..color15) to a 3.0 floor, while leaving the
   background and color0 untouched.
3. Re-emits consumers that must always exist:
   - ~/.cache/wal/colors.json
   - ~/.cache/wal/colors.lua
   - ~/.cache/wal/colors-rofi-dark.rasi
   - ~/.cache/wal/colors-kitty.conf
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
DEFAULT_CACHE = Path.home() / ".cache" / "wal"
DEFAULT_FALLBACK = SCRIPT_DIR / "fallbacks" / "gruvbox-dark.json"

MIN_FG_CONTRAST = 7.0
MIN_COLOR_CONTRAST = 3.0

COLOR_KEYS = [f"color{i}" for i in range(16)]


def _hex_to_rgb(hex_color: str) -> tuple[int, int, int]:
    value = hex_color.strip().lstrip("#")
    if len(value) != 6:
        raise ValueError(f"invalid hex color: {hex_color!r}")
    return tuple(int(value[i : i + 2], 16) for i in (0, 2, 4))


def _rgb_to_hex(rgb: tuple[int, int, int]) -> str:
    return "#{:02x}{:02x}{:02x}".format(*rgb)


def _luminance(hex_color: str) -> float:
    def channel(c: int) -> float:
        s = c / 255.0
        return s / 12.92 if s <= 0.03928 else ((s + 0.055) / 1.055) ** 2.4

    r, g, b = (channel(c) for c in _hex_to_rgb(hex_color))
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def contrast_ratio(fg: str, bg: str) -> float:
    l1, l2 = _luminance(fg), _luminance(bg)
    lighter, darker = max(l1, l2), min(l1, l2)
    return (lighter + 0.05) / (darker + 0.05)


def _blend(c1: str, c2: str, factor: float) -> str:
    r1, g1, b1 = _hex_to_rgb(c1)
    r2, g2, b2 = _hex_to_rgb(c2)
    return _rgb_to_hex(
        (
            round(r1 + (r2 - r1) * factor),
            round(g1 + (g2 - g1) * factor),
            round(b1 + (b2 - b1) * factor),
        )
    )


def ensure_contrast(color: str, bg: str, minimum: float) -> str:
    """Return `color`, lightened/darkened just enough to reach `minimum` vs `bg`."""
    color = _rgb_to_hex(_hex_to_rgb(color))
    if contrast_ratio(color, bg) >= minimum:
        return color
    target = "#ffffff" if _luminance(bg) < 0.5 else "#000000"
    for step in range(1, 101):
        candidate = _blend(color, target, step / 100.0)
        if contrast_ratio(candidate, bg) >= minimum:
            return candidate
    return target


def _load_fallback(path: Path) -> dict:
    with open(path, "r", encoding="utf-8") as fh:
        return json.load(fh)


def _load_colors(cache_json: Path, fallback: dict) -> dict:
    data: dict = {}
    if cache_json.is_file():
        try:
            loaded = json.loads(cache_json.read_text(encoding="utf-8"))
            if isinstance(loaded, dict):
                data = loaded
        except (OSError, json.JSONDecodeError):
            data = {}

    if not data:
        data = json.loads(json.dumps(fallback))

    data.setdefault("wallpaper", fallback.get("wallpaper", "None"))
    data.setdefault("alpha", fallback.get("alpha", "100"))
    data["special"] = {**fallback.get("special", {}), **data.get("special", {})}
    colors = data.get("colors", {})
    data["colors"] = {**fallback.get("colors", {}), **colors}
    return data


def guard_colors(data: dict) -> dict:
    special = data["special"]
    bg = _rgb_to_hex(_hex_to_rgb(special["background"]))
    special["background"] = bg
    special["foreground"] = ensure_contrast(special["foreground"], bg, MIN_FG_CONTRAST)
    special["cursor"] = ensure_contrast(special.get("cursor", special["foreground"]), bg, MIN_COLOR_CONTRAST)

    colors = data["colors"]
    for key in COLOR_KEYS:
        if key == "color0":
            # color0 mirrors the background; forcing contrast would change the base.
            colors[key] = _rgb_to_hex(_hex_to_rgb(colors[key]))
            continue
        colors[key] = ensure_contrast(colors[key], bg, MIN_COLOR_CONTRAST)
    return data


def _strip(hex_color: str) -> str:
    return _rgb_to_hex(_hex_to_rgb(hex_color)).lstrip("#")


def _rgb_csv(hex_color: str) -> str:
    return ",".join(str(c) for c in _hex_to_rgb(hex_color))


def render_lua(data: dict) -> str:
    special = data["special"]
    colors = data["colors"]
    lines = [
        "-- Pywal colors for Hyprland Lua",
        "local colors = {",
        f'    wallpaper = "{data["wallpaper"]}",',
        f'    alpha = "{data["alpha"]}",',
        "",
        "    special = {",
        f'        background = "0xff{_strip(special["background"])}",',
        f'        foreground = "0xff{_strip(special["foreground"])}",',
        f'        cursor = "0xff{_strip(special["cursor"])}",',
        "    },",
        "",
        "    colors = {",
    ]
    lines.extend(f'        {key} = "0xff{_strip(colors[key])}",' for key in COLOR_KEYS)
    lines.extend(
        [
            "    }",
            "}",
            "",
            "-- Populate global environment for easy migration compatibility",
            "for k, v in pairs(colors.colors) do",
            "    _G[k] = v",
            "end",
            "for k, v in pairs(colors.special) do",
            "    _G[k] = v",
            "end",
            "",
            "return colors",
            "",
        ]
    )
    return "\n".join(lines)


def render_kitty(data: dict) -> str:
    special = data["special"]
    colors = data["colors"]
    h = lambda c: c.lower()
    lines = [
        f"foreground   {h(special['foreground'])}",
        f"background   {h(special['background'])}",
        f"cursor       {h(special['cursor'])}",
        "",
    ]
    for i in range(8):
        lines.append(f"color{i:<8} {h(colors[f'color{i}'])}")
        lines.append(f"color{i + 8:<8} {h(colors[f'color{i + 8}'])}")
    lines.append("")
    return "\n".join(lines)


def render_rasi(data: dict) -> str:
    special = data["special"]
    colors = data["colors"]
    bg = special["background"].lower()
    fg = special["foreground"].lower()
    c1 = colors["color1"].lower()
    c2 = colors["color2"].lower()
    c3 = colors["color3"].lower()
    c6 = colors["color6"].lower()
    return f"""* {{
    active-background: {c2};
    active-foreground: @foreground;
    normal-background: @background;
    normal-foreground: @foreground;
    urgent-background: {c1};
    urgent-foreground: @foreground;

    alternate-active-background: @background;
    alternate-active-foreground: @foreground;
    alternate-normal-background: @background;
    alternate-normal-foreground: @foreground;
    alternate-urgent-background: @background;
    alternate-urgent-foreground: @foreground;

    selected-active-background: {c1};
    selected-active-foreground: @foreground;
    selected-normal-background: {c2};
    selected-normal-foreground: @foreground;
    selected-urgent-background: {c3};
    selected-urgent-foreground: @foreground;

    background-color: @background;
    background: {bg};
    foreground: {fg};
    border-color: {c2};
    spacing: 2;

    /* Dynamic Wallpaper-First Tokens */
    bg-base: rgba({_rgb_csv(bg)}, 0.90);
    bg-base-solid: {bg};
    bg-alt: rgba(255, 255, 255, 0.05);
    bg-selected: {c2};
    accent-color: {c2};
    accent-alt: {c6};
    border-accent: rgba({_rgb_csv(c2)}, 0.45);
}}

#window {{
    background-color: @background;
    border: 0;
    padding: 2.5ch;
}}

#mainbox {{
    border: 0;
    padding: 0;
}}

#message {{
    border: 2px 0px 0px;
    border-color: @border-color;
    padding: 1px;
}}

#textbox {{
    text-color: @foreground;
}}

#inputbar {{
    children:   [ prompt,textbox-prompt-colon,entry,case-indicator ];
}}

#textbox-prompt-colon {{
    expand: false;
    str: ":";
    margin: 0px 0.3em 0em 0em;
    text-color: @normal-foreground;
}}
"""


def apply_guard(cache_dir: Path, fallback_path: Path) -> dict:
    fallback = _load_fallback(fallback_path)
    data = _load_colors(cache_dir / "colors.json", fallback)
    data = guard_colors(data)

    cache_dir.mkdir(parents=True, exist_ok=True)
    (cache_dir / "colors.json").write_text(
        json.dumps(data, indent=4, ensure_ascii=False) + "\n", encoding="utf-8"
    )
    (cache_dir / "colors.lua").write_text(render_lua(data), encoding="utf-8")
    (cache_dir / "colors-rofi-dark.rasi").write_text(render_rasi(data), encoding="utf-8")
    (cache_dir / "colors-kitty.conf").write_text(render_kitty(data), encoding="utf-8")
    return data


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache-dir", default=str(DEFAULT_CACHE), help="Pywal cache directory")
    parser.add_argument("--fallback", default=str(DEFAULT_FALLBACK), help="Fallback theme JSON")
    args = parser.parse_args(argv)

    try:
        apply_guard(Path(args.cache_dir), Path(args.fallback))
    except Exception as exc:  # pragma: no cover - defensive; callers ignore failures
        print(f"[contrast-guard] error: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
