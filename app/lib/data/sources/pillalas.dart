import 'package:html/dom.dart';

import '../model.dart';
import '../net.dart';
import '../text.dart';
import 'source.dart';

/// Pillalas (pillalas.com) vende las entradas de algunos cines (Zoco Majadahonda). La
/// cartelera de cada cine (`/cine/<cine>/cartelera/?fecha=AAAA-MM-DD`) es HTML limpio: una
/// ficha por película con director, duración, cartel y los pases agrupados por versión
/// («VERSIÓN ORIGINAL SUBTITULADA A CASTELLANO»), cada uno con sala, hora y compra. La
/// página enlaza los días que tienen pases (también preventas semanas vista).
const _base = 'https://www.pillalas.com';
const _maxDays = 14;

String _page(String cinema) => '$_base/cine/$cinema/cartelera/';

/// Días con pases enlazados desde la cartelera (hasta [_maxDays] días vista).
List<DateTime> pillalasDays(Document doc, String cinema, DateTime t) {
  final out = <DateTime>{};
  for (final a in doc.querySelectorAll('a[href*="fecha="]')) {
    final href = a.attributes['href']!;
    if (!href.contains('/cine/$cinema/')) continue;
    final d = DateTime.tryParse(RegExp(r'fecha=(\d{4}-\d{2}-\d{2})').firstMatch(href)?.group(1) ?? '');
    if (d != null && !d.isBefore(t) && d.difference(t).inDays <= _maxDays) out.add(d);
  }
  return out.toList()..sort();
}

/// Pases de la cartelera de un día [d]. Las horas de madrugada («00:15») son del día
/// siguiente.
List<Session> pillalasSessions(Document doc, DateTime d, String sourceId, String cinemaName) {
  final out = <Session>[];
  for (final card in doc.querySelectorAll('article.cine-movie-card')) {
    final a = card.querySelector('h2 a');
    final rawTitle = txt(a);
    if (rawTitle.isEmpty) continue;
    final title = tidyTitle(stripVersion(rawTitle));
    final director = txt(card.querySelector('.cine-movie-director strong'));
    final dur = firstInt(RegExp(r'(\d{2,3})\s*min').firstMatch(txt(card.querySelector('.movie-detail-meta')))?.group(1));
    final img = card.querySelector('.cine-movie-poster img');
    final poster = img?.attributes['data-lightbox-src'] ?? img?.attributes['src'];
    for (final block in card.querySelectorAll('.cine-version-block')) {
      final version = detectVersion([txt(block.querySelector('.cine-version-text'))]);
      for (final item in block.querySelectorAll('.cine-session-item')) {
        final link = item.querySelector('a.cine-session-time');
        final hour = txt(item.querySelector('.cine-session-hour'));
        if (link == null || !RegExp(r'^\d{1,2}[:.]\d{2}').hasMatch(hour)) continue;
        var start = at(d, hour);
        if (start.hour < 5) start = start.add(const Duration(days: 1));
        final format = txt(item.querySelector('.cine-session-format'));
        final room = txt(item.querySelector('.cine-session-room'));
        out.add(Session(
          source: sourceId,
          cinema: cinemaName,
          title: title,
          rawTitle: rawTitle,
          start: start,
          room: room.isEmpty ? null : capWords(room).replaceFirstMapped(RegExp(r'Sala 0(\d)'), (m) => 'Sala ${m[1]}'),
          version: version,
          director: director.isEmpty ? null : director,
          durationMin: dur,
          tags: [if (RegExp(r'\b3D\b').hasMatch(format)) '3D'],
          ticketUrl: absUrl(_base, link.attributes['href']),
          infoUrl: absUrl(_base, a!.attributes['href']),
          poster: poster,
        ));
      }
    }
  }
  return out;
}

Source pillalasSource({required String id, required String cinema, required String name}) => Source(
      id: id,
      name: name,
      url: _page(cinema),
      fetch: (Net net) async {
        final t = today();
        final first = parseHtml(await net.getText(_page(cinema)));
        if (first.querySelector('article.cine-movie-card, .cine-movie-content') == null &&
            first.querySelector('a[href*="fecha="]') == null) {
          throw Exception('La cartelera de $name en Pillalas ya no tiene la forma esperada');
        }
        final out = pillalasSessions(first, t, id, name);
        var failed = 0;
        final days = pillalasDays(first, cinema, t).where((d) => d != t).toList();
        for (final d in days) {
          final ds = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
          try {
            out.addAll(pillalasSessions(parseHtml(await net.getText('${_page(cinema)}?fecha=$ds')), d, id, name));
          } catch (_) {
            failed++;
          }
        }
        if (days.length >= 4 && failed * 2 > days.length) {
          throw PartialRead(out, 'Pillalas no cargó $failed de ${days.length} días de $name');
        }
        return out;
      },
    );

final zoco = pillalasSource(id: 'zoco', cinema: 'cines-zoco-de-majadahonda', name: 'Cines Zoco Majadahonda');
