"""Regenerate legacy Android PNGs from FarmMate's adaptive icon layers.

Run with `uv run --with resvg-py==0.5.0 tool/generate_launcher_icons.py`.
The vector is DashboardIconRole.brandLogo (Icons.grass_rounded); the gradient
uses FarmMateBrandTile's light paddy colors. No separate logo bitmap is needed.
"""

from pathlib import Path
from xml.etree import ElementTree

import resvg_py

RES = Path(__file__).resolve().parents[1] / "android/app/src/main/res"
ANDROID = "{http://schemas.android.com/apk/res/android}"


def main():
    foreground = ElementTree.parse(RES / "drawable/ic_launcher_foreground.xml")
    background = ElementTree.parse(RES / "drawable/ic_launcher_background.xml")
    mark = foreground.find("path").attrib[ANDROID + "pathData"]
    start, end = [item.attrib[ANDROID + "color"].replace("#FF", "#", 1)
                  for item in background.iter("item")]
    masks = {
        "ic_launcher": '<rect width="108" height="108" rx="24"/>',
        "ic_launcher_round": '<circle cx="54" cy="54" r="54"/>',
    }
    for name, mask in masks.items():
        svg = f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 108 108">
          <defs>
            <linearGradient id="g" x1="0" y1="0" x2="1" y2="1">
              <stop offset="0" stop-color="{start}"/><stop offset="1" stop-color="{end}"/>
            </linearGradient>
            <clipPath id="c">{mask}</clipPath>
          </defs>
          <g clip-path="url(#c)"><rect width="108" height="108" fill="url(#g)"/></g>
          <path d="{mark}" fill="white"/>
        </svg>"""
        for density, size in zip(("mdpi", "hdpi", "xhdpi", "xxhdpi", "xxxhdpi"),
                                 (48, 72, 96, 144, 192)):
            png = resvg_py.svg_to_bytes(svg_string=svg, width=size, height=size)
            (RES / f"mipmap-{density}" / f"{name}.png").write_bytes(png)


if __name__ == "__main__":
    main()
