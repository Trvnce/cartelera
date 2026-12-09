"""Cines Callao.

/cartelera-de-cine/ es una página hecha a mano (WordPress + Divi): una columna por
película con edad, versión («SÓLO VERSIÓN EN CASTELLANO»), cartel, título, días
(«Viernes 4/12 15:45, 18:00») y botón de compra (ReservaEntradas). La ficha de cada
película da origen, director y duración: con el origen se distingue «ES» (española) de
«DOBLADA». No publica sala. Precio según su tarifa (publicada en la misma página)."""
from __future__ import annotations

import re
import unicodedata
from datetime import date, datetime

from bs4 import BeautifulSoup

from ..http import get_text
from ..model import Session
from ..text import at, clean, detect_version, infer_year, tidy_title

BASE = "https://cinescallao.es"
URL = f"{BASE}/cartelera-de-cine/"
CINEMA = "Cines Callao"
TICKETS = "https://www.reservaentradas.com/cine/madrid/callao/"

DAY_RE = re.compile(
    r"(lunes|martes|mi[eé]rcoles|jueves|viernes|s[aá]bado|domingo)\s*(\d{1,2})\s*/\s*(\d{1,2})"
    r"((?:[\s,\-–y]*\d{1,2}[:.]\d{2}\s*h?)+)", re.I)
TIME_RE = re.compile(r"\d{1,2}[:.]\d{2}")
META_RE = re.compile(r"\baños\b|p[uú]blicos|menores|versi[oó]n|^estreno$|^ciclo de cine$|pr[oó]ximo estreno|^\W*$", re.I)


def price_for(start: datetime) -> tuple[float, str]:
    wd = start.weekday()
    if wd == 2:
        return 4.50, "Miércoles (no festivo)"
    if wd in (0, 1, 3):
        return 7.50, "Lunes, martes y jueves (no festivos)"
    return 8.00, "Viernes, sábado, domingo y festivos"


def norm_key(s: str) -> str:
    s = unicodedata.normalize("NFKD", s.lower())
    return clean(re.sub(r"[^a-z0-9]", " ", "".join(c for c in s if not unicodedata.combining(c))))


def _text(el) -> str:
    ps = el.select("p, li, h1, h2, h3, h4, h5")
    if not ps:
        return clean(el.get_text(" "))
    return " ".join(x for x in (clean(p.get_text(" ")) for p in ps) if x)


def _ticket(col, title: str) -> str | None:
    key = next((w for w in norm_key(title).split() if len(w) >= 4), None)
    for a in col.select("a.et_pb_button[href]"):
        href = a["href"]
        if re.search(r"/cine/madrid/callao/?$", href):
            return href
        if key and key in norm_key(href):
            return href
    return None


def films(html: str, today: date) -> list[dict]:
    soup = BeautifulSoup(html, "lxml")
    out = []
    for col in soup.select(".et_pb_column"):
        if col.select_one(".et_pb_column"):
            continue
        texts = [x for x in (_text(t) for t in col.select(".et_pb_text_inner")) if x]
        times: list[datetime] = []
        for x in texts:
            for m in DAY_RE.finditer(x):
                dd, mm = int(m.group(2)), int(m.group(3))
                if not (1 <= mm <= 12 and 1 <= dd <= 31):
                    continue
                d = date(infer_year(mm, dd, today), mm, dd)
                if d < today:
                    continue
                times.extend(at(d, h) for h in TIME_RE.findall(m.group(4)))
        if not times:
            continue
        is_cycle = any(x.lower() == "ciclo de cine" for x in texts)
        names = [x for x in texts if len(x) <= 90 and not META_RE.search(x) and not DAY_RE.search(x)]
        link = next((a["href"] for a in col.select(".et_pb_image a[href]") if a["href"].startswith(BASE)), None)
        img = col.select_one(".et_pb_image img")
        cycle = None
        if is_cycle and len(names) >= 2:
            cycle, title = f"Ciclo {names[0].title()}", names[1]
        else:
            title = names[0] if names else (img.get("alt") if img else None)
        if not title:
            continue
        out.append({
            "title": tidy_title(title), "cycle": cycle,
            "version_text": " ".join(x for x in texts if re.search(r"versi[oó]n|v\.?o\.?s\.?e", x, re.I)),
            "times": sorted(times), "ticket": _ticket(col, title), "info": link,
            "poster": img.get("src") if img else None,
            "premiere": any(x.lower() == "estreno" for x in texts),
        })
    return out


def sheet(html: str) -> dict[str, str]:
    out: dict[str, str] = {}
    for p in BeautifulSoup(html, "lxml").select(".et_pb_text_inner p"):
        m = re.match(r"^([^\W\d_][^\W\d_ ]*(?: [^\W\d_]+){0,2}):\s*(.+)$", clean(p.get_text(" ")))
        if m:
            out.setdefault(m.group(1).lower(), m.group(2))
    return out


def version_for(version_text: str, origin: str | None) -> str | None:
    v = detect_version(version_text)
    if v:
        return v
    if not re.search(r"castellano|espa[ñn]ol", version_text, re.I) or not origin:
        return None
    return "ES" if re.search(r"espa[ñn]a", origin, re.I) else "DOBLADA"


def fetch() -> list[Session]:
    today = date.today()
    html = get_text(URL)
    if "et_pb_column" not in html:
        raise ValueError("La cartelera de Callao ya no tiene la forma esperada")
    out: list[Session] = []
    for f in films(html, today):
        info: dict[str, str] = {}
        if f["info"]:
            try:
                info = sheet(get_text(f["info"]))
            except Exception:  # sin ficha: la película sale igual
                pass
        version = version_for(f["version_text"], info.get("origen"))
        dur = re.search(r"\d+", info.get("duración", ""))
        for start in f["times"]:
            price, pnote = price_for(start)
            out.append(Session(
                source="callao",
                cinema=CINEMA,
                title=f["title"],
                start=start,
                version=version,
                director=info.get("director"),
                duration_min=int(dur.group(0)) if dur else None,
                cycle=f["cycle"],
                tags=[t for t, on in (("ciclo", f["cycle"]), ("estreno", f["premiere"])) if on],
                price_eur=price,
                price_note=f"{pnote}; 3D aparte",
                ticket_url=f["ticket"] or TICKETS,
                info_url=f["info"] or URL,
                poster=f["poster"],
            ))
    return out
