"""mk2 Palacio de Hielo.

/es/cartelera es una sola página servida desde el servidor con una pestaña por día
(«Hoy», «Mañana», «Viernes 11/12»…) y, debajo de cada una, sus películas (cartel,
título, director, duración, edad, «ESTRENO») con sus pases: hora, marca («VOSE»,
«Directo», «TEATRO EN VIVO»… o nada) y enlace de compra (ReservaEntradas). No publica
sala ni precio. Una sola petición por actualización: su robots.txt pide 20 s entre
peticiones, así que no se leen las fichas.

Medido el 09-12-2026: 8 días completos (26-51 pases/día) y luego eventos sueltos semanas
vista. eCartelera solo daba 2 días sueltos de este cine."""
from __future__ import annotations

import re
from datetime import date, timedelta
from urllib.parse import urljoin

from bs4 import BeautifulSoup

from ..http import get_text
from ..model import Session
from ..text import at, clean, infer_year, tidy_title

SITE = "https://www.mk2palaciodehielo.es/"
URL = f"{SITE}es/cartelera"
CINEMA = "mk2 Palacio de Hielo"
DAYS_AHEAD = 10      # como eCartelera (a partir del 8.º día solo hay eventos sueltos)
LATE_NIGHT_HOUR = 6  # antes de esta hora, el pase es la madrugada siguiente a su pestaña

VOSE_RE = re.compile(r"^v\.?o\.?s\.?e\.?$", re.I)


def _tab_date(label: str, num: str | None, today: date) -> date | None:
    """Fecha de una pestaña: «Hoy» (0), «Mañana» (1) o «Viernes 11/12»."""
    low = label.lower()
    if num == "0" or low == "hoy":
        return today
    if num == "1" or low == "mañana":
        return today + timedelta(days=1)
    m = re.search(r"(\d{1,2})\s*/\s*(\d{1,2})", label)
    if not m:
        return None
    dd, mm = int(m.group(1)), int(m.group(2))
    if not (1 <= mm <= 12 and 1 <= dd <= 31):
        return None
    return date(infer_year(mm, dd, today), mm, dd)


def sessions(html: str, today: date) -> list[Session]:
    soup = BeautifulSoup(html, "lxml")
    tabs = soup.select(".rotulo_dia")
    if not tabs:
        raise ValueError("La cartelera de mk2 Palacio de Hielo ya no tiene la forma esperada")
    base_tag = soup.select_one("base[href]")
    base = base_tag["href"] if base_tag else SITE
    last = today + timedelta(days=DAYS_AHEAD)
    out: list[Session] = []
    for tab in tabs:
        num = tab.get("data-num")
        d = _tab_date(clean(tab.get_text(" ")), num, today)
        if d is None or d < today or d > last:
            continue
        box = soup.select_one(f".contenedor_cines.cines-{num}")
        if box is None:
            continue
        for f in box.select(".horarios"):
            t_el = f.select_one("p.gibsonT b") or f.select_one("p.gibsonT")
            title = clean(t_el.get_text(" ")) if t_el else ""
            if not title:
                continue
            lines = [clean(p.get_text(" ")) for p in f.select("p.gibsonL")]
            director = next((clean(x[3:]) for x in lines if x.startswith("de ")), None)
            if director and director.lower() == "varios":
                director = None
            dur = next((int(re.match(r"\d+", x).group(0)) for x in lines if re.match(r"^\d+\s*min", x)), None)
            premiere = f.select_one(".cartel-novedad") is not None
            a_info = f.select_one(".peli a[href]")
            img = f.select_one(".peli img[src]")
            poster = urljoin(base, img["src"].strip()) if img and img["src"].strip() else None
            for a in f.select(".horas a"):
                span = a.select_one("span")
                mark = clean(span.get_text(" ")) if span else ""
                if span:
                    span.extract()
                hm = re.search(r"\d{1,2}[:.]\d{2}", a.get_text(" "))
                if not hm:
                    continue
                start = at(d, hm.group(0))
                if start.hour < LATE_NIGHT_HOUR:
                    start += timedelta(days=1)
                # Solo «VOSE» es una versión; sin marca se deja sin marcar (no se supone doblada).
                version = "VOSE" if VOSE_RE.match(mark) else None
                tags = (["estreno"] if premiere else []) + ([mark.lower()] if mark and not version else [])
                out.append(Session(
                    source="mk2palacio",
                    cinema=CINEMA,
                    title=tidy_title(title),
                    start=start,
                    version=version,
                    director=director or None,
                    duration_min=dur,
                    tags=tags,
                    ticket_url=a.get("href"),
                    info_url=a_info["href"] if a_info else URL,
                    poster=poster,
                ))
    return out


def fetch() -> list[Session]:
    return sessions(get_text(URL), date.today())
