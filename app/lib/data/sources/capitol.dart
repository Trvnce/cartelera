import 'package:html/dom.dart';

import '../model.dart';
import '../net.dart';
import '../text.dart';
import 'source.dart';

/// Cine Capitol Gran Vía: `/es/cine/` lista las películas en cartel y cada ficha
/// (`/es/cartelera/<película>/`) trae, en «Comprar entradas», una pestaña por día
/// (`data-tabs-go="20261216"`) con los pases («15:45 (2D)») y su enlace de compra
/// (admit-one). El resto de la web (teatro, musicales, monólogos) no se lee.
const _base = 'https://www.capitolgranvia.com';
const _list = '$_base/es/cine/';
const cinemaCapitol = 'Cine Capitol Gran Vía';

/// Fichas de película enlazadas desde la lista de cine.
List<String> capitolFilmPages(Document doc) => {
      for (final a in doc.querySelectorAll('a[href*="/es/cartelera/"]'))
        absUrl(_base, a.attributes['href']!.split('#').first)!,
    }.toList();

/// Pases de una ficha. [t] es hoy.
List<Session> capitolSessions(Document doc, String url, DateTime t) {
  final rawTitle = txt(doc.querySelector('article header h1') ?? doc.querySelector('h1'));
  if (rawTitle.isEmpty) return const [];
  final title = tidyTitle(stripVersion(rawTitle));
  final dur = firstInt(RegExp(r'(\d{2,3})\s*min', caseSensitive: false).firstMatch(txt(doc.querySelector('article footer')))?.group(1));
  final poster = doc
          .querySelectorAll('.m-thumbnails img')
          .where((i) => (i.attributes['alt'] ?? '').toLowerCase().contains('cartel'))
          .firstOrNull
          ?.attributes['src'] ??
      doc.querySelector('meta[property="og:image"]')?.attributes['content'];
  final out = <Session>[];
  for (final sec in doc.querySelectorAll('#comprar-entradas [data-tabs]')) {
    final d = DateTime.tryParse(sec.attributes['data-tabs'] ?? '');
    if (d == null || d.isBefore(t)) continue;
    for (final a in sec.querySelectorAll('a[href]')) {
      final label = txt(a.querySelector('span') ?? a);
      final hm = RegExp(r'\d{1,2}[:.]\d{2}').firstMatch(label);
      if (hm == null) continue;
      final extra = RegExp(r'\(([^)]*)\)').firstMatch(label)?.group(1) ?? '';
      out.add(Session(
        source: 'capitol',
        cinema: cinemaCapitol,
        title: title,
        rawTitle: rawTitle,
        start: at(d, hm.group(0)!),
        version: detectVersion([extra, rawTitle]),
        durationMin: dur,
        tags: [if (RegExp(r'\b3D\b', caseSensitive: false).hasMatch(extra)) '3D'],
        ticketUrl: a.attributes['href'],
        infoUrl: url,
        poster: poster,
      ));
    }
  }
  return out;
}

final capitol = Source(
  id: 'capitol',
  name: cinemaCapitol,
  url: _list,
  fetch: (Net net) async {
    final t = today();
    final list = parseHtml(await net.getText(_list));
    final pages = capitolFilmPages(list);
    if (pages.isEmpty) throw Exception('La cartelera de Capitol ya no tiene la forma esperada');
    final out = <Session>[];
    var failed = 0;
    for (final url in pages) {
      try {
        out.addAll(capitolSessions(parseHtml(await net.getText(url)), url, t));
      } catch (_) {
        failed++;
      }
    }
    if (failed > 0 && failed * 2 >= pages.length) {
      throw PartialRead(out, 'No cargaron $failed de ${pages.length} películas de Capitol');
    }
    return out;
  },
);
