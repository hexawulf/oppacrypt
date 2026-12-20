#!/usr/bin/env python3
# Author: 0xWulf (dev@0xwulf.dev)
# Description: Compute WCAG 2.1 contrast ratios for matte-black and catppuccin-latte.
# Date modified: 2026-12-20
import sys


def parse_hex(h: str) -> tuple[float, float, float]:
    h = h.lstrip("#")
    return tuple(int(h[i : i + 2], 16) / 255.0 for i in (0, 2, 4))


def blend(fg: tuple[float, float, float], bg: tuple[float, float, float], alpha: float):
    return tuple(fg[i] * alpha + bg[i] * (1.0 - alpha) for i in range(3))


def rel_lum(rgb: tuple[float, float, float]) -> float:
    def ch(c: float) -> float:
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4

    r, g, b = (ch(c) for c in rgb)
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def contrast(c1: tuple[float, float, float], c2: tuple[float, float, float]) -> float:
    l1, l2 = rel_lum(c1), rel_lum(c2)
    hi, lo = (l1, l2) if l1 >= l2 else (l2, l1)
    return (hi + 0.05) / (lo + 0.05)


THEMES = {
    "matte-black": {"bg": "#121212", "fg": "#bebebe", "urgent": "#D35F5F"},
    "catppuccin-latte": {"bg": "#eff1f5", "fg": "#4c4f69", "urgent": "#d20f39"},
}
TEAL = parse_hex("#008F8B")

failed = False
for name, pal in THEMES.items():
    bg = parse_hex(pal["bg"])
    fg = parse_hex(pal["fg"])
    urgent = parse_hex(pal["urgent"])
    row_bg = blend(fg, bg, 0.04)
    err_bg = blend(urgent, bg, 0.16)
    sec_fg = blend(fg, bg, 0.85)
    dim_fg = blend(fg, row_bg, 0.86)
    section_hdr = tuple(c / 1.4 for c in fg)

    checks = [
        ("primary text on popup bg", fg, bg, 4.5),
        ("primary text on row bg", fg, row_bg, 4.5),
        ("secondary/footer text (0.85 alpha)", sec_fg, bg, 4.5),
        ("section header text (darker 1.4x)", section_hdr, bg, 4.5),
        ("dimmed missing-row text (0.86 alpha)", dim_fg, row_bg, 4.5),
        ("text on error banner", fg, err_bg, 4.5),
        # Every field also has a visible label or title.
        ("placeholder (0.70 alpha) on field bg", blend(fg, row_bg, 0.70), row_bg, 3.0),
        ("bar icon teal #008F8B on bg", TEAL, bg, 3.0),
        ("focus border teal #008F8B on bg", TEAL, bg, 3.0),
        ("error border urgent on bg", urgent, bg, 3.0),
    ]
    print(f"=== Theme: {name} (bg={pal['bg']}, fg={pal['fg']}) ===")
    for label, c1, c2, req in checks:
        ratio = contrast(c1, c2)
        status = "PASS" if ratio >= req else "FAIL"
        if status == "FAIL":
            failed = True
        print(f"  [{status}] {label:38s}: {ratio:5.2f}:1 (min {req:.1f}:1)")

sys.exit(1 if failed else 0)
