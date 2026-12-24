import 'package:html/dom.dart';

import '../model.dart';
import '../net.dart';
import '../text.dart';
import 'source.dart';

/// Pequeño Cine Estudio: web en Wix (/en-cartel) con la semana entera. Cada película es un
/// elemento de una lista de Wix: todos sus trozos llevan el mismo sufijo en el id
/// (`comp-…__uuid`): cartel, días («V04/12-19.15h»), ficha («Título original …<br>Año
/// 2026<br>…<br>País Polonia») y botón de compra (Fever). Todo se proyecta en versión
/// original: VOSE si no es española, ES si lo es. Sala única.
///
/// SensaCine también lo tiene, pero solo da el día de hoy y marca «doblada» lo que es VOSE.
const _url = 'https://www.pcineestudio.es/en-cartel';
const cinemaPce = 'Pequeño Cine Estudio';

final _show = RegExp(r'\b([LMXJVSD])\s*(\d{1,2})\s*/\s*(\d{1,2})\s*-\s*(\d{1,2}[:.]\d{2})\s*h?', caseSensitive: false);
final _item = RegExp(r'__([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})$');
final _imgUri = RegExp(r'"uri"\s*:\s*"([^"]+)"');

/// Texto de un bloque de Wix con un salto por cada <br> o párrafo.
String _lines(Element e) {
  final h = e.innerHtml.replaceAll(RegExp(r'<br\s*/?>|</p>|</h\d>|</li>', caseSensitive: false), '\n');
  return parseHtml(h).body?.text ?? '';
}

List<Session> pceSessions(Document doc, DateTime t) {
  final items = <String, List<Element>>{};
  for (final el in doc.querySelectorAll('[id]')) {
    final m = _item.firstMatch(el.id);
    if (m != null) items.putIfAbsent(m.group(1)!, () => []).add(el);
  }
  final out = <Session>[];
  for (final els in items.values) {
    final texts = els.where((e) => e.attributes['data-testid'] == 'richTextElement').map(_lines).toList();
    final sheetText = texts.where((x) => RegExp(r't[ií]tulo original', caseSensitive: false).hasMatch(x)).firstOrNull;
    if (sheetText == null) continue;
    final sheet = <String, String>{};
    for (final line in sheetText.split('\n').map(clean)) {
      final m = RegExp(r'^(t[ií]tulo original|año|duración|país|dirección)\.?\s+(.+)$', caseSensitive: false, unicode: true).firstMatch(line);
      if (m != null) sheet.putIfAbsent(m.group(1)!.toLowerCase(), () => clean(m.group(2)));
    }
    final title = sheet['título original'] ?? sheet['titulo original'];
    if (title == null || title.isEmpty) continue;
    final country = sheet['país'];
    final spanish = country != null && RegExp(r'^espa[ñn]a', caseSensitive: false).hasMatch(country);
    final buy = els.expand((e) => e.querySelectorAll('a[href]')).map((a) => a.attributes['href']!).where((h) => h.startsWith('http')).firstOrNull;
    final imgInfo = els.expand((e) => e.querySelectorAll('wow-image[data-image-info]')).map((w) => w.attributes['data-image-info']!).firstOrNull;
    final uri = imgInfo == null ? null : _imgUri.firstMatch(imgInfo)?.group(1);
    final starts = <DateTime>{};
    for (final x in texts) {
      for (final m in _show.allMatches(x)) {
        final dd = int.parse(m.group(2)!), mm = int.parse(m.group(3)!);
        if (mm < 1 || mm > 12 || dd < 1 || dd > 31) continue;
        final d = DateTime(inferYear(mm, dd, t), mm, dd);
        final start = tryAt(d, m.group(4)!);
        if (start != null && !d.isBefore(t)) starts.add(start);
      }
    }
    for (final start in starts.toList()..sort()) {
      out.add(Session(
        source: 'pce',
        cinema: cinemaPce,
        title: title,
        start: start,
        room: 'Sala única',
        version: spanish ? 'ES' : 'VOSE',
        director: sheet['dirección'],
        year: firstInt(sheet['año']),
        durationMin: firstInt(sheet['duración']),
        ticketUrl: buy,
        infoUrl: _url,
        poster: uri == null ? null : 'https://static.wixstatic.com/media/$uri',
      ));
    }
  }
  return out;
}

final pce = Source(
  id: 'pce',
  name: cinemaPce,
  url: _url,
  fetch: (Net net) async {
    final doc = parseHtml(await net.getText(_url));
    if (!(doc.body?.text ?? '').toLowerCase().contains('título original')) {
      throw Exception('La cartelera del Pequeño Cine Estudio ya no tiene la forma esperada');
    }
    return pceSessions(doc, today());
  },
  emptyIsOk: true,
);
