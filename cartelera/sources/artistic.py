"""Artistic Metropol.

Su web es un calendario de WordPress («The Events Calendar») con API pública: un evento
por pase, titulado «SALA 1: ROSE (2026) Doblada al español». Se saltan los pases
privados (alquiler de sala) y el curso «Estudios de cine». La versión sale del título
(«V.O.S.E.», «Doblada al español»); si no dice nada, se deja sin marcar (suelen ser
películas españolas). Las entradas, en Giglon."""
from __future__ import annotations

import html as htmllib
import re
from datetime import date, datetime, timedelta

from ..http import get_json
from ..model import Session
from ..text import clean, detect_version, split_cycle, strip_version, tidy_title

WEB = "https://artisticmetropol.es/calendario-de-sesiones/"
API = "https://artisticmetropol.es/wp-json/tribe/events/v1/events"
CINEMA = "Artistic Metropol"
DAYS = 21
MAX_PAGES = 6

TITLE_RE = re.compile(r"^\s*sala\s*(\d+)\s*:\s*(.+?)\s*(?:\(\s*((?:19|20)\d{2})\s*\)\s*(.*))?$", re.I)
SKIP_RE = re.compile(r"privad|estudios de cine|\bcurso\b|alquiler", re.I)
BUY_RE = re.compile(r"""href=["']([^"']+)["']""")


def session_from(e: dict) -> Session | None:
    raw = clean(htmllib.unescape(re.sub(r"<[^>]+>", " ", e.get("title") or "")))
    try:
        start = datetime.strptime(e.get("start_date") or "", "%Y-%m-%d %H:%M:%S")
    except ValueError:
        return None
    if not raw or SKIP_RE.search(raw):
        return None
    m = TITLE_RE.match(raw)
    room = f"Sala {m.group(1)}" if m else None
    name = m.group(2) if m else raw
    year = int(m.group(3)) if m and m.group(3) else None
    extra = clean(m.group(4)) if m else ""
    version = detect_version(extra, name)
    name = clean(re.sub(r"\s*(v\.?\s?o\.?\s?s\.?\s?e\.?|doblada al espa[ñn]ol)\s*$", "", strip_version(name), flags=re.I))
    title, cycle = split_cycle(tidy_title(name))
    buy = BUY_RE.search(e.get("description") or "")
    img = e.get("image")
    return Session(
        source="artistic",
        cinema=CINEMA,
        title=title,
        raw_title=raw,
        start=start,
        room=room,
        version=version,
        year=year,
        cycle=cycle,
        tags=["ciclo"] if re.search(r"cineclub", raw, re.I) else [],
        ticket_url=htmllib.unescape(buy.group(1)) if buy else None,
        info_url=e.get("url"),
        poster=img.get("url") if isinstance(img, dict) else None,
    )


def fetch() -> list[Session]:
    t = date.today()
    end = t + timedelta(days=DAYS)
    url = f"{API}?per_page=50&start_date={t:%Y-%m-%d}%2000:00:00&end_date={end:%Y-%m-%d}%2023:59:59"
    out: list[Session] = []
    for _ in range(MAX_PAGES):
        data = get_json(url)
        events = data.get("events")
        if not isinstance(events, list):
            raise ValueError("La API de Artistic Metropol ya no tiene la forma esperada")
        out.extend(s for e in events if (s := session_from(e)))
        url = data.get("next_rest_url")
        if not url:
            break
    return out
