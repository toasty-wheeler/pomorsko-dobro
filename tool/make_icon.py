"""Generate the app icon SVGs in assets/icon/.

The umbrella is split green / orange: the app's colours for public beaches
and concessions. Outputs:
  icon.svg               full-bleed icon (iOS, legacy Android)
  adaptive_bg.svg        Android adaptive background (sea + sand)
  adaptive_fg.svg        Android adaptive foreground (umbrella + sun, in the
                         66% safe zone, transparent elsewhere)

Render with resvg, then run `dart run flutter_launcher_icons`:
  py tool/make_icon.py && for n in icon adaptive_bg adaptive_fg; do
    resvg -w 1024 -h 1024 assets/icon/$n.svg assets/icon/$n.png; done
"""
from pathlib import Path

OUT = Path(__file__).resolve().parent.parent / "assets" / "icon"

SEA_TOP, SEA_BOTTOM = "#1B86C2", "#0B5C8C"
SAND, SAND_SHADE = "#F3D7A1", "#E4C084"
GREEN, GREEN_LIGHT = "#0E8A5F", "#22A876"
ORANGE, ORANGE_LIGHT = "#D9611C", "#F07C33"
SUN = "#FFD166"


def background(sand_y: int) -> str:
    """Sea gradient, a faint far wave, foam line and sand. sand_y = sand top."""
    s = sand_y
    return f"""
  <defs>
    <linearGradient id="sea" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="{SEA_TOP}"/>
      <stop offset="1" stop-color="{SEA_BOTTOM}"/>
    </linearGradient>
  </defs>
  <rect width="1024" height="1024" fill="url(#sea)"/>
  <path d="M0,{s-120} Q128,{s-150} 256,{s-120} T512,{s-120} T768,{s-120} T1024,{s-120}"
        fill="none" stroke="#FFFFFF" stroke-opacity="0.28" stroke-width="16" stroke-linecap="round"/>
  <path d="M0,{s-55} Q128,{s-85} 256,{s-55} T512,{s-55} T768,{s-55} T1024,{s-55}"
        fill="none" stroke="#FFFFFF" stroke-opacity="0.45" stroke-width="16" stroke-linecap="round"/>
  <path d="M0,{s+20} Q256,{s-40} 512,{s} T1024,{s-10} L1024,1024 L0,1024 Z" fill="{SAND}"/>
  <path d="M0,{s+20} Q256,{s-40} 512,{s} T1024,{s-10}"
        fill="none" stroke="#FFFFFF" stroke-width="22" stroke-linecap="round"/>
  <path d="M0,{s+130} Q300,{s+90} 640,{s+120} T1024,{s+110} L1024,1024 L0,1024 Z" fill="{SAND_SHADE}" opacity="0.55"/>
"""


def umbrella(pole_bottom: int) -> str:
    """Umbrella with apex at (512,240), canopy rim at y=500, plus the sun."""
    canopy = ("M262,500 A250,260 0 0 1 762,500 "
              "Q699.5,452 637,500 Q574.5,452 512,500 Q449.5,452 387,500 Q324.5,452 262,500 Z")
    return f"""
  <circle cx="842" cy="188" r="62" fill="{SUN}"/>
  <defs><clipPath id="canopy"><path d="{canopy}"/></clipPath></defs>
  <ellipse cx="512" cy="{pole_bottom+6}" rx="120" ry="16" fill="#000000" opacity="0.14"/>
  <rect x="500" y="470" width="24" height="{pole_bottom-470}" rx="12" fill="#FFFFFF"/>
  <g clip-path="url(#canopy)">
    <rect x="200" y="200" width="312" height="340" fill="{GREEN}"/>
    <rect x="512" y="200" width="312" height="340" fill="{ORANGE}"/>
    <path d="M512,238 Q392,290 387,540 L512,540 Z" fill="{GREEN_LIGHT}"/>
    <path d="M512,238 Q632,290 637,540 L512,540 Z" fill="{ORANGE_LIGHT}"/>
  </g>
  <circle cx="512" cy="236" r="16" fill="#FFFFFF"/>
"""


def svg(body: str) -> str:
    return ('<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" '
            f'viewBox="0 0 1024 1024">{body}</svg>\n')


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "icon.svg").write_text(svg(background(790) + umbrella(840)), encoding="utf-8")
    # Adaptive: the launcher masks to roughly the middle 66%, so the umbrella
    # is scaled into that zone and the sand is raised to meet the pole.
    scale = 0.64
    fg = (f'<g transform="translate(512 512) scale({scale}) translate(-512 -512)">'
          f"{umbrella(840)}</g>")
    (OUT / "adaptive_fg.svg").write_text(svg(fg), encoding="utf-8")
    sand_y = int(512 + (840 - 512) * scale) - 30
    (OUT / "adaptive_bg.svg").write_text(svg(background(sand_y)), encoding="utf-8")


if __name__ == "__main__":
    main()
