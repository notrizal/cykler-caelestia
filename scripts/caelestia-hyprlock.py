#!/usr/bin/env python3
"""Discover and generate Hyprlock themes synced with Caelestia's palette, fonts, and wallpaper."""

from __future__ import annotations

import argparse
import colorsys
import json
import os
import re
import shlex
import subprocess
import sys
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path

BUILTIN_ORDER = (
    "caelestia",
    "bento-dashboard",
    "macos-sequoia",
    "ios-depth",
    "sidebar-dock",
    "vinyl-spotlight",
    "editorial",
    "terminal-fetch",
    "minimal-glass",
    "corner-ambient",
)
DEFAULT_BUILTIN_ID = "caelestia"

IMAGE_EXTS = {".png", ".jpg", ".jpeg", ".webp", ".svg"}
RASTER_EXTS = {".png", ".jpg", ".jpeg", ".webp"}
SCRIPT_EXTS = {".sh", ".bash", ".zsh", ".fish", ".py", ".pl", ".rb", ".js"}

PREFERRED_PREVIEW_STEMS = (
    "preview",
    "screenshot",
    "showcase",
    "lockscreen",
    "lock",
    "cover",
    "thumb",
    "thumbnail",
)

AVATAR_HINT_NAMES = ("avatar", "face", "pfp", "profile")

DEPRECATED_KEYS_BY_SECTION = {
    "general": {"no_fade_in", "no_fade_out", "disable_loading_bar"},
    "input-field": {"fail_transition"},
    "label": {"outline_thickness", "dots_size", "dots_spacing", "dots_center"},
}

COLOR_KEYS = {
    "color",
    "outer_color",
    "inner_color",
    "font_color",
    "check_color",
    "fail_color",
    "capslock_color",
    "numlock_color",
    "bothlock_color",
    "shadow_color",
    "border_color",
}

FONT_KEYS = {"font_family"}

HYPRLOCK_RUNTIME_VARS = {
    "TIME",
    "TIME12",
    "USER",
    "DESC",
    "FAIL",
    "ATTEMPTS",
    "LAYOUT",
    "PROMPT",
    "PAMPROMPT",
    "PAMFAIL",
    "HOME",
    "XDG_CACHE_HOME",
    "XDG_CONFIG_HOME",
    "XDG_DATA_HOME",
}

DEFAULT_PALETTE = {
    "light": False,
    "m3surface": "#131318",
    "m3surfaceDim": "#131318",
    "m3surfaceBright": "#39383e",
    "m3surfaceContainerLowest": "#0e0e13",
    "m3surfaceContainerLow": "#1b1b20",
    "m3surfaceContainer": "#1f1f25",
    "m3surfaceContainerHigh": "#2a292f",
    "m3surfaceContainerHighest": "#35343a",
    "m3onSurface": "#e5e1e9",
    "m3onSurfaceVariant": "#c7c5d0",
    "m3outline": "#91909a",
    "m3outlineVariant": "#46464f",
    "m3primary": "#c3c1ff",
    "m3onPrimary": "#2b2962",
    "m3primaryContainer": "#42407a",
    "m3onPrimaryContainer": "#e2dfff",
    "m3secondary": "#c6c4dd",
    "m3onSecondary": "#2f2f42",
    "m3secondaryContainer": "#454559",
    "m3onSecondaryContainer": "#e2e0f9",
    "m3tertiary": "#e9b9d3",
    "m3onTertiary": "#46263a",
    "m3tertiaryContainer": "#5f3c51",
    "m3onTertiaryContainer": "#ffd8ec",
    "m3error": "#ffb4ab",
    "m3onError": "#690005",
    "m3errorContainer": "#93000a",
    "m3onErrorContainer": "#ffdad6",
    "m3scrim": "#000000",
    "m3shadow": "#000000",
    "m3inverseSurface": "#e5e1e9",
    "m3inverseOnSurface": "#303036",
    "m3inversePrimary": "#5a5893",
}


@dataclass
class ThemeEntry:
    id: str
    name: str
    description: str
    author: str
    source: str
    dir_path: Path
    config_path: Path
    preview_path: str


def clean_hex(value: str, fallback: str = "#808080") -> str:
    raw = str(value or "").strip().lstrip("#")
    if re.fullmatch(r"[0-9a-fA-F]{6}", raw):
        return raw.lower()
    if re.fullmatch(r"[0-9a-fA-F]{8}", raw):
        return raw[:6].lower()
    return fallback.lstrip("#").lower()


def hex_to_rgb01(hex6: str) -> tuple[float, float, float]:
    hex6 = clean_hex(hex6)
    return tuple(int(hex6[i : i + 2], 16) / 255.0 for i in (0, 2, 4))


def format_rgba(hex6: str, alpha_01: float = 1.0) -> str:
    a = max(0, min(255, round(alpha_01 * 255)))
    return f"rgba({clean_hex(hex6)}{a:02x})"


def build_palette(raw_json: str | None) -> dict[str, str | bool]:
    palette: dict[str, str | bool] = dict(DEFAULT_PALETTE)
    if raw_json:
        try:
            parsed = json.loads(raw_json)
            if isinstance(parsed, dict):
                for key, val in parsed.items():
                    if key == "light":
                        palette[key] = bool(val)
                    elif isinstance(val, str) and val.strip():
                        palette[key] = "#" + clean_hex(val)
        except json.JSONDecodeError:
            pass
    return palette


def resolve_avatar_path() -> str:
    home = Path.home()
    candidates = [
        home / ".face",
        home / ".face.icon",
        home / ".config" / "caelestia" / "avatar.png",
        home / ".config" / "caelestia" / "avatar.jpg",
    ]
    for cand in candidates:
        try:
            if not cand.is_file() or not os.access(cand, os.R_OK):
                continue
            with cand.open("rb") as fh:
                head = fh.read(32).lstrip()
            if not head or head.startswith((b"<svg", b"<?xml")):
                continue
            return str(cand.resolve())
        except OSError:
            continue
    return ""


def discover_config_in_dir(theme_dir: Path, meta: dict) -> Path | None:
    explicit = meta.get("config")
    if isinstance(explicit, str) and explicit.strip():
        cand = (theme_dir / explicit.strip()).resolve()
        if cand.is_file():
            return cand

    direct_candidates = [
        theme_dir / "hyprlock.conf",
        theme_dir / "hypr" / "hyprlock.conf",
        theme_dir / ".config" / "hypr" / "hyprlock.conf",
        theme_dir / "hyprlock" / "hyprlock.conf",
    ]
    for cand in direct_candidates:
        if cand.is_file():
            return cand.resolve()

    matches = sorted(
        (p for p in theme_dir.rglob("hyprlock.conf") if p.is_file()),
        key=lambda p: (len(p.relative_to(theme_dir).parts), str(p)),
    )
    if matches:
        return matches[0].resolve()

    top_confs = sorted(p for p in theme_dir.glob("*.conf") if p.is_file())
    if len(top_confs) == 1:
        return top_confs[0].resolve()
    return None


def discover_preview_in_dir(theme_dir: Path, meta: dict) -> str:
    explicit = meta.get("preview")
    if isinstance(explicit, str) and explicit.strip():
        cand = (theme_dir / explicit.strip()).resolve()
        if cand.is_file() and cand.suffix.lower() in IMAGE_EXTS:
            return str(cand)

    search_dirs = [
        theme_dir,
        theme_dir / "screenshots",
        theme_dir / "assets",
        theme_dir / "preview",
        theme_dir / "previews",
    ]
    for d in search_dirs:
        if not d.is_dir():
            continue
        for stem in PREFERRED_PREVIEW_STEMS:
            for ext in (".png", ".jpg", ".jpeg", ".webp", ".svg"):
                cand = d / f"{stem}{ext}"
                if cand.is_file():
                    return str(cand.resolve())

    all_images: list[Path] = []
    for p in sorted(theme_dir.rglob("*")):
        if not p.is_file() or p.suffix.lower() not in IMAGE_EXTS:
            continue
        if any(part.startswith(".") for part in p.relative_to(theme_dir).parts):
            continue
        all_images.append(p)

    if not all_images:
        return ""

    non_avatar = [
        p
        for p in all_images
        if not any(hint in p.stem.lower() for hint in AVATAR_HINT_NAMES)
    ]
    chosen = non_avatar[0] if non_avatar else all_images[0]
    return str(chosen.resolve())


def load_theme_entry(theme_dir: Path, source: str) -> ThemeEntry | None:
    if not theme_dir.is_dir():
        return None
    meta: dict = {}
    meta_file = theme_dir / "theme.json"
    if meta_file.is_file():
        try:
            loaded = json.loads(meta_file.read_text(encoding="utf-8"))
            if isinstance(loaded, dict):
                meta = loaded
        except (OSError, json.JSONDecodeError):
            meta = {}

    cfg = discover_config_in_dir(theme_dir, meta)
    if cfg is None:
        return None

    dirname = theme_dir.name
    if source == "builtin":
        theme_id = str(meta.get("id") or dirname)
    else:
        theme_id = f"user:{dirname}"

    name = str(meta.get("name") or dirname.replace("-", " ").replace("_", " ").title())
    description = str(
        meta.get("description")
        or ("User dotfiles theme" if source == "user" else "Built-in Hyprlock theme")
    )
    author = str(meta.get("author") or ("User" if source == "user" else "Caelestia"))
    preview = discover_preview_in_dir(theme_dir, meta)

    return ThemeEntry(
        id=theme_id,
        name=name,
        description=description,
        author=author,
        source=source,
        dir_path=theme_dir.resolve(),
        config_path=cfg,
        preview_path=preview,
    )


def discover_themes(builtin_dir: Path | None, user_dir: Path | None) -> list[ThemeEntry]:
    entries: list[ThemeEntry] = []

    if builtin_dir and builtin_dir.is_dir():
        seen_builtin: set[str] = set()
        for name in BUILTIN_ORDER:
            entry = load_theme_entry(builtin_dir / name, "builtin")
            if entry:
                entries.append(entry)
                seen_builtin.add(name)
        for sub in sorted(builtin_dir.iterdir()):
            if sub.name.startswith(".") or sub.name in seen_builtin:
                continue
            entry = load_theme_entry(sub, "builtin")
            if entry:
                entries.append(entry)

    if user_dir and user_dir.is_dir():
        for sub in sorted(user_dir.iterdir(), key=lambda p: p.name.lower()):
            if sub.name.startswith("."):
                continue
            entry = load_theme_entry(sub, "user")
            if entry:
                entries.append(entry)

    return entries


def find_theme(entries: list[ThemeEntry], requested_id: str) -> ThemeEntry | None:
    req = (requested_id or "").strip()
    if not req:
        req = DEFAULT_BUILTIN_ID
    for entry in entries:
        if entry.id == req:
            return entry
    # Allow matching user folder bare name (e.g. "my-dots" -> "user:my-dots") if not a built-in
    for entry in entries:
        if entry.source == "user" and entry.dir_path.name == req:
            return entry
    return None


def split_hypr_comment(line: str) -> tuple[str, str]:
    """Split a Hyprlang line into (code, comment), keeping '##' literal hashes."""
    i = 0
    in_quotes: str | None = None
    while i < len(line):
        ch = line[i]
        if ch in ('"', "'"):
            if in_quotes is None:
                in_quotes = ch
            elif in_quotes == ch and (i == 0 or line[i - 1] != "\\"):
                in_quotes = None
        elif ch == "#" and in_quotes is None:
            if i + 1 < len(line) and line[i + 1] == "#":
                i += 2
                continue
            return line[:i], line[i:]
        i += 1
    return line, ""


def check_brace_balance(text: str) -> bool:
    """Validate that braces balance cleanly outside comments and quoted strings."""
    depth = 0
    for line in text.splitlines():
        code, _ = split_hypr_comment(line)
        # Skip shell command strings where shell expansions might use braces
        if re.match(r"^\s*(?:text|reload_cmd|exec(?:-once)?)\s*=", code):
            continue
        in_quote: str | None = None
        for idx, ch in enumerate(code):
            if ch in ('"', "'") and (idx == 0 or code[idx - 1] != "\\"):
                if in_quote is None:
                    in_quote = ch
                elif in_quote == ch:
                    in_quote = None
            elif in_quote is None:
                if ch == "{":
                    depth += 1
                elif ch == "}":
                    depth -= 1
                    if depth < 0:
                        return False
    return depth == 0


def build_caelestia_vars(
    palette: dict[str, str | bool],
    wallpaper: str,
    avatar: str,
    font_body: str,
    font_clock: str,
    font_mono: str,
) -> dict[str, str]:
    vars_map: dict[str, str] = {}

    token_map = {
        "PRIMARY": "m3primary",
        "ON_PRIMARY": "m3onPrimary",
        "PRIMARY_CONTAINER": "m3primaryContainer",
        "ON_PRIMARY_CONTAINER": "m3onPrimaryContainer",
        "SECONDARY": "m3secondary",
        "ON_SECONDARY": "m3onSecondary",
        "SECONDARY_CONTAINER": "m3secondaryContainer",
        "ON_SECONDARY_CONTAINER": "m3onSecondaryContainer",
        "TERTIARY": "m3tertiary",
        "ON_TERTIARY": "m3onTertiary",
        "TERTIARY_CONTAINER": "m3tertiaryContainer",
        "ON_TERTIARY_CONTAINER": "m3onTertiaryContainer",
        "ERROR": "m3error",
        "ON_ERROR": "m3onError",
        "ERROR_CONTAINER": "m3errorContainer",
        "ON_ERROR_CONTAINER": "m3onErrorContainer",
        "SURFACE": "m3surface",
        "SURFACE_DIM": "m3surfaceDim",
        "SURFACE_BRIGHT": "m3surfaceBright",
        "SURFACE_CONTAINER_LOWEST": "m3surfaceContainerLowest",
        "SURFACE_CONTAINER_LOW": "m3surfaceContainerLow",
        "SURFACE_CONTAINER": "m3surfaceContainer",
        "SURFACE_CONTAINER_HIGH": "m3surfaceContainerHigh",
        "SURFACE_CONTAINER_HIGHEST": "m3surfaceContainerHighest",
        "ON_SURFACE": "m3onSurface",
        "ON_SURFACE_VARIANT": "m3onSurfaceVariant",
        "OUTLINE": "m3outline",
        "OUTLINE_VARIANT": "m3outlineVariant",
        "SCRIM": "m3scrim",
        "SHADOW": "m3shadow",
        "INVERSE_SURFACE": "m3inverseSurface",
        "INVERSE_ON_SURFACE": "m3inverseOnSurface",
        "INVERSE_PRIMARY": "m3inversePrimary",
    }

    alpha_variants = (
        "1A",
        "26",
        "33",
        "40",
        "4D",
        "55",
        "66",
        "73",
        "80",
        "99",
        "AA",
        "B8",
        "CC",
        "D8",
        "DD",
        "E6",
        "F2",
    )
    for env_name, pal_key in token_map.items():
        hex6 = clean_hex(str(palette.get(pal_key, "#808080")))
        vars_map[f"CAELESTIA_{env_name}"] = f"rgba({hex6}ff)"
        vars_map[f"CAELESTIA_{env_name}_HEX"] = hex6
        for alpha in alpha_variants:
            vars_map[f"CAELESTIA_{env_name}_ALPHA_{alpha}"] = f"rgba({hex6}{alpha.lower()})"

    vars_map["CAELESTIA_FONT"] = font_body or "Sans"
    vars_map["CAELESTIA_FONT_CLOCK"] = font_clock or font_body or "Sans"
    vars_map["CAELESTIA_FONT_MONO"] = font_mono or "Monospace"
    vars_map["CAELESTIA_WALLPAPER"] = wallpaper
    vars_map["CAELESTIA_AVATAR"] = avatar
    vars_map["CAELESTIA_WIDGET"] = f"python3 {shlex.quote(str(Path(__file__).resolve()))} widget"
    return vars_map


def resolve_local_file(raw_path: str, theme_dir: Path, prefer_script: bool = False) -> Path | None:
    cleaned = raw_path.strip().strip("\"'")
    if not cleaned:
        return None
    if cleaned in ("screenshot",):
        return None

    expanded = os.path.expandvars(os.path.expanduser(cleaned))
    p = Path(expanded)
    candidates: list[Path] = []
    if p.is_absolute():
        candidates.append(p)
        # Remap author's hardcoded ~/.config/... paths into the active theme folder by relative suffix or basename
        candidates.append(theme_dir / p.name)
        candidates.append(theme_dir / "scripts" / p.name)
        candidates.append(theme_dir / "assets" / p.name)
    else:
        candidates.append((theme_dir / p).resolve())
        candidates.append((theme_dir / p.name).resolve())
        candidates.append((theme_dir / "scripts" / p.name).resolve())
        candidates.append((theme_dir / "assets" / p.name).resolve())

    for cand in candidates:
        try:
            if cand.is_file():
                return cand.resolve()
        except OSError:
            continue

    # Final recursive basename lookup inside theme_dir
    target_name = Path(cleaned).name
    if target_name:
        for found in sorted(theme_dir.rglob(target_name)):
            if found.is_file():
                if prefer_script and found.suffix.lower() not in SCRIPT_EXTS and not os.access(found, os.X_OK):
                    continue
                return found.resolve()
    return None


def ensure_executable_if_inside_theme(file_path: Path, theme_dir: Path) -> None:
    try:
        resolved = file_path.resolve()
        resolved.relative_to(theme_dir.resolve())
    except (OSError, ValueError):
        return
    try:
        st = resolved.stat()
        needs_exec = resolved.suffix.lower() in SCRIPT_EXTS
        if not needs_exec:
            with resolved.open("rb") as fh:
                needs_exec = fh.read(2) == b"#!"
        if needs_exec and not (st.st_mode & 0o111):
            os.chmod(resolved, st.st_mode | 0o755)
    except OSError:
        pass


def expand_sources(
    conf_path: Path,
    theme_dir: Path,
    warnings: list[str],
    visited: set[Path] | None = None,
    depth: int = 0,
) -> list[str]:
    if visited is None:
        visited = set()
    resolved = conf_path.resolve()
    if resolved in visited or depth > 8:
        return []
    visited.add(resolved)

    try:
        lines = resolved.read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError as exc:
        warnings.append(f"Failed to read {resolved.name}: {exc}")
        return []

    output: list[str] = []
    source_re = re.compile(r"^\s*source\s*=\s*(.+?)\s*$")
    for line in lines:
        code, comment = split_hypr_comment(line)
        m = source_re.match(code)
        if not m:
            output.append(line)
            continue

        raw_target = m.group(1).strip()
        target_file = resolve_local_file(raw_target, conf_path.parent) or resolve_local_file(raw_target, theme_dir)
        if target_file and target_file.is_file():
            output.append(f"# [caelestia] inlined source: {raw_target}")
            output.extend(expand_sources(target_file, theme_dir, warnings, visited, depth + 1))
        else:
            warnings.append(f"Ignored missing source file: {raw_target}")
            output.append(f"# [caelestia] skipped missing source = {raw_target}{' ' + comment if comment else ''}".rstrip())

    return output


def parse_color_token(token: str) -> tuple[float, float, float, float] | None:
    """Parse a single Hyprlock color expression into normalized (r, g, b, a) in [0, 1]."""
    t = token.strip()
    if not t or t == "-1":
        return None

    m = re.fullmatch(r"rgb\(\s*([0-9a-fA-F]{6})\s*\)", t)
    if m:
        r, g, b = hex_to_rgb01(m.group(1))
        return (r, g, b, 1.0)

    m = re.fullmatch(r"rgba\(\s*([0-9a-fA-F]{8})\s*\)", t)
    if m:
        hx = m.group(1)
        r, g, b = hex_to_rgb01(hx[:6])
        a = int(hx[6:8], 16) / 255.0
        return (r, g, b, a)

    m = re.fullmatch(r"rgba\(\s*([0-9a-fA-F]{6})\s*\)", t)
    if m:
        r, g, b = hex_to_rgb01(m.group(1))
        return (r, g, b, 1.0)

    m = re.fullmatch(r"rgb\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*\)", t)
    if m:
        return (
            min(255, int(m.group(1))) / 255.0,
            min(255, int(m.group(2))) / 255.0,
            min(255, int(m.group(3))) / 255.0,
            1.0,
        )

    m = re.fullmatch(r"rgba\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*,\s*([0-9]*\.?[0-9]+)\s*\)", t)
    if m:
        a_val = float(m.group(4))
        if a_val > 1.0:
            a_val = min(255.0, a_val) / 255.0
        return (
            min(255, int(m.group(1))) / 255.0,
            min(255, int(m.group(2))) / 255.0,
            min(255, int(m.group(3))) / 255.0,
            max(0.0, min(1.0, a_val)),
        )

    m = re.fullmatch(r"0x([0-9a-fA-F]{8})", t)
    if m:
        hx = m.group(1)
        a = int(hx[0:2], 16) / 255.0
        r, g, b = hex_to_rgb01(hx[2:8])
        return (r, g, b, a)

    m = re.fullmatch(r"(?:#|##)([0-9a-fA-F]{6})", t)
    if m:
        r, g, b = hex_to_rgb01(m.group(1))
        return (r, g, b, 1.0)

    m = re.fullmatch(r"(?:#|##)([0-9a-fA-F]{8})", t)
    if m:
        hx = m.group(1)
        r, g, b = hex_to_rgb01(hx[:6])
        a = int(hx[6:8], 16) / 255.0
        return (r, g, b, a)

    return None


def map_color_to_palette(
    rgba: tuple[float, float, float, float],
    section: str,
    key: str,
    palette: dict[str, str | bool],
) -> str:
    r, g, b, a = rgba
    if a == 0.0:
        return format_rgba(str(palette["m3surface"]), 0.0)

    is_light = bool(palette.get("light", False))
    lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
    h, s, _v = colorsys.rgb_to_hsv(r, g, b)
    chroma = max(r, g, b) - min(r, g, b)
    is_chromatic = chroma >= 0.16 and s >= 0.25

    # Semantic key mappings preserve function (errors, success check, caps warning, shadow)
    if key == "fail_color":
        return format_rgba(str(palette["m3error"]), a)
    if key == "check_color":
        return format_rgba(str(palette["m3secondary"]), a)
    if key == "capslock_color":
        return format_rgba(str(palette["m3tertiary"]), a)
    if key in ("numlock_color", "bothlock_color"):
        return format_rgba(str(palette["m3secondary"]), a)
    if key == "shadow_color":
        return format_rgba(str(palette["m3scrim"]), a)

    if section == "background" and key == "color":
        return format_rgba(str(palette["m3surface"]), a)

    if key == "inner_color" and section == "input-field":
        token = "m3surfaceContainerLow" if is_light else "m3surfaceContainerHigh"
        return format_rgba(str(palette[token]), a)

    if key in ("outer_color", "border_color"):
        if is_chromatic:
            return format_rgba(str(palette["m3primary"]), a)
        token = "m3outline" if lum > 0.35 else "m3outlineVariant"
        return format_rgba(str(palette[token]), a)

    if key == "font_color" or (section == "label" and key == "color"):
        if is_chromatic:
            # Pick between primary / secondary / tertiary based on hue zone so multi-accent labels stay distinct
            if 0.08 <= h <= 0.30 or h >= 0.85:
                return format_rgba(str(palette["m3tertiary"]), a)
            if 0.30 < h < 0.55:
                return format_rgba(str(palette["m3secondary"]), a)
            return format_rgba(str(palette["m3primary"]), a)
        # Neutral text: preserve dark-on-light contrast (e.g. text inside bright accent badges)
        if not is_light:
            if lum >= 0.65:
                return format_rgba(str(palette["m3onSurface"]), a)
            if lum <= 0.18:
                return format_rgba(str(palette["m3onPrimary"]), a)
            return format_rgba(str(palette["m3onSurfaceVariant"]), a)
        if lum <= 0.25:
            return format_rgba(str(palette["m3onSurface"]), a)
        if lum >= 0.82:
            return format_rgba(str(palette["m3onPrimary"]), a)
        return format_rgba(str(palette["m3onSurfaceVariant"]), a)

    if section == "shape" and key == "color":
        if is_chromatic:
            return format_rgba(str(palette["m3primary"]), a)
        if lum <= 0.28 or lum >= 0.78:
            return format_rgba(str(palette["m3surfaceContainer"]), a)
        return format_rgba(str(palette["m3surfaceContainerHigh"]), a)

    if is_chromatic:
        return format_rgba(str(palette["m3primary"]), a)
    return format_rgba(str(palette["m3surfaceContainer"]), a)


def recolor_value(raw_val: str, section: str, key: str, palette: dict[str, str | bool]) -> str:
    stripped = raw_val.strip()
    if stripped == "-1":
        return stripped

    # Extract optional trailing gradient angle (e.g. "45deg")
    angle_match = re.search(r"\s+(-?\d+(?:\.\d+)?deg)\s*$", stripped)
    angle_suffix = f" {angle_match.group(1)}" if angle_match else ""
    body = stripped[: angle_match.start()] if angle_match else stripped

    # Tokenize single colors vs comma-less multi-stop gradients ("rgb(...) rgba(...)")
    token_re = re.compile(
        r"rgba?\([^)]*\)|0x[0-9a-fA-F]{8}|(?:##|#)[0-9a-fA-F]{6,8}"
    )
    matches = list(token_re.finditer(body))
    if not matches:
        return raw_val

    rebuilt: list[str] = []
    pos = 0
    for idx, m in enumerate(matches):
        rebuilt.append(body[pos : m.start()])
        parsed = parse_color_token(m.group(0))
        if parsed is None:
            rebuilt.append(m.group(0))
        else:
            # For multi-stop gradients, nudge secondary stop to secondary/tertiary for harmonious gradient
            if len(matches) >= 2 and idx >= 1 and key in ("outer_color", "border_color", "check_color"):
                alt_palette = dict(palette)
                alt_palette["m3primary"] = palette["m3tertiary"]
                rebuilt.append(map_color_to_palette(parsed, section, key, alt_palette))
            else:
                rebuilt.append(map_color_to_palette(parsed, section, key, palette))
        pos = m.end()
    rebuilt.append(body[pos:])
    return "".join(rebuilt).strip() + angle_suffix


def rewrite_command_scripts(cmd_text: str, theme_dir: Path, warnings: list[str]) -> str:
    """Resolve relative or hardcoded script paths inside cmd[...] or reload_cmd."""
    # Match quoted or unquoted path-like tokens ending with a script extension or inside ./scripts/...
    pattern = re.compile(r"""(['"]?)((?:\./|\.\./|~/|/|\$HOME/)[^\s'"`;|&>]+?\.(?:sh|bash|zsh|py|pl|rb))\1""")

    def _replace(match: re.Match[str]) -> str:
        quote = match.group(1)
        raw_path = match.group(2)
        resolved = resolve_local_file(raw_path, theme_dir, prefer_script=True)
        if resolved is None:
            return match.group(0)
        ensure_executable_if_inside_theme(resolved, theme_dir)
        escaped = str(resolved)
        if quote:
            return f"{quote}{escaped}{quote}"
        return shlex.quote(escaped) if " " in escaped else escaped

    updated = pattern.sub(_replace, cmd_text)

    # Also catch bare relative script invocations like `cmd[update:1000] scripts/battery.sh`
    bare_pattern = re.compile(r"""(?<!\S)((?:scripts|bin)/[^\s'"`;|&>]+?\.(?:sh|bash|zsh|py|pl|rb))""")

    def _replace_bare(match: re.Match[str]) -> str:
        raw_path = match.group(1)
        resolved = resolve_local_file(raw_path, theme_dir, prefer_script=True)
        if resolved is None:
            return match.group(0)
        ensure_executable_if_inside_theme(resolved, theme_dir)
        escaped = str(resolved)
        return shlex.quote(escaped) if " " in escaped else escaped

    return bare_pattern.sub(_replace_bare, updated)


def collect_user_variables(lines: list[str], caelestia_vars: dict[str, str]) -> dict[str, str]:
    """Collect $var = value declarations from top-level config lines and seed fallbacks."""
    vars_map: dict[str, str] = {}

    # Provide common fallback aliases so community themes stripped of pywal/matugen sources still parse safely
    fallback_aliases = {
        "background": caelestia_vars["CAELESTIA_SURFACE"],
        "bg": caelestia_vars["CAELESTIA_SURFACE"],
        "surface": caelestia_vars["CAELESTIA_SURFACE_CONTAINER"],
        "base": caelestia_vars["CAELESTIA_SURFACE"],
        "mantle": caelestia_vars["CAELESTIA_SURFACE_CONTAINER_LOW"],
        "crust": caelestia_vars["CAELESTIA_SURFACE_CONTAINER_LOWEST"],
        "foreground": caelestia_vars["CAELESTIA_ON_SURFACE"],
        "fg": caelestia_vars["CAELESTIA_ON_SURFACE"],
        "text": caelestia_vars["CAELESTIA_ON_SURFACE"],
        "text_color": caelestia_vars["CAELESTIA_ON_SURFACE"],
        "subtext": caelestia_vars["CAELESTIA_ON_SURFACE_VARIANT"],
        "subtext0": caelestia_vars["CAELESTIA_ON_SURFACE_VARIANT"],
        "subtext1": caelestia_vars["CAELESTIA_ON_SURFACE"],
        "primary": caelestia_vars["CAELESTIA_PRIMARY"],
        "accent": caelestia_vars["CAELESTIA_PRIMARY"],
        "secondary": caelestia_vars["CAELESTIA_SECONDARY"],
        "tertiary": caelestia_vars["CAELESTIA_TERTIARY"],
        "error": caelestia_vars["CAELESTIA_ERROR"],
        "red": caelestia_vars["CAELESTIA_ERROR"],
        "green": caelestia_vars["CAELESTIA_SECONDARY"],
        "yellow": caelestia_vars["CAELESTIA_TERTIARY"],
        "blue": caelestia_vars["CAELESTIA_PRIMARY"],
        "lavender": caelestia_vars["CAELESTIA_PRIMARY"],
        "mauve": caelestia_vars["CAELESTIA_TERTIARY"],
        "rosewater": caelestia_vars["CAELESTIA_PRIMARY"],
        "overlay0": caelestia_vars["CAELESTIA_OUTLINE"],
        "surface0": caelestia_vars["CAELESTIA_SURFACE_CONTAINER"],
        "surface1": caelestia_vars["CAELESTIA_SURFACE_CONTAINER_HIGH"],
        "font": caelestia_vars["CAELESTIA_FONT"],
        "font_family": caelestia_vars["CAELESTIA_FONT"],
        "wallpaper": caelestia_vars["CAELESTIA_WALLPAPER"],
        "image": caelestia_vars["CAELESTIA_WALLPAPER"],
        "avatar": caelestia_vars["CAELESTIA_AVATAR"],
    }
    for i in range(16):
        if i in (0, 8):
            fallback_aliases[f"color{i}"] = caelestia_vars["CAELESTIA_SURFACE"]
        elif i in (7, 15):
            fallback_aliases[f"color{i}"] = caelestia_vars["CAELESTIA_ON_SURFACE"]
        elif i in (1, 9):
            fallback_aliases[f"color{i}"] = caelestia_vars["CAELESTIA_ERROR"]
        elif i in (3, 11, 5, 13):
            fallback_aliases[f"color{i}"] = caelestia_vars["CAELESTIA_TERTIARY"]
        elif i in (2, 10, 6, 14):
            fallback_aliases[f"color{i}"] = caelestia_vars["CAELESTIA_SECONDARY"]
        else:
            fallback_aliases[f"color{i}"] = caelestia_vars["CAELESTIA_PRIMARY"]

    vars_map.update(fallback_aliases)
    vars_map.update(caelestia_vars)

    assign_re = re.compile(r"^\s*\$([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*?)\s*$")
    depth = 0
    for line in lines:
        code, _ = split_hypr_comment(line)
        if depth == 0:
            m = assign_re.match(code)
            if m:
                name, val = m.group(1), m.group(2)
                if not name.startswith("CAELESTIA_"):
                    vars_map[name] = val
        depth += code.count("{") - code.count("}")

    # Resolve nested references cleanly (bounded passes)
    var_ref_re = re.compile(r"\$([A-Za-z_][A-Za-z0-9_]*)")
    for _ in range(4):
        changed = False
        for k, v in list(vars_map.items()):
            def _sub(match: re.Match[str]) -> str:
                ref = match.group(1)
                if ref in HYPRLOCK_RUNTIME_VARS or ref == k:
                    return match.group(0)
                return vars_map.get(ref, match.group(0))

            new_v = var_ref_re.sub(_sub, v)
            if new_v != v:
                vars_map[k] = new_v
                changed = True
        if not changed:
            break

    return vars_map


def substitute_vars(
    value: str,
    vars_map: dict[str, str],
    key: str,
    caelestia_vars: dict[str, str],
    in_command: bool = False,
) -> str:
    # Always substitute CAELESTIA_* placeholders cleanly; for community $vars outside shell commands, expand safely
    var_ref_re = re.compile(r"\$([A-Za-z_][A-Za-z0-9_]*)")

    def _sub(match: re.Match[str]) -> str:
        name = match.group(1)
        if name in HYPRLOCK_RUNTIME_VARS:
            return match.group(0)
        if in_command and not name.startswith("CAELESTIA_"):
            return match.group(0)
        if name in vars_map:
            return vars_map[name]
        if not in_command:
            if key in COLOR_KEYS:
                return caelestia_vars["CAELESTIA_PRIMARY"]
            if key in FONT_KEYS:
                return caelestia_vars["CAELESTIA_FONT"]
            if key == "path":
                return caelestia_vars["CAELESTIA_WALLPAPER"]
        return match.group(0)

    return var_ref_re.sub(_sub, value)


ANIMATION_PRESETS: dict[str, list[str]] = {
    "expressive": [
        "",
        "# [caelestia] Material 3 Expressive animations",
        "animations {",
        "    enabled = true",
        "    bezier = caelestiaSpatial, 0.38, 1.21, 0.22, 1.00",
        "    bezier = caelestiaFastSpatial, 0.42, 1.67, 0.21, 0.90",
        "    bezier = caelestiaSlowEffects, 0.34, 0.88, 0.34, 1.00",
        "    bezier = caelestiaEmphDecel, 0.05, 0.70, 0.10, 1.00",
        "    animation = global, 1, 5, caelestiaEmphDecel",
        "    animation = fadeIn, 1, 6, caelestiaEmphDecel",
        "    animation = fadeOut, 1, 4.5, caelestiaSlowEffects",
        "    animation = inputFieldColors, 1, 5, caelestiaSlowEffects",
        "    animation = inputFieldFade, 1, 3.5, caelestiaSlowEffects",
        "    animation = inputFieldWidth, 1, 4.5, caelestiaSpatial",
        "    animation = inputFieldDots, 1, 2.8, caelestiaFastSpatial",
        "}",
    ],
    "snappy": [
        "",
        "# [caelestia] Snappy Material 3 animations",
        "animations {",
        "    enabled = true",
        "    bezier = caelestiaSpatial, 0.38, 1.21, 0.22, 1.00",
        "    bezier = caelestiaFastSpatial, 0.42, 1.67, 0.21, 0.90",
        "    bezier = caelestiaEmphDecel, 0.05, 0.70, 0.10, 1.00",
        "    animation = global, 1, 3, caelestiaEmphDecel",
        "    animation = fadeIn, 1, 3.2, caelestiaEmphDecel",
        "    animation = fadeOut, 1, 2.5, caelestiaEmphDecel",
        "    animation = inputFieldColors, 1, 3, caelestiaEmphDecel",
        "    animation = inputFieldFade, 1, 2.5, caelestiaEmphDecel",
        "    animation = inputFieldWidth, 1, 3, caelestiaSpatial",
        "    animation = inputFieldDots, 1, 1.8, caelestiaFastSpatial",
        "}",
    ],
}


def process_config_lines(
    raw_lines: list[str],
    entry: ThemeEntry,
    palette: dict[str, str | bool],
    caelestia_vars: dict[str, str],
    wallpaper: str,
    avatar: str,
    background_mode: str,
    sync_colours: bool,
    warnings: list[str],
    animation_preset: str = "expressive",
) -> str:
    vars_map = collect_user_variables(raw_lines, caelestia_vars)
    section_stack: list[str] = []
    out_lines: list[str] = []

    has_background = False
    has_input_field = False
    has_animations = False
    has_bg_path = False

    # First pass tracks multiline blocks cleanly; specifically inspect `image { ... }` blocks for missing static images
    block_open_re = re.compile(r"^\s*([A-Za-z][A-Za-z0-9_-]*)\s*\{\s*$")
    kv_re = re.compile(r"^(\s*)([A-Za-z_][A-Za-z0-9_-]*)(\s*=\s*)(.*)$")
    assign_re = re.compile(r"^(\s*)\$([A-Za-z_][A-Za-z0-9_]*)(\s*=\s*)(.*)$")

    i = 0
    while i < len(raw_lines):
        line = raw_lines[i]
        code, comment = split_hypr_comment(line)

        # Top-level `$var = ...` definition: expand `$CAELESTIA_*` if referenced, skip recoloring raw var lines here
        if not section_stack:
            am = assign_re.match(code)
            if am:
                indent, var_name, eq, rhs = am.groups()
                new_rhs = substitute_vars(rhs, vars_map, var_name.lower(), caelestia_vars, in_command=False)
                if sync_colours and parse_color_token(new_rhs) is not None and not var_name.startswith("CAELESTIA_"):
                    # Keep literal value substituted cleanly; property-level recoloring handles semantics accurately
                    pass
                out_lines.append(f"{indent}${var_name}{eq}{new_rhs}{(' ' + comment) if comment and new_rhs else comment}".rstrip())
                i += 1
                continue

        om = block_open_re.match(code)
        if om:
            sec_name = om.group(1)
            if sec_name == "animations" and not section_stack:
                has_animations = True
                if animation_preset in ("expressive", "snappy"):
                    block_lines: list[str] = [line]
                    depth = 1
                    j = i + 1
                    while j < len(raw_lines) and depth > 0:
                        bcode, _ = split_hypr_comment(raw_lines[j])
                        depth += bcode.count("{") - bcode.count("}")
                        block_lines.append(raw_lines[j])
                        j += 1
                    out_lines.append(f"# [caelestia] replaced animations block with preset '{animation_preset}':")
                    for bl in block_lines:
                        out_lines.append(f"# {bl}")
                    i = j
                    continue

            if sec_name == "image" and not section_stack:
                # Buffer full `image { ... }` block so we can disable it safely if static path is missing
                block_lines: list[str] = [line]
                depth = 1
                j = i + 1
                while j < len(raw_lines) and depth > 0:
                    bcode, _ = split_hypr_comment(raw_lines[j])
                    depth += bcode.count("{") - bcode.count("}")
                    block_lines.append(raw_lines[j])
                    j += 1

                block_path = ""
                raw_block_path = ""
                has_reload_cmd = False
                for bl in block_lines[1:-1]:
                    bc, _ = split_hypr_comment(bl)
                    kvm = kv_re.match(bc)
                    if kvm:
                        bkey = kvm.group(2)
                        bval = kvm.group(4).strip()
                        if bkey == "reload_cmd" and bval:
                            has_reload_cmd = True
                        elif bkey == "path":
                            raw_block_path = bval
                            block_path = substitute_vars(bval, vars_map, "path", caelestia_vars)

                resolved_img: Path | None = None
                if block_path:
                    resolved_img = resolve_local_file(block_path, entry.dir_path)
                    if resolved_img is None and any(h in block_path.lower() for h in AVATAR_HINT_NAMES) and avatar:
                        resolved_img = Path(avatar)

                if not has_reload_cmd and (not block_path or resolved_img is None):
                    if "$CAELESTIA_AVATAR" not in raw_block_path:
                        warnings.append(
                            f"Disabled static image widget with missing file: {block_path or '(empty path)'}"
                        )
                    out_lines.append("# [caelestia] disabled missing static image widget:")
                    for bl in block_lines:
                        out_lines.append(f"# {bl}")
                    i = j
                    continue

                # Process valid image block normally inside main loop by pushing section and falling through? Cleanest: process inline
                section_stack.append("image")
                out_lines.append(line)
                i += 1
                continue

            if sec_name == "background" and not section_stack:
                has_background = True
                has_bg_path = False
            elif sec_name == "input-field" and not section_stack:
                has_input_field = True
            section_stack.append(sec_name)
            out_lines.append(line)
            i += 1
            continue

        if re.match(r"^\s*\}\s*$", code):
            cur_sec = section_stack[-1] if section_stack else ""
            if cur_sec == "background" and not has_bg_path:
                bg_target = (
                    "screenshot"
                    if background_mode == "screenshot"
                    else wallpaper
                )
                if bg_target:
                    out_lines.append(f"    path = {bg_target}")
            if section_stack:
                section_stack.pop()
            out_lines.append(line)
            i += 1
            continue

        cur_sec = section_stack[-1] if section_stack else ""
        kvm = kv_re.match(code)
        if kvm:
            indent, key, eq, rhs = kvm.groups()
            if cur_sec in DEPRECATED_KEYS_BY_SECTION and key in DEPRECATED_KEYS_BY_SECTION[cur_sec]:
                warnings.append(f"Commented out deprecated Hyprlock option: {cur_sec}.{key}")
                out_lines.append(f"{indent}# [caelestia] removed deprecated option: {key}{eq}{rhs}".rstrip())
                i += 1
                continue

            rhs_stripped = rhs.strip()
            is_cmd = key == "reload_cmd" or (key == "text" and rhs_stripped.startswith("cmd["))

            if key in ("text", "reload_cmd"):
                rhs_expanded = substitute_vars(rhs_stripped, vars_map, key, caelestia_vars, in_command=True)
                rhs_expanded = rewrite_command_scripts(rhs_expanded, entry.dir_path, warnings)
            else:
                rhs_expanded = substitute_vars(rhs_stripped, vars_map, key, caelestia_vars, in_command=False)

            if cur_sec == "background" and key == "path":
                has_bg_path = True
                if background_mode == "screenshot":
                    rhs_expanded = "screenshot"
                elif background_mode == "wallpaper":
                    rhs_expanded = wallpaper
                else:
                    # Follow theme: keep 'screenshot' or an existing image file inside theme/user path; otherwise use Caelestia wallpaper
                    if rhs_expanded != "screenshot":
                        found_bg = resolve_local_file(rhs_expanded, entry.dir_path) if rhs_expanded else None
                        if found_bg and found_bg.suffix.lower() in RASTER_EXTS:
                            rhs_expanded = str(found_bg)
                        elif wallpaper:
                            rhs_expanded = wallpaper
                        else:
                            rhs_expanded = ""

            elif cur_sec == "image" and key == "path":
                if rhs_expanded:
                    found_img = resolve_local_file(rhs_expanded, entry.dir_path)
                    if found_img:
                        rhs_expanded = str(found_img)
                    elif any(h in rhs_expanded.lower() for h in AVATAR_HINT_NAMES) and avatar:
                        rhs_expanded = avatar

            elif key == "font_family" and sync_colours:
                if entry.source == "user" and (not rhs_expanded or "$font" in rhs_stripped):
                    rhs_expanded = caelestia_vars["CAELESTIA_FONT"]
                elif entry.source == "user" and rhs_expanded:
                    # Sync primary typography font cleanly while respecting explicit icon/nerd fonts
                    lower_f = rhs_expanded.lower()
                    if "nerd" not in lower_f and "mono" not in lower_f and "symbol" not in lower_f and "awesome" not in lower_f and "material" not in lower_f:
                        rhs_expanded = caelestia_vars["CAELESTIA_FONT"]

            # Preserve explicit Caelestia Material 3 token hierarchy on native themes;
            # only heuristically recolor external / community color literals.
            if sync_colours and key in COLOR_KEYS and "$CAELESTIA_" not in rhs_stripped:
                rhs_expanded = recolor_value(rhs_expanded, cur_sec, key, palette)

            if cur_sec == "general" and key == "immediate_render" and animation_preset in ("expressive", "snappy"):
                if rhs_expanded.strip().lower() in ("true", "1", "yes"):
                    rhs_expanded = "false"

            if cur_sec == "input-field" and animation_preset == "expressive" and sync_colours:
                prim_hex = caelestia_vars["CAELESTIA_PRIMARY_HEX"]
                sec_hex = caelestia_vars["CAELESTIA_SECONDARY_HEX"]
                tert_hex = caelestia_vars["CAELESTIA_TERTIARY_HEX"]
                out_hex = caelestia_vars["CAELESTIA_OUTLINE_HEX"]
                if key == "check_color" and rhs_expanded != "-1":
                    rhs_expanded = f"rgba({sec_hex}ff) rgba({prim_hex}ff) 120deg"
                elif key == "fail_color" and rhs_expanded != "-1":
                    rhs_expanded = f"rgba({caelestia_vars['CAELESTIA_ERROR_HEX']}ff) rgba({tert_hex}ff) 45deg"
                elif key == "capslock_color" and rhs_expanded != "-1":
                    rhs_expanded = f"rgba({tert_hex}ff) rgba({prim_hex}ff) 60deg"
                elif key == "outer_color" and rhs_expanded != "-1":
                    tok_m = re.match(r"^([^\s]+)", rhs_expanded.strip())
                    parsed_outer = parse_color_token(tok_m.group(1)) if tok_m else None
                    if parsed_outer is not None and parsed_outer[3] > 0.05:
                        a_byte = max(0, min(255, round(parsed_outer[3] * 255)))
                        rhs_expanded = f"rgba({prim_hex}{a_byte:02x}) rgba({out_hex}{a_byte:02x}) 45deg"

            suffix = f" {comment}" if comment else ""
            out_lines.append(f"{indent}{key}{eq}{rhs_expanded}{suffix}".rstrip())
            i += 1
            continue

        out_lines.append(line)
        i += 1

    if not has_background:
        warnings.append("Theme had no background block; injected Caelestia background.")
        bg_path_line = "screenshot" if background_mode == "screenshot" else wallpaper
        out_lines.extend(
            [
                "",
                "# [caelestia] injected missing background",
                "background {",
                "    monitor =",
                f"    path = {bg_path_line}",
                f"    color = {caelestia_vars['CAELESTIA_SURFACE']}",
                "    blur_passes = 3",
                "    blur_size = 6",
                "}",
            ]
        )

    if not has_input_field:
        warnings.append("Theme had no input-field block; injected fallback password input so you can unlock.")
        out_lines.extend(
            [
                "",
                "# [caelestia] injected fallback input-field so the session can always be unlocked",
                "input-field {",
                "    monitor =",
                "    size = 320, 50",
                "    outline_thickness = 2",
                f"    outer_color = {caelestia_vars['CAELESTIA_OUTLINE']}",
                f"    inner_color = {caelestia_vars['CAELESTIA_SURFACE_CONTAINER_HIGH']}",
                f"    font_color = {caelestia_vars['CAELESTIA_ON_SURFACE']}",
                f"    font_family = {caelestia_vars['CAELESTIA_FONT']}",
                f"    check_color = {caelestia_vars['CAELESTIA_SECONDARY']}",
                f"    fail_color = {caelestia_vars['CAELESTIA_ERROR']}",
                f"    capslock_color = {caelestia_vars['CAELESTIA_TERTIARY']}",
                "    rounding = 25",
                "    placeholder_text = Enter password...",
                "    position = 0, -110",
                "    halign = center",
                "    valign = center",
                "}",
            ]
        )

    if animation_preset in ("expressive", "snappy"):
        out_lines.extend(ANIMATION_PRESETS[animation_preset])
    elif not has_animations:
        out_lines.extend(ANIMATION_PRESETS["expressive"])

    header = [
        "# Generated automatically by Caelestia (do not edit manually)",
        f"# Theme: {entry.name} ({entry.id})",
        "",
    ]
    return "\n".join(header + out_lines) + "\n"


def atomic_write(target: Path, content: str) -> None:
    target.parent.mkdir(parents=True, exist_ok=True)
    tmp = target.parent / f".{target.name}.tmp.{os.getpid()}"
    tmp.write_text(content, encoding="utf-8")
    os.replace(tmp, target)


def cmd_list(args: argparse.Namespace) -> int:
    builtin_dir = Path(os.path.expanduser(args.builtin_dir)) if args.builtin_dir else None
    user_dir = Path(os.path.expanduser(args.user_dir)) if args.user_dir else None
    if user_dir:
        try:
            user_dir.mkdir(parents=True, exist_ok=True)
        except OSError:
            pass

    entries = discover_themes(builtin_dir, user_dir)
    payload = {
        "themes": [
            {
                "id": e.id,
                "name": e.name,
                "description": e.description,
                "author": e.author,
                "source": e.source,
                "dir": str(e.dir_path),
                "configPath": str(e.config_path),
                "previewPath": e.preview_path,
            }
            for e in entries
        ]
    }
    print(json.dumps(payload))
    return 0


def cmd_generate(args: argparse.Namespace) -> int:
    builtin_dir = Path(os.path.expanduser(args.builtin_dir)) if args.builtin_dir else None
    user_dir = Path(os.path.expanduser(args.user_dir)) if args.user_dir else None
    output_path = Path(os.path.expanduser(args.output))

    entries = discover_themes(builtin_dir, user_dir)
    if not entries:
        print(json.dumps({"ok": False, "error": "No Hyprlock themes available", "warnings": []}))
        return 1

    palette = build_palette(args.palette_json)
    wallpaper = ""
    if args.wallpaper:
        wp = Path(os.path.expanduser(args.wallpaper))
        if wp.is_file() and wp.suffix.lower() in RASTER_EXTS:
            wallpaper = str(wp.resolve())
    avatar = resolve_avatar_path()

    caelestia_vars = build_caelestia_vars(
        palette=palette,
        wallpaper=wallpaper,
        avatar=avatar,
        font_body=args.font or "Sans",
        font_clock=args.font_clock or args.font or "Sans",
        font_mono=args.font_mono or "Monospace",
    )

    warnings: list[str] = []
    error_msg = ""
    fell_back = False

    selected = find_theme(entries, args.theme)
    if selected is None:
        warnings.append(f"Theme '{args.theme}' was not found; falling back to Caelestia Material.")
        selected = find_theme(entries, DEFAULT_BUILTIN_ID) or entries[0]
        fell_back = True

    def _compile_entry(target_entry: ThemeEntry) -> tuple[str | None, list[str]]:
        local_warnings: list[str] = []
        raw_lines = expand_sources(target_entry.config_path, target_entry.dir_path, local_warnings)
        if not raw_lines:
            local_warnings.append(f"Theme '{target_entry.name}' produced an empty config.")
            return None, local_warnings
        if not check_brace_balance("\n".join(raw_lines)):
            local_warnings.append(f"Theme '{target_entry.name}' has unbalanced '{{}}' braces.")
            return None, local_warnings

        rendered = process_config_lines(
            raw_lines=raw_lines,
            entry=target_entry,
            palette=palette,
            caelestia_vars=caelestia_vars,
            wallpaper=wallpaper,
            avatar=avatar,
            background_mode=args.background_mode,
            sync_colours=bool(args.sync_colours),
            warnings=local_warnings,
            animation_preset=args.animation_preset,
        )
        if not check_brace_balance(rendered):
            local_warnings.append(f"Generated output for '{target_entry.name}' failed brace validation.")
            return None, local_warnings
        return rendered, local_warnings

    rendered_text, entry_warnings = _compile_entry(selected)
    warnings.extend(entry_warnings)

    if rendered_text is None:
        error_msg = f"Failed to generate valid Hyprlock config from '{selected.name}'; fell back to Caelestia Material."
        warnings.append(error_msg)
        fallback_entry = find_theme(entries, DEFAULT_BUILTIN_ID) or entries[0]
        if fallback_entry.id != selected.id:
            selected = fallback_entry
            fell_back = True
            rendered_text, fb_warnings = _compile_entry(fallback_entry)
            warnings.extend(fb_warnings)

    if rendered_text is None:
        print(
            json.dumps(
                {
                    "ok": False,
                    "error": error_msg or "Failed to generate Hyprlock config",
                    "warnings": warnings,
                }
            )
        )
        return 1

    atomic_write(output_path, rendered_text)
    print(
        json.dumps(
            {
                "ok": True,
                "themeId": selected.id,
                "themeName": selected.name,
                "themeDir": str(selected.dir_path),
                "outputPath": str(output_path.resolve()),
                "fellBack": fell_back,
                "warnings": warnings,
                "error": error_msg,
            }
        )
    )
    return 0


def _trunc(text: str, limit: int) -> str:
    clean = " ".join(str(text or "").split())
    if len(clean) <= limit:
        return clean
    return clean[: max(1, limit - 1)].rstrip() + "…"


def _dbus_env() -> dict[str, str]:
    env = dict(os.environ)
    uid = os.getuid()
    runtime = env.get("XDG_RUNTIME_DIR") or f"/run/user/{uid}"
    env.setdefault("XDG_RUNTIME_DIR", runtime)
    if not env.get("DBUS_SESSION_BUS_ADDRESS"):
        bus = Path(runtime) / "bus"
        if bus.exists():
            env["DBUS_SESSION_BUS_ADDRESS"] = f"unix:path={bus}"
    return env


def _busctl_json(args: list[str], env: dict[str, str], timeout: float = 0.45) -> dict | None:
    try:
        proc = subprocess.run(
            ["busctl", "--user", "--json=short", *args],
            capture_output=True,
            text=True,
            timeout=timeout,
            env=env,
        )
        if proc.returncode != 0 or not proc.stdout.strip():
            return None
        parsed = json.loads(proc.stdout)
        return parsed if isinstance(parsed, dict) else None
    except (OSError, subprocess.SubprocessError, json.JSONDecodeError):
        return None


def _query_mpris() -> tuple[str, str, str]:
    env = _dbus_env()
    try:
        proc = subprocess.run(
            ["busctl", "--user", "list", "--no-legend"],
            capture_output=True,
            text=True,
            timeout=0.45,
            env=env,
        )
    except (OSError, subprocess.SubprocessError):
        return ("", "", "")

    if proc.returncode != 0:
        return ("", "", "")

    services = []
    for line in proc.stdout.splitlines():
        parts = line.split()
        if parts and parts[0].startswith("org.mpris.MediaPlayer2."):
            services.append(parts[0])

    if not services:
        return ("", "", "")

    preferred = ("spotify", "cider", "youtube", "mpd", "vlc", "mpv", "strawberry", "elisa")
    services.sort(key=lambda s: (0 if any(p in s.lower() for p in preferred) else 1, s))

    best: tuple[str, str, str] | None = None
    for svc in services[:6]:
        st_obj = _busctl_json(
            ["get-property", svc, "/org/mpris/MediaPlayer2", "org.mpris.MediaPlayer2.Player", "PlaybackStatus"],
            env,
        )
        status = str(st_obj.get("data", "")) if st_obj else ""
        if status not in ("Playing", "Paused"):
            continue

        meta_obj = _busctl_json(
            ["get-property", svc, "/org/mpris/MediaPlayer2", "org.mpris.MediaPlayer2.Player", "Metadata"],
            env,
        )
        data = meta_obj.get("data", {}) if meta_obj else {}
        if not isinstance(data, dict):
            continue

        title_entry = data.get("xesam:title")
        title = str(title_entry.get("data", "")) if isinstance(title_entry, dict) else ""
        if not title:
            continue

        artist = ""
        artist_entry = data.get("xesam:artist")
        if isinstance(artist_entry, dict):
            raw_artists = artist_entry.get("data")
            if isinstance(raw_artists, list):
                artist = ", ".join(str(a) for a in raw_artists if a)
            elif isinstance(raw_artists, str):
                artist = raw_artists

        candidate = (status, title.strip(), artist.strip())
        if status == "Playing":
            return candidate
        if best is None:
            best = candidate

    return best or ("", "", "")


def _read_battery() -> str:
    ps_root = Path("/sys/class/power_supply")
    if not ps_root.is_dir():
        return ""
    for bat in sorted(ps_root.glob("BAT*")):
        try:
            cap = int((bat / "capacity").read_text(encoding="utf-8").strip())
            status = (bat / "status").read_text(encoding="utf-8").strip()
            charging = status in ("Charging", "Full")
            icon = "\U000f0084" if charging else "\U000f0079"
            return f"{icon} {cap}%"
        except (OSError, ValueError):
            continue
    return ""


def _read_uptime() -> str:
    try:
        secs = int(float(Path("/proc/uptime").read_text(encoding="utf-8").split()[0]))
        days, rem = divmod(secs, 86400)
        hours, rem = divmod(rem, 3600)
        mins = rem // 60
        if days > 0:
            return f"up {days}d {hours}h"
        if hours > 0:
            return f"up {hours}h {mins}m"
        return f"up {mins}m"
    except (OSError, ValueError, IndexError):
        return ""


def _read_sysinfo() -> str:
    ram_pct = 0
    cpu_pct = 0
    try:
        meminfo = {}
        for line in Path("/proc/meminfo").read_text(encoding="utf-8").splitlines():
            k, _, rest = line.partition(":")
            parts = rest.strip().split()
            if parts:
                meminfo[k] = int(parts[0])
        total = meminfo.get("MemTotal", 0)
        avail = meminfo.get("MemAvailable", meminfo.get("MemFree", 0))
        if total > 0:
            ram_pct = max(0, min(100, round(((total - avail) / total) * 100)))
    except (OSError, ValueError):
        pass

    try:
        load1 = float(Path("/proc/loadavg").read_text(encoding="utf-8").split()[0])
        cores = os.cpu_count() or 1
        cpu_pct = max(0, min(100, round((load1 / cores) * 100)))
    except (OSError, ValueError, IndexError):
        pass

    return f"CPU {cpu_pct}% · RAM {ram_pct}%"


def _read_kernel() -> str:
    distro = "Linux"
    try:
        for line in Path("/etc/os-release").read_text(encoding="utf-8").splitlines():
            if line.startswith("NAME="):
                distro = line.split("=", 1)[1].strip().strip("\"'")
                break
    except OSError:
        pass
    rel = os.uname().release.split("-", 1)[0]
    return f"{distro} · {rel}"


def cmd_widget(args: argparse.Namespace) -> int:
    kind = args.kind
    out = ""
    try:
        if kind == "greeting":
            hour = datetime.now().hour
            user = os.getenv("USER") or "user"
            if 5 <= hour < 12:
                out = f"Good morning, {user}"
            elif 12 <= hour < 17:
                out = f"Good afternoon, {user}"
            elif 17 <= hour < 21:
                out = f"Good evening, {user}"
            else:
                out = f"Good night, {user}"
        elif kind == "battery":
            out = _read_battery()
        elif kind == "music":
            status, title, artist = _query_mpris()
            if title:
                icon = "\U000f0388" if status == "Playing" else "\U000f03e4"
                label = f"{title} — {artist}" if artist else title
                out = f"{icon} {_trunc(label, 42)}"
        elif kind == "music-title":
            _, title, _ = _query_mpris()
            out = _trunc(title, 28) if title else "No media playing"
        elif kind == "music-artist":
            _, title, artist = _query_mpris()
            if title:
                out = _trunc(artist or "Playing on MPRIS", 30)
            else:
                out = "Ready when you are"
        elif kind == "music-status":
            status, title, _ = _query_mpris()
            if title and status == "Playing":
                out = "NOW PLAYING"
            elif title and status == "Paused":
                out = "PAUSED"
            else:
                out = "STANDBY"
        elif kind == "uptime":
            out = _read_uptime()
        elif kind == "sysinfo":
            out = _read_sysinfo()
        elif kind == "kernel":
            out = _read_kernel()
        elif kind == "host":
            user = os.getenv("USER") or "user"
            node = os.uname().nodename or "hyprland"
            out = f"{user}@{node}"
    except Exception:
        out = ""

    print(out)
    return 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="Caelestia Hyprlock theme helper")
    sub = parser.add_subparsers(dest="command", required=True)

    list_p = sub.add_parser("list", help="List available built-in and user Hyprlock themes")
    list_p.add_argument("--builtin-dir", default="", help="Path to built-in themes directory")
    list_p.add_argument("--user-dir", default="~/.config/caelestia/hyprlock-themes", help="Path to user themes directory")

    gen_p = sub.add_parser("generate", help="Generate ~/.cache/caelestia/hyprlock.conf")
    gen_p.add_argument("--theme", default=DEFAULT_BUILTIN_ID, help="Selected theme id")
    gen_p.add_argument("--builtin-dir", default="", help="Path to built-in themes directory")
    gen_p.add_argument("--user-dir", default="~/.config/caelestia/hyprlock-themes", help="Path to user themes directory")
    gen_p.add_argument("--output", required=True, help="Output hyprlock.conf file path")
    gen_p.add_argument("--wallpaper", default="", help="Active Caelestia wallpaper image path")
    gen_p.add_argument(
        "--background-mode",
        choices=("follow", "wallpaper", "screenshot"),
        default="follow",
        help="Background image mode",
    )
    gen_p.add_argument(
        "--animation-preset",
        choices=("expressive", "snappy", "theme"),
        default="expressive",
        help="Animation curves preset",
    )
    gen_p.add_argument("--sync-colours", type=int, choices=(0, 1), default=1, help="Recolour with Caelestia palette")
    gen_p.add_argument("--font", default="Sans", help="Primary body font family")
    gen_p.add_argument("--font-clock", default="Sans", help="Clock font family")
    gen_p.add_argument("--font-mono", default="Monospace", help="Monospace font family")
    gen_p.add_argument("--palette-json", default="{}", help="JSON map of Caelestia Material 3 colours")

    widget_p = sub.add_parser("widget", help="Print live status text for Hyprlock labels")
    widget_p.add_argument(
        "kind",
        choices=(
            "greeting",
            "battery",
            "music",
            "music-title",
            "music-artist",
            "music-status",
            "uptime",
            "sysinfo",
            "kernel",
            "host",
        ),
    )

    return parser


def main() -> int:
    parser = build_parser()
    args = parser.parse_args()
    if args.command == "list":
        return cmd_list(args)
    if args.command == "generate":
        return cmd_generate(args)
    if args.command == "widget":
        return cmd_widget(args)
    return 1


if __name__ == "__main__":
    sys.exit(main())
