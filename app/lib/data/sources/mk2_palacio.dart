import 'package:html/dom.dart';

import '../model.dart';
import '../net.dart';
import '../text.dart';
import 'source.dart';

/// mk2 Palacio de Hielo: /es/cartelera es una sola página servida desde el servidor con
/// una pestaña por día («Hoy», «Mañana», «Viernes 11/12»…) y, debajo de cada una, sus
/// películas (cartel, título, director, duración, edad, «ESTRENO») con sus pases: hora,
/// marca («VOSE», «Directo», «TEATRO EN VIVO»… o nada) y enlace de compra
/// (ReservaEntradas). No publica sala ni precio. Una sola petición por actualización: su
/// robots.txt pide 20 s entre peticiones, así que no se leen las fichas.
///
/// Medido el 09-12-2026: 8 días completos (26-51 pases/día) y luego eventos sueltos
/// semanas vista. eCartelera solo daba 2 días sueltos de este cine.
const _site = 'https://www.mk2palaciodehielo.es/';
const _url = '${_site}es/cartelera';
const cinemaMk2Palacio = 'mk2 Palacio de Hielo';

/// Días que se leen, como eCartelera (a partir del 8.º solo hay eventos sueltos).
const mk2DaysAhead = 10;

/// Antes de esta hora, un pase es la madrugada siguiente al día de su pestaña.
const _lateNightHour = 6;

/// Fecha de una pestaña: «Hoy» (0), «Mañana» (1) o «Viernes 11/12».
DateTime? _tabDate(String label, String? num, DateTime t) {
  final n = int.tryParse(num ?? '');
  final l = label.toLowerCase();
  if (n == 0 || l == 'hoy') return t;
  if (n == 1 || l == 'mañana') return DateTime(t.year, t.month, t.day + 1);
  final m = RegExp(r'(\d{1,2})\s*/\s*(\d{1,2})').firstMatch(label);
  if (m == null) return null;
  final dd = int.parse(m.group(1)!), mm = int.parse(m.group(2)!);
  if (mm < 1 || mm > 12 || dd < 1 || dd > 31) return null;
  return DateTime(inferYear(mm, dd, t), mm, dd);
}

/// Dirección absoluta del cartel: la página lleva `<base href="https://www.mk2palaciodehielo.es/">`
/// y los carteles son relativos («data/fotos/jpg004tz.jpg»).
String? _abs(String? src, String base) {
  if (src == null || src.trim().isEmpty) return null;
  return Uri.parse(base).resolve(src.trim()).toString();
}

/// Lee la cartelera entera. [t] es hoy. Lanza un error si la página no tiene pestañas de
/// días: ha cambiado de forma y no hay que darla por vacía.
List<Session> mk2PalacioSessions(Document doc, DateTime t) {
  final tabs = doc.querySelectorAll('.rotulo_dia');
  if (tabs.isEmpty) throw Exception('La cartelera de mk2 Palacio de Hielo ya no tiene la forma esperada');
  final base = doc.querySelector('base')?.attributes['href'] ?? _site;
  final last = plusDays(t, mk2DaysAhead);
  final out = <Session>[];
  for (final tab in tabs) {
    final num = tab.attributes['data-num'];
    final d = _tabDate(txt(tab), num, t);
    if (d == null || d.isBefore(t) || d.isAfter(last)) continue;
    final box = doc.querySelector('.contenedor_cines.cines-$num');
    if (box == null) continue;
    for (final f in box.querySelectorAll('.horarios')) {
      final title = txt(f.querySelector('p.gibsonT b') ?? f.querySelector('p.gibsonT'));
      if (title.isEmpty) continue;
      final lines = f.querySelectorAll('p.gibsonL').map(txt).toList();
      final dir = lines.where((x) => x.startsWith('de ')).map((x) => clean(x.substring(3))).firstOrNull;
      final dur = lines.where((x) => RegExp(r'^\d+\s*min').hasMatch(x)).map(firstInt).firstOrNull;
      final premiere = f.querySelector('.cartel-novedad') != null;
      final info = f.querySelector('.peli a')?.attributes['href'];
      final poster = _abs(f.querySelector('.peli img')?.attributes['src'], base);
      for (final a in f.querySelectorAll('.horas a')) {
        final mark = txt(a.querySelector('span'));
        final hm = RegExp(r'(\d{1,2})[:.](\d{2})').firstMatch(txt(a).replaceFirst(mark, ''));
        if (hm == null) continue;
        var start = tryAt(d, hm.group(0)!);
        if (start == null) continue;
        if (start.hour < _lateNightHour) start = plusDays(start, 1);
        // Solo «VOSE» es una versión; sin marca se deja sin marcar (no se supone doblada).
        final version = RegExp(r'^v\.?o\.?s\.?e\.?$', caseSensitive: false).hasMatch(mark) ? 'VOSE' : null;
        out.add(Session(
          source: 'mk2palacio',
          cinema: cinemaMk2Palacio,
          title: tidyTitle(title),
          start: start,
          version: version,
          director: dir == null || dir.isEmpty || dir.toLowerCase() == 'varios' ? null : dir,
          durationMin: dur,
          tags: [if (premiere) 'estreno', if (mark.isNotEmpty && version == null) mark.toLowerCase()],
          ticketUrl: a.attributes['href'],
          infoUrl: info ?? _url,
          poster: poster,
        ));
      }
    }
  }
  return out;
}

final mk2Palacio = Source(
  id: 'mk2palacio',
  name: cinemaMk2Palacio,
  url: _url,
  fetch: (Net net) async => mk2PalacioSessions(parseHtml(await net.getText(_url)), today()),
);
