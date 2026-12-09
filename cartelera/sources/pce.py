"""Pequeño Cine Estudio.

Web en Wix (/en-cartel) con la semana entera. Cada película es un elemento de una lista
de Wix: todos sus trozos llevan el mismo sufijo en el id (`comp-…__uuid`): cartel,
días («V04/12-19.15h»), ficha («Título original …<br>Año 2026<br>…<br>País Polonia») y
botón de compra (Fever). Todo se proyecta en versión original: VOSE si no es española,
ES si lo es. Sala única.

SensaCine también lo tiene, pero solo da el día de hoy y marca «doblada» lo que es VOSE."""
from __future__ import annotations

import re
from datetime import date

from bs4 import BeautifulSoup

from ..http import get_text
from ..model import Session
from ..text import at, clean, infer_year

URL = "https://www.pcineestudio.es/en-cartel"
CINEMA = "Pequeño Cine Estudio"

SHOW_RE = re.compile(r"\b([LMXJVSD])\s*(\d{1,2})\s*/\s*(\d{1,2})\s*-\s*(\d{1,2}[:.]\d{2})\s*h?", re.I)
ITEM_RE = re.compile(r"__([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})$")
URI_RE = re.compile(r'"uri"\s*:\s*"([^"]+)"')
FIELD_RE = re.compile(r"^(t[ií]tulo original|año|duración|país|dirección)\.?\s+(.+)$", re.I)


def _first_int(s: str | None) -> int | None:
    m = re.search(r"\d+", s or "")
    return int(m.group(0)) if m else None


def sessions_from(html: str, today: date) -> list[Session]:
    soup = BeautifulSoup(html, "lxml")
    items: dict[str, list] = {}
    for el in soup.select("[id]"):
        m = ITEM_RE.search(el["id"])
        if m:
            items.setdefault(m.group(1), []).append(el)
    out: list[Session] = []
    for els in items.values():
        texts = [e.get_text("\n") for e in els if e.get("data-testid") == "richTextElement"]
        sheet_text = next((x for x in texts if re.search(r"t[ií]tulo original", x, re.I)), None)
        if not sheet_text:
            continue
        sheet: dict[str, str] = {}
        for line in (clean(x) for x in sheet_text.split("\n")):
            m = FIELD_RE.match(line)
            if m:
                sheet.setdefault(m.group(1).lower().replace("titulo", "título"), clean(m.group(2)))
        title = sheet.get("título original")
        if not title:
            continue
        country = sheet.get("país") or ""
        spanish = bool(re.match(r"espa[ñn]a", country, re.I))
        buy = next((a["href"] for e in els for a in e.select("a[href]") if a["href"].startswith("http")), None)
        info = next((w["data-image-info"] for e in els for w in e.select("wow-image[data-image-info]")), None)
        uri = URI_RE.search(info) if info else None
        starts = set()
        for x in texts:
            for m in SHOW_RE.finditer(x):
                dd, mm = int(m.group(2)), int(m.group(3))
                if not (1 <= mm <= 12 and 1 <= dd <= 31):
                    continue
                d = date(infer_year(mm, dd, today), mm, dd)
                if d >= today:
                    starts.add(at(d, m.group(4)))
        for start in sorted(starts):
            out.append(Session(
                source="pce",
                cinema=CINEMA,
                title=title,
                start=start,
                room="Sala única",
                version="ES" if spanish else "VOSE",
                director=sheet.get("dirección"),
                year=_first_int(sheet.get("año")),
                duration_min=_first_int(sheet.get("duración")),
                ticket_url=buy,
                info_url=URL,
                poster=f"https://static.wixstatic.com/media/{uri.group(1)}" if uri else None,
            ))
    return out


def fetch() -> list[Session]:
    html = get_text(URL)
    if "título original" not in BeautifulSoup(html, "lxml").get_text().lower():
        raise ValueError("La cartelera del Pequeño Cine Estudio ya no tiene la forma esperada")
    return sessions_from(html, date.today())
