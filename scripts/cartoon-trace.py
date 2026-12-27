#!/usr/bin/env python3
"""Turns the smoothed photo of Ollie into a simple cartoon: a few tone levels,
each traced into smooth shapes with potrace and stacked into one SVG.
   cartoon-trace.py <smoothed.png> <alpha.png> <out.svg> [blur]"""
import re, subprocess, sys, tempfile, pathlib

src, alpha, out = sys.argv[1:4]
blur = sys.argv[4] if len(sys.argv) > 4 else "5"
tmp = pathlib.Path(tempfile.mkdtemp())

# (name, fill, how to pick pixels, smoothing) — drawn in this order, later on
# top. Shadows are smoothed more than the face's features.
LAYERS = [
    ("base",      "#F5E6CA", None, 0),                         # whole silhouette
    ("shadow",    "#E8D1A8", "-threshold 72% -negate", 15),
    ("deep",      "#D2B489", "-threshold 56% -negate", 12),
    ("light",     "#FFFAF2", "-threshold 88%", 14),
]

# Ollie's features, drawn cleanly where they are in the photo (this crop).
EYES = [(429, 351), (633, 360)]
NOSE = (514, 494)
FEATURES = f'''
<defs><radialGradient id="nose" cx="0.4" cy="0.3" r="0.8">
  <stop offset="0" stop-color="#55463F"/><stop offset="1" stop-color="#1E1714"/></radialGradient></defs>
<!-- soft grey chin and lips -->
<ellipse cx="{NOSE[0]}" cy="{NOSE[1]+118}" rx="78" ry="46" fill="#B8A898" opacity="0.55"/>
<!-- mouth -->
<path d="M{NOSE[0]} {NOSE[1]+60} L {NOSE[0]} {NOSE[1]+100} M {NOSE[0]-62} {NOSE[1]+96} Q {NOSE[0]-30} {NOSE[1]+122} {NOSE[0]} {NOSE[1]+100} Q {NOSE[0]+30} {NOSE[1]+122} {NOSE[0]+62} {NOSE[1]+96}"
      fill="none" stroke="#3A2C26" stroke-width="10" stroke-linecap="round" stroke-linejoin="round"/>
<!-- nose -->
<g transform="translate({NOSE[0]} {NOSE[1]}) scale(1.15) translate({-NOSE[0]} {-NOSE[1]})">
<path d="M{NOSE[0]} {NOSE[1]-56} C {NOSE[0]+70} {NOSE[1]-56}, {NOSE[0]+84} {NOSE[1]-18}, {NOSE[0]+80} {NOSE[1]+8}
         C {NOSE[0]+76} {NOSE[1]+40}, {NOSE[0]+34} {NOSE[1]+58}, {NOSE[0]} {NOSE[1]+58}
         C {NOSE[0]-34} {NOSE[1]+58}, {NOSE[0]-76} {NOSE[1]+40}, {NOSE[0]-80} {NOSE[1]+8}
         C {NOSE[0]-84} {NOSE[1]-18}, {NOSE[0]-70} {NOSE[1]-56}, {NOSE[0]} {NOSE[1]-56} Z" fill="url(#nose)"/>
<path d="M{NOSE[0]-44} {NOSE[1]+14} q 14 -22 30 0 q -14 18 -30 0 Z M {NOSE[0]+44} {NOSE[1]+14} q -14 -22 -30 0 q 14 18 30 0 Z" fill="#0E0A08"/>
<ellipse cx="{NOSE[0]-24}" cy="{NOSE[1]-30}" rx="26" ry="11" fill="#FFFFFF" opacity="0.28"/>
</g>
''' + "".join(f'''
<!-- eye -->
<ellipse cx="{x}" cy="{y}" rx="36" ry="33" fill="#6A4F3B"/>
<circle cx="{x}" cy="{y}" r="26" fill="#1A120D"/>
<circle cx="{x+9}" cy="{y-9}" r="9" fill="#FFFFFF"/>
<circle cx="{x-8}" cy="{y+9}" r="4" fill="#FFFFFF" opacity="0.7"/>''' for x, y in EYES)

def run(*args):
    subprocess.run(args, check=True)

run("magick", alpha, "-threshold", "50%", str(tmp / "a.png"))

groups = []
for name, fill, pick, smooth in LAYERS:
    run("magick", src, "-colorspace", "gray", "-blur", f"0x{smooth or 1}", str(tmp / "lum.png"))
    mask = tmp / f"{name}.png"
    if pick is None:
        run("magick", str(tmp / "a.png"), str(mask))
    else:
        # The tone, but only inside the silhouette.
        run("magick", str(tmp / "lum.png"), *pick.split(), str(tmp / "a.png"),
            "-compose", "multiply", "-composite", str(mask))
    pbm = tmp / f"{name}.pbm"
    run("magick", str(mask), "-negate", str(pbm))  # potrace traces black
    svg = tmp / f"{name}.svg"
    run("potrace", str(pbm), "-s", "-o", str(svg), "--color", fill,
        "--turdsize", "400", "--alphamax", "1.25", "--opttolerance", "0.4")
    body = svg.read_text()
    g = re.search(r"(<g transform=.*?</g>)", body, re.S).group(1)
    groups.append(f"<!-- {name} -->\n{g}")

pathlib.Path(out).write_text(
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">\n'
    '<defs><clipPath id="c"><circle cx="512" cy="512" r="500"/></clipPath></defs>\n'
    '<g clip-path="url(#c)"><rect width="1024" height="1024" fill="#BFDCC4"/>\n'
    + "\n".join(groups) + FEATURES + "\n</g></svg>\n")
print("wrote", out)
