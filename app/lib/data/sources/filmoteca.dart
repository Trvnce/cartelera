import 'package:html/dom.dart';

import '../model.dart';
import '../net.dart';
import '../text.dart';
import 'source.dart';

/// Filmoteca Española — Cine Doré. Tienda sacatuentrada: 10 pases por página con fecha,
/// hora, sala y ciclo; la portada es la página 1 y el resto (/es/busqueda?&pagina=N) llega
/// hasta final de mes. Los pases aún sin venta («Próximamente») no traen botón de compra.
const _url = 'https://entradasfilmoteca.sacatuentrada.es/es';
const _page = 'https://entradasfilmoteca.sacatuentrada.es/es/busqueda?&pagina=';
const _maxPages = 12;

/// Director de la tarjeta. A veces la tienda pone delante el título original
/// («Sous les toits de Paris, René Clair»): si lo de antes de la última coma tiene palabras
/// en minúscula que no son partículas de nombre, es un título y se quita.
String? doreDirector(String sub) {
  sub = clean(sub);
  if (sub.isEmpty) return null;
  final i = sub.lastIndexOf(',');
  if (i < 0) return sub;
  const particles = {'de', 'del', 'la', 'las', 'los', 'da', 'das', 'do', 'dos', 'di', 'du', 'van', 'von', 'der', 'den', 'y', 'e', 'le', 'el', 'al', 'bin', 'ibn'};
  final head = sub.substring(0, i);
  final looksTitle = head.split(RegExp(r'\s+')).any((w) {
    if (w.isEmpty) return false;
    final c = w[0];
    return c.toLowerCase() == c && c.toUpperCase() != c && !particles.contains(w.toLowerCase());
  });
  return looksTitle ? clean(sub.substring(i + 1)) : sub;
}

/// Pases de una página de la tienda.
List<Session> doreSessions(Document doc) {
  final out = <Session>[];
  for (final card in doc.querySelectorAll('div[data-fecha]')) {
    final titleEl = card.querySelector('h2.titulo');
    final desc = txt(card.querySelector('.descripcion'));
    final m = RegExp(r'a las (\d{1,2}[:.]\d{2})\s*h\s*\((Sala\s*\d+)?\.?\s*([^)]*)\)', caseSensitive: false)
        .firstMatch(desc);
    if (titleEl == null || m == null) continue;
    final raw = txt(titleEl);
    final ym = RegExp(r'\((\d{4})\)\s*$').firstMatch(raw);
    final title = ym != null ? clean(raw.substring(0, ym.start)) : raw;
    final d = DateTime.tryParse(card.attributes['data-fecha']!);
    final start = d == null ? null : tryAt(d, m.group(1)!);
    if (start == null) continue;
    final cat = txt(card.querySelector('.categoria p'));
    final cycle = cat.isNotEmpty ? cat : clean(m.group(3));
    final links = card.querySelectorAll('.enlaces a');
    final buy = links.where((a) => !a.classes.contains('mas-info') && txt(a).toLowerCase().contains('comprar')).firstOrNull;
    final info = card.querySelector('a.mas-info');
    final img = card.querySelector('.imagen img');
    var poster = img?.attributes['data-src'] ?? img?.attributes['src'];
    if (poster != null && poster.contains('no_image')) poster = null;
    out.add(Session(
      source: 'filmoteca',
      cinema: 'Cine Doré (Filmoteca)',
      title: title,
      rawTitle: raw,
      start: start,
      room: m.group(2) != null ? clean(m.group(2)) : null,
      year: ym != null ? int.parse(ym.group(1)!) : null,
      director: doreDirector(txt(card.querySelector('h3.subtitulo'))),
      cycle: cycle.isEmpty ? null : tidyTitle(cycle.toUpperCase()),
      priceEur: 3.0,
      priceNote: 'Tarifa general del Doré (hay reducida y bonos)',
      ticketUrl: buy == null ? null : clean(buy.attributes['href']),
      infoUrl: clean(info?.attributes['href']),
      note: 'Si sale agotado en web, quedan entradas del día en taquilla (17–20 h)',
      poster: poster,
    ));
  }
  return out;
}

final filmoteca = Source(
  id: 'filmoteca',
  name: 'Cine Doré (Filmoteca)',
  url: 'https://www.cultura.gob.es/cultura/areas/cine/mc/fe/programacion-actividades/proyecciones.html',
  fetch: (Net net) async {
    final doc = parseHtml(await net.getText(_url));
    final out = doreSessions(doc);
    final pages = doc.querySelectorAll('a[href*="pagina="]')
        .map((a) => int.tryParse(RegExp(r'pagina=(\d+)').firstMatch(a.attributes['href'] ?? '')?.group(1) ?? ''))
        .whereType<int>()
        .fold(1, (a, b) => b > a ? b : a);
    final seen = {for (final s in out) s.key};
    final reader = PageReader();
    for (var p = 2; p <= pages && p <= _maxPages; p++) {
      // Una página que falla no tumba el resto del mes.
      final got = await reader.read(() async => doreSessions(parseHtml(await net.getText('$_page$p'))));
      for (final s in got ?? const <Session>[]) {
        if (seen.add(s.key)) out.add(s);
      }
    }
    return reader.finish(out, 'páginas del Doré');
  },
);
