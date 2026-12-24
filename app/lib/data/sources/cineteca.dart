import '../model.dart';
import '../net.dart';
import '../text.dart';
import 'source.dart';

/// Cineteca Madrid: /programacion para saber qué títulos hay (ciclo y sección) y la ficha
/// de cada uno para sala, horas y enlace de compra. En su formulario «to» es el inicio
/// y «since» el fin (nombres cruzados en la web).
const _base = 'https://www.cinetecamadrid.com';

String _ymd(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Versión según el campo «Idioma» de la ficha.
/// «Versión original en español y japonés con subtítulos en español» → VOSE;
/// «Versión original en español» → ES; «Sin diálogos» → nada.
String? cinetecaVersion(String lang) {
  final l = lang.toLowerCase();
  if (l.isEmpty || l.contains('sin di')) return null;
  if (RegExp(r'subt[ií]tul').hasMatch(l)) return 'VOSE';
  if (RegExp(r'(original|idioma:)\s*(en\s+)?(espa[ñn]ol|castellano)\s*$').hasMatch(l.replaceAll('.', ''))) return 'ES';
  return detectVersion([lang]);
}

final cineteca = Source(
  id: 'cineteca',
  name: 'Cineteca Madrid',
  url: '$_base/programacion',
  fetch: (Net net) async {
    final t = today();
    final end = plusDays(t, 7);
    final films = <String, Map<String, Object?>>{};
    for (var page = 0; page < 8; page++) {
      final doc = parseHtml(await net.getText('$_base/programacion?to=${_ymd(t)}&since=${_ymd(end)}&page=$page'));
      final items = doc.querySelectorAll('.content-wrap .field-name-node-title a');
      if (items.isEmpty) break;
      var added = 0;
      for (final a in items) {
        var wrap = a.parent;
        while (wrap != null && !wrap.classes.contains('content-wrap')) {
          wrap = wrap.parent;
        }
        final href = absUrl(_base, a.attributes['href'])!;
        if (films.containsKey(href) || wrap == null) continue;
        added++;
        final prog = txt(wrap.querySelector('.field-name-field-program a'));
        final sec = txt(wrap.querySelector('.field-name-field-parent-section a'));
        films[href] = {
          'title': txt(a),
          'cycle': prog.isEmpty ? null : tidyTitle(prog),
          'section': sec.isEmpty ? null : tidyTitle(sec),
          'duration': firstInt(txt(wrap.querySelector('.field-name-field-duration'))),
        };
      }
      if (added == 0) break;
    }

    final out = <Session>[];
    final reader = PageReader();
    for (final e in films.entries) {
      final doc = await reader.read(() async => parseHtml(await net.getText(e.key)));
      if (doc == null) continue;
      final box = doc.querySelector('.sb-sessions__items');
      if (box == null) continue;
      final buy = doc.querySelector('.field--name-field-ticketing-links a');
      final poster = doc.querySelector('.field-name-field-poster a');
      String? director;
      int? year;
      final pt = poster?.attributes['title'];
      // Ficha: director, año e idioma en sus campos («Idioma: V.O.S.E.», «Formato: 16mm»).
      final dirField = txt(doc.querySelector('.field--name-field-director'));
      if (dirField.isNotEmpty && !RegExp(r'^varios', caseSensitive: false).hasMatch(dirField)) director = dirField;
      year = firstInt(txt(doc.querySelector('.field--name-field-ano-filmacion')));
      final lang = txt(doc.querySelector('.field-name-field-language'));
      final version = cinetecaVersion(lang);
      final fmt = txt(doc.querySelector('.field-name-field-format')).replaceFirst(RegExp(r'^Formato:\s*', caseSensitive: false), '');
      final fmtTag = RegExp(r'^(16|35|70)\s*mm$', caseSensitive: false).firstMatch(fmt);
      if (pt != null && (director == null || year == null)) {
        final pm = RegExp(r'\(([^()]*)\)\s*$').firstMatch(pt);
        if (pm != null) {
          final parts = pm.group(1)!.split(',').map(clean).toList();
          if (year == null && parts.isNotEmpty && RegExp(r'^\d{4}$').hasMatch(parts.last)) year = int.parse(parts.last);
          // «(Sébastien Laudenbach | Francia, Luxemburgo, 2026)» o «(Director, País, 2026)».
          if (director == null && parts.length >= 3) director = clean(parts.first.split('|').first);
        }
      }
      int? month;
      int? day;
      for (final el in box.querySelectorAll('h2, h4, ul')) {
        final s = txt(el);
        if (el.localName == 'h2') {
          month = monthOf(s);
        } else if (el.localName == 'h4') {
          day = firstInt(s);
        } else if (el.localName == 'ul' && month != null && day != null) {
          final hours = el.querySelectorAll('.sb-sessions__date-hours-hour');
          final rooms = el.querySelectorAll('.sb-sessions__date-hours-space');
          for (var i = 0; i < hours.length; i++) {
            final d = DateTime(inferYear(month, day), month, day);
            final start = tryAt(d, txt(hours[i]));
            if (start == null || d.isBefore(t)) continue;
            out.add(Session(
              source: 'cineteca',
              cinema: 'Cineteca Madrid',
              title: e.value['title'] as String,
              start: start,
              room: i < rooms.length ? txt(rooms[i]) : null,
              year: year,
              director: director,
              version: version,
              tags: fmtTag != null ? ['${fmtTag.group(1)} mm'] : [],
              durationMin: e.value['duration'] as int?,
              cycle: e.value['cycle'] as String?,
              section: e.value['section'] as String?,
              ticketUrl: buy?.attributes['href'],
              infoUrl: e.key,
              poster: absUrl(_base, poster?.attributes['href']),
            ));
          }
        }
      }
    }
    return reader.finish(out, 'películas de Cineteca');
  },
);
