"""Genera el icono de Cartelera desde una única geometría.

Logo «Asa» (boceto 01 de la maqueta «Cartelera — tarjetas y ficha»): un cartel negro y,
debajo, la rayita del asa que lo mueve, sobre el amarillo de la app. Rejilla de icono
adaptativo de Android: lienzo 108 dp, zona visible 72 dp (18..90), zona segura 66 dp.

- Mismas proporciones que el boceto (caja de 132: cartel 52 × 74, hueco 12, asa 52 × 6),
  a 72/132 y centradas: el conjunto (cartel + hueco + asa) en el centro del lienzo.
- Las esquinas del cartel quedan dentro del círculo seguro de 33 dp de radio.

Uso (desde la raíz del proyecto):  python branding/gen_icon.py
Escribe: branding/logo.svg, branding/play_store_512.png, los recursos de Android
(vector adaptativo + monocromo + PNG heredados + logo del arranque), el AppIcon de iOS
y la imagen de su pantalla de arranque.
"""
from __future__ import annotations

import json
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
APP = ROOT / "app"

BG = "#FFE600"      # AppColors.amber
INK = "#000000"     # AppColors.onAmber

# Geometría (dp, lienzo 108, y hacia abajo)
CX = CY = 54.0
K = 72 / 132                         # boceto → zona visible
W = 52 * K                           # ancho del cartel y del asa
POSTER_H = 74 * K
GAP_H = 12 * K
BAR_H = 6 * K
TOP = CY - (POSTER_H + GAP_H + BAR_H) / 2
LEFT, RIGHT = CX - W / 2, CX + W / 2
POSTER = (LEFT, TOP, RIGHT, TOP + POSTER_H)
BAR = (LEFT, TOP + POSTER_H + GAP_H, RIGHT, TOP + POSTER_H + GAP_H + BAR_H)


def _f(v: float) -> str:
    return f"{v:.2f}".rstrip("0").rstrip(".")


def poster_path() -> str:
    l, t, r, b = POSTER
    return f"M{_f(l)},{_f(t)} H{_f(r)} V{_f(b)} H{_f(l)} Z"


def bar_path() -> str:
    """El asa: rectángulo con los extremos redondos (vale para SVG y VectorDrawable)."""
    l, t, r, b = BAR
    rr = (b - t) / 2
    return (f"M{_f(l + rr)},{_f(t)} H{_f(r - rr)} A{_f(rr)},{_f(rr)} 0 0 1 {_f(r - rr)},{_f(b)} "
            f"H{_f(l + rr)} A{_f(rr)},{_f(rr)} 0 0 1 {_f(l + rr)},{_f(t)} Z")


# ---------- SVG maestro ----------
def write_svg() -> None:
    svg = f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="18 18 72 72" width="512" height="512">
  <rect x="18" y="18" width="72" height="72" fill="{BG}"/>
  <path d="{poster_path()}" fill="{INK}"/>
  <path d="{bar_path()}" fill="{INK}"/>
</svg>
"""
    (ROOT / "branding" / "logo.svg").write_text(svg, encoding="utf-8")


# ---------- Android ----------
def write_android() -> None:
    res = APP / "android/app/src/main/res"
    fg = f"""<?xml version="1.0" encoding="utf-8"?>
<!-- GENERADO por branding/gen_icon.py: no editar a mano. -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp" android:height="108dp"
    android:viewportWidth="108" android:viewportHeight="108">
    <path android:fillColor="{INK}" android:pathData="{poster_path()}"/>
    <path android:fillColor="{INK}" android:pathData="{bar_path()}"/>
</vector>
"""
    mono = fg.replace(INK, "#FFFFFFFF")
    # Icono pequeño de la notificación de progreso: blanco, recortado al logo (28..80).
    stat = f"""<?xml version="1.0" encoding="utf-8"?>
<!-- GENERADO por branding/gen_icon.py: no editar a mano. -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="24dp" android:height="24dp"
    android:viewportWidth="54" android:viewportHeight="54">
    <group android:translateX="-27" android:translateY="-27">
        <path android:fillColor="#FFFFFFFF" android:pathData="{poster_path()}"/>
        <path android:fillColor="#FFFFFFFF" android:pathData="{bar_path()}"/>
    </group>
</vector>
"""
    (res / "drawable").mkdir(parents=True, exist_ok=True)
    (res / "drawable/ic_launcher_foreground.xml").write_text(fg, encoding="utf-8")
    (res / "drawable/ic_launcher_monochrome.xml").write_text(mono, encoding="utf-8")
    (res / "drawable/ic_stat_cartelera.xml").write_text(stat, encoding="utf-8")
    # Logo de la pantalla fija de arranque (Android 11 y anteriores): el mismo dibujo a 288 dp,
    # el tamaño al que Android 12+ pinta el icono en su splash y al que lo pinta lib/ui/splash.dart.
    (res / "drawable/splash_logo.xml").write_text(
        fg.replace('android:width="108dp" android:height="108dp"', 'android:width="288dp" android:height="288dp"'),
        encoding="utf-8")
    (res / "mipmap-anydpi-v26").mkdir(parents=True, exist_ok=True)
    (res / "mipmap-anydpi-v26/ic_launcher.xml").write_text("""<?xml version="1.0" encoding="utf-8"?>
<!-- GENERADO por branding/gen_icon.py: no editar a mano. -->
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background"/>
    <foreground android:drawable="@drawable/ic_launcher_foreground"/>
    <monochrome android:drawable="@drawable/ic_launcher_monochrome"/>
</adaptive-icon>
""", encoding="utf-8")
    (res / "values/ic_launcher_colors.xml").write_text(f"""<?xml version="1.0" encoding="utf-8"?>
<!-- GENERADO por branding/gen_icon.py: no editar a mano. -->
<resources>
    <color name="ic_launcher_background">{BG}</color>
</resources>
""", encoding="utf-8")
    # PNG heredados (Android < 8): cuadrado redondeado con la zona visible de 72 dp.
    for folder, px in {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}.items():
        render(px, rounded=True).save(res / f"mipmap-{folder}/ic_launcher.png")


# ---------- Render PNG ----------
def render(px: int, rounded: bool = False) -> Image.Image:
    ss = 8
    size = px * ss
    k = size / 72.0                     # dp → píxel; la imagen es la zona visible 18..90

    def tx(p):
        return ((p[0] - 18) * k, (p[1] - 18) * k)

    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    if rounded:
        d.rounded_rectangle((0, 0, size - 1, size - 1), radius=16 * k, fill=BG)
    else:
        d.rectangle((0, 0, size, size), fill=BG)

    pl, pt = tx(POSTER[:2])
    pr, pb = tx(POSTER[2:])
    d.rectangle((pl, pt, pr, pb), fill=INK)
    bl, bt = tx(BAR[:2])
    br, bb = tx(BAR[2:])
    d.rounded_rectangle((bl, bt, br, bb), radius=(bb - bt) / 2, fill=INK)
    return img.resize((px, px), Image.LANCZOS)


# ---------- iOS ----------
def write_ios() -> None:
    folder = APP / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
    contents = json.loads((folder / "Contents.json").read_text(encoding="utf-8"))
    for im in contents["images"]:
        name = im.get("filename")
        if not name:
            continue
        pts = float(im["size"].split("x")[0])
        scale = int(im["scale"].rstrip("x"))
        render(round(pts * scale)).convert("RGB").save(folder / name)


def write_ios_launch() -> None:
    """Imagen de la pantalla fija de arranque de iOS: el logo en negro, sin fondo, 288 pt."""
    folder = APP / "ios/Runner/Assets.xcassets/LaunchImage.imageset"
    for scale, name in ((1, "LaunchImage.png"), (2, "LaunchImage@2x.png"), (3, "LaunchImage@3x.png")):
        px, ss = 288 * scale, 4
        k = px * ss / 108.0
        img = Image.new("RGBA", (px * ss, px * ss), (0, 0, 0, 0))
        d = ImageDraw.Draw(img)
        d.rectangle(tuple(v * k for v in POSTER), fill=INK)
        d.rounded_rectangle(tuple(v * k for v in BAR), radius=BAR_H * k / 2, fill=INK)
        img.resize((px, px), Image.LANCZOS).save(folder / name)


if __name__ == "__main__":
    write_svg()
    write_android()
    write_ios()
    write_ios_launch()
    render(512).convert("RGB").save(ROOT / "branding" / "play_store_512.png")
    print("Icono generado.")
