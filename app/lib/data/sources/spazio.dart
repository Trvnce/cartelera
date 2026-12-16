import 'dart:convert';

import 'package:html/dom.dart';

import '../model.dart';
import '../net.dart';
import '../text.dart';
import 'source.dart';

/// Spazio Cines (Parla). La portada lista la cartelera y cada ficha trae los pases con su
/// sala («mié, 16/12 · Sala 5: 18:00»). Solo publica el día en curso (medido el 16-12-2026)
/// y no dice la versión.
const _base = 'https://www.spaziocines.es/';
const _name = 'Spazio Cines (Parla)';

/// La web es UTF-8, pero corta las sinopsis largas por la mitad de una tilde. Se tolera ese
/// carácter roto: releer la página entera como Latin-1 estropearía el resto («Â·»).
Document spazioPage(List<int> bytes) => parseHtml(utf8.decode(bytes, allowMalformed: true));

/// Fichas de la cartelera. Las de «Próximamente» no llevan horas y se saltan.
List<String> spazioFilmPages(Document doc) => [
      for (final c in doc.querySelectorAll('.peli'))
        if (c.querySelector('.horas') != null) ?absUrl(_base, c.querySelector('a')?.attributes['href']),
    ];

/// Pases de una ficha. [t] es hoy (la web no da el año).
List<Session> spazioSessions(Document doc, String url, DateTime t) {
  final rawTitle = txt(doc.querySelector('.ficha h1'));
  if (rawTitle.isEmpty) return const [];
  final info = txt(doc.querySelector('.ficha p'));
  final out = <Session>[];
  for (final li in doc.querySelectorAll('.ficha ul.horas li')) {
    final s = txt(li);
    final m = RegExp(r'(\d{1,2})/(\d{1,2})(?:\s*·\s*([^:]+))?:').firstMatch(s);
    if (m == null) continue;
    final day = int.parse(m[1]!), month = int.parse(m[2]!);
    final d = DateTime(inferYear(month, day, t), month, day);
    for (final h in RegExp(r'\d{1,2}:\d{2}').allMatches(s.substring(m.end))) {
      out.add(Session(
        source: 'spazio',
        cinema: _name,
        title: tidyTitle(stripVersion(rawTitle)),
        rawTitle: rawTitle,
        start: at(d, h[0]!),
        room: m[3] == null ? null : clean(m[3]),
        version: detectVersion([rawTitle]),
        durationMin: firstInt(RegExp(r'(\d+)\s*min').firstMatch(info)?.group(1)),
        tags: [if (RegExp(r'\b3D\b', caseSensitive: false).hasMatch(rawTitle)) '3D'],
        ticketUrl: url,
        infoUrl: url,
        poster: absUrl(_base, doc.querySelector('.ficha img')?.attributes['src']),
      ));
    }
  }
  return out;
}

final spazio = Source(
  id: 'spazio',
  name: _name,
  url: _base,
  emptyIsOk: true, // de noche ya no quedan pases del día
  fetch: (Net net) async {
    final doc = spazioPage(await net.getBytes(_base));
    if (doc.querySelector('.pelis') == null) throw Exception('La web de Spazio ya no tiene la forma esperada');
    final pages = spazioFilmPages(doc);
    final out = <Session>[];
    var failed = 0;
    for (final url in pages) {
      try {
        out.addAll(spazioSessions(spazioPage(await net.getBytes(url)), url, today()));
      } catch (_) {
        failed++;
      }
    }
    if (failed > 0) throw PartialRead(out, 'Spazio no cargó $failed de ${pages.length} películas');
    return out;
  },
);
