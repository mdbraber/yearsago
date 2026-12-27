#!/usr/bin/env python3
"""Draws Ollie (the Yearsago dog) and the app icons as SVG files in brand/.

Ollie is drawn front-facing and enthusiastic: fluffy crown and cheeks,
feathered ears, happy eyes, open mouth with his tongue out.
"""
import math, pathlib

OUT = pathlib.Path(__file__).resolve().parent.parent / "brand"

CREAM = "#F7E8CB"
CREAM_DARK = "#EBD2A2"
EAR = "#E9C68A"
EAR_DARK = "#D9AE6C"
MUZZLE = "#FFF7E8"
STRAND = "#E2C792"
INK = "#20160F"


def tufts(cx, cy, rx, ry, start, end, count, size, fill, point=0.0):
    """Little rounded tufts along part of an ellipse, for a fluffy edge.
    `point` > 0 makes them teardrops pointing outwards."""
    out = []
    for i in range(count):
        a = math.radians(start + (end - start) * i / max(count - 1, 1))
        x, y = cx + rx * math.cos(a), cy + ry * math.sin(a)
        if point:
            tip_x, tip_y = x + math.cos(a) * size * (1 + point), y + math.sin(a) * size * (1 + point)
            nx, ny = -math.sin(a) * size, math.cos(a) * size
            out.append(f'<path d="M{x+nx:.1f} {y+ny:.1f} Q {tip_x+nx*0.2:.1f} {tip_y+ny*0.2:.1f} {tip_x:.1f} {tip_y:.1f} '
                       f'Q {tip_x-nx*0.2:.1f} {tip_y-ny*0.2:.1f} {x-nx:.1f} {y-ny:.1f} Z" fill="{fill}"/>')
        else:
            out.append(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="{size}" fill="{fill}"/>')
    return "\n".join(out)


def wavy(cx, cy, rx, ry, waves, amp, start=0, end=360, steps=160, closed=True):
    """A smooth outline around an ellipse with soft waves; amp(angle) gives
    the wave size at each angle (degrees), so the fur can be fuller in places."""
    pts = []
    for i in range(steps + (0 if closed else 1)):
        a = start + (end - start) * i / steps
        r = 1 + amp(a) * math.sin(math.radians(a) * waves)
        pts.append((cx + rx * r * math.cos(math.radians(a)), cy + ry * r * math.sin(math.radians(a))))
    n = len(pts)
    d = f"M{pts[0][0]:.1f} {pts[0][1]:.1f} "
    for i in range(n if closed else n - 1):
        p0, p1, p2, p3 = pts[i - 1], pts[i], pts[(i + 1) % n], pts[(i + 2) % n]
        c1 = (p1[0] + (p2[0] - p0[0]) / 6, p1[1] + (p2[1] - p0[1]) / 6)
        c2 = (p2[0] - (p3[0] - p1[0]) / 6, p2[1] - (p3[1] - p1[1]) / 6)
        d += f"C {c1[0]:.1f} {c1[1]:.1f}, {c2[0]:.1f} {c2[1]:.1f}, {p2[0]:.1f} {p2[1]:.1f} "
    return d + ("Z" if closed else "")


def fur_amp(a):
    """Soft waves on top of the head, fuller fluff at the cheeks."""
    a %= 360
    if 15 <= a <= 75 or 105 <= a <= 165:
        return 0.035
    if 180 <= a <= 360:
        return 0.012
    return 0.02


def ear(side):
    """A floppy, feathered ear; side is -1 (left) or 1 (right)."""
    def X(x):  # mirror around the centre line
        return 512 + side * (x - 512)
    pts = (f"M{X(330)} 250 C {X(230)} 270, {X(178)} 420, {X(184)} 560 "
           f"C {X(188)} 650, {X(200)} 720, {X(226)} 770 "
           f"q {side*-6} 34 {side*22} 40 q {side*4} 30 {side*34} 24 q {side*14} 22 {side*40} 6 q {side*22} 6 {side*34} -24 "
           f"C {X(372)} 720, {X(398)} 560, {X(396)} 430 C {X(394)} 330, {X(372)} 262, {X(330)} 250 Z")
    feather = (f'<path d="M{X(232)} 470 C {X(214)} 560, {X(218)} 660, {X(244)} 750 '
               f'M{X(276)} 430 C {X(262)} 520, {X(266)} 640, {X(290)} 760" fill="none" stroke="{EAR_DARK}" '
               f'stroke-width="9" stroke-linecap="round" opacity="0.65"/>')
    edge = tufts(X(200) if side < 0 else X(200), 600, 1, 150, 90, 270, 1, 0, EAR)  # no-op placeholder
    fringe = wavy(X(250), 640, 70, 150, 14, lambda a: 0.06)
    return f'<path d="{pts}" fill="{EAR}"/>\n<path d="{fringe}" fill="{EAR}"/>\n{feather}'


def ollie(cx=512, cy=512, scale=1.0):
    """Ollie's head as an SVG group, drawn on a 1024 canvas centred at 512,512."""
    head = []
    head.append(ear(-1))
    head.append(ear(1))
    # Fluffy ruff below the head.
    head.append(f'<path d="{wavy(512, 820, 300, 150, 22, lambda a: 0.04)}" fill="{CREAM}"/>')
    # Head with a softly wavy, furry outline.
    head.append(f'<path d="{wavy(512, 500, 266, 292, 26, fur_amp)}" fill="{CREAM}"/>')
    # Slightly darker fur on top of the head, between the ears.
    head.append(f'<path d="M372 296 C 424 238, 600 238, 652 296 C 606 282, 418 282, 372 296 Z" fill="{CREAM_DARK}" opacity="0.5"/>')
    # Fur strands on the forehead and crown.
    head.append(f'<path d="M478 252 q -8 34 4 70 M 546 252 q 8 34 -4 70 M 430 278 q -4 26 8 48 M 594 278 q 4 26 -8 48" '
                f'fill="none" stroke="{STRAND}" stroke-width="8" stroke-linecap="round" opacity="0.6"/>')
    # Cheek fur: a few soft strands at the jaw.
    head.append(f'<path d="M262 600 q -18 26 -6 52 M 280 660 q -14 24 -2 46 M 762 600 q 18 26 6 52 M 744 660 q 14 24 2 46" '
                f'fill="none" stroke="{STRAND}" stroke-width="8" stroke-linecap="round" opacity="0.7"/>')
    # Raised, happy brows.
    head.append(f'<path d="M332 372 Q 372 334 440 340 M 692 372 Q 652 334 584 340" fill="none" stroke="{CREAM_DARK}" '
                f'stroke-width="20" stroke-linecap="round"/>')
    # Eyes: dark rims, bright highlights, a little smile underneath.
    for x in (398, 626):
        head.append(f'<ellipse cx="{x}" cy="420" rx="54" ry="50" fill="#5E4532"/>')
        head.append(f'<circle cx="{x}" cy="418" r="40" fill="{INK}"/>')
        head.append(f'<circle cx="{x+13}" cy="402" r="14" fill="#FFFFFF"/>')
        head.append(f'<circle cx="{x-12}" cy="432" r="6" fill="#FFFFFF" opacity="0.7"/>')
        head.append(f'<path d="M{x-40} 474 Q {x} 492 {x+40} 474" fill="none" stroke="{CREAM_DARK}" stroke-width="10" stroke-linecap="round"/>')
    # Muzzle with soft shading at the sides.
    head.append(f'<ellipse cx="340" cy="650" rx="64" ry="110" fill="{CREAM_DARK}" opacity="0.5"/>')
    head.append(f'<ellipse cx="684" cy="650" rx="64" ry="110" fill="{CREAM_DARK}" opacity="0.5"/>')
    head.append(f'<path d="M512 488 C 636 488, 712 566, 708 672 C 704 780, 620 862, 512 862 C 404 862, 320 780, 316 672 '
                f'C 312 566, 388 488, 512 488 Z" fill="{MUZZLE}"/>')
    # Wide open, happy mouth with tongue.
    head.append(f'<path d="M400 680 Q 512 730 624 680 Q 610 830 512 844 Q 414 830 400 680 Z" fill="#3A221E"/>')
    head.append(f'<path d="M452 756 C 448 884, 576 884, 572 756 Q 512 786 452 756 Z" fill="#FF6E87"/>')
    head.append('<path d="M512 772 L 512 842" stroke="#E04F6A" stroke-width="8" stroke-linecap="round"/>')
    head.append(f'<path d="M512 640 L 512 694 M 390 674 Q 450 712 512 694 Q 574 712 634 674" fill="none" stroke="#2A1D18" '
                f'stroke-width="12" stroke-linecap="round" stroke-linejoin="round"/>')
    # Whisker dots.
    head.append('<g fill="#D2BC98">' + "".join(
        f'<circle cx="{x}" cy="{y}" r="6"/>' for x, y in
        [(404, 650), (386, 626), (420, 676), (620, 650), (638, 626), (604, 676)]) + '</g>')
    # Big nose.
    head.append('<g transform="translate(512 640) scale(0.86) translate(-512 -650)">')
    head.append('<path d="M512 560 C 604 560, 656 596, 652 648 C 648 700, 584 728, 512 728 C 440 728, 376 700, 372 648 '
                'C 368 596, 420 560, 512 560 Z" fill="url(#nose)"/>')
    head.append('<path d="M448 664 C 456 638, 488 640, 486 668 C 482 686, 458 688, 448 664 Z M 576 664 C 568 638, 536 640, 538 668 '
                'C 542 686, 566 688, 576 664 Z" fill="#0E0A08"/>')
    head.append('<ellipse cx="474" cy="594" rx="40" ry="16" fill="#FFFFFF" opacity="0.25"/>')
    head.append('</g>')
    t = f"translate({cx - 512 * scale:.1f} {cy - 512 * scale:.1f}) scale({scale})"
    return f'<g transform="{t}">\n' + "\n".join(head) + "\n</g>"


DEFS = '''<radialGradient id="nose" cx="0.42" cy="0.3" r="0.8">
  <stop offset="0" stop-color="#4B3D38"/><stop offset="1" stop-color="#1D1613"/></radialGradient>'''


def badge(bg_inner, bg_outer):
    return f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">
<defs>{DEFS}
<radialGradient id="bg" cx="0.5" cy="0.35" r="0.75"><stop offset="0" stop-color="{bg_inner}"/><stop offset="1" stop-color="{bg_outer}"/></radialGradient>
<clipPath id="circle"><circle cx="512" cy="512" r="500"/></clipPath></defs>
<g clip-path="url(#circle)"><rect width="1024" height="1024" fill="url(#bg)"/>
<g transform="rotate(-4 512 560)">{ollie(512, 560, 1.02)}</g></g></svg>'''


def icon(dark=False, tinted=False):
    """Two tilted prints, each with Ollie in it."""
    if tinted:
        bg = ('#000000', '#000000'); frame = '#FFFFFF'; photos = [('#8A8A8A', '#5A5A5A'), ('#B0B0B0', '#7A7A7A')]
    elif dark:
        bg = ('#22222C', '#101016'); frame = '#ECE8E1'; photos = [('#5FBFA8', '#167A63'), ('#FF7A68', '#D83A5C')]
    else:
        bg = ('#FFFFFF', '#EEF0F6'); frame = '#FFFFFF'; photos = [('#8ED8C6', '#1FA585'), ('#FF9A7A', '#FF4F6D')]
    shadow = 0.45 if dark or tinted else 0.22

    def print_(tx, ty, rot, colors, n, pose_scale, pose_y):
        return f'''<g transform="translate({tx} {ty}) rotate({rot})" filter="url(#shadow)">
  <rect x="-250" y="-290" width="500" height="580" rx="22" fill="{frame}"/>
  <defs><linearGradient id="p{n}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{colors[0]}"/><stop offset="1" stop-color="{colors[1]}"/></linearGradient>
  <clipPath id="c{n}"><rect x="-210" y="-250" width="420" height="420" rx="10"/></clipPath></defs>
  <g clip-path="url(#c{n})">
    <rect x="-210" y="-250" width="420" height="420" fill="url(#p{n})"/>
    {ollie(0, pose_y, pose_scale)}
  </g>
</g>'''
    body = (print_(392, 500, -12, photos[0], 1, 0.38, -20) +
            print_(628, 548, 9, photos[1], 2, 0.42, -30))
    if tinted:
        body = f'<g filter="url(#gray)">{body}</g>'
    return f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">
<defs>{DEFS}
<linearGradient id="bg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{bg[0]}"/><stop offset="1" stop-color="{bg[1]}"/></linearGradient>
<filter id="shadow" x="-20%" y="-20%" width="140%" height="140%"><feDropShadow dx="0" dy="22" stdDeviation="26" flood-color="#000" flood-opacity="{shadow}"/></filter>
<filter id="gray"><feColorMatrix type="saturate" values="0"/></filter></defs>
<rect width="1024" height="1024" fill="url(#bg)"/>
{body}
</svg>'''


OUT.mkdir(exist_ok=True)
(OUT / "ollie.svg").write_text(badge("#D6E8D6", "#A9C9AE"))
(OUT / "app-icon.svg").write_text(icon())
(OUT / "app-icon-dark.svg").write_text(icon(dark=True))
(OUT / "app-icon-tinted.svg").write_text(icon(tinted=True))
print("wrote", ", ".join(p.name for p in sorted(OUT.glob("*.svg"))))
