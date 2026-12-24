import 'package:html/dom.dart';

import '../model.dart';
import '../net.dart';
import '../text.dart';
import 'source.dart';

/// Academia de Cine: actividades de hoy a final de mes; muchas «solo para académicos» (se
/// marcan). En la última decena del mes se lee también el siguiente (/actividades/AAAA/MM/01/).
const _url = 'https://www.academiadecine.com/actividades/';

/// Pases de una página de actividades. Acepta «10/Dic · 19:00» y «Hoy · 19:00».
List<Session> academiaSessions(Document doc, DateTime t) {
  final out = <Session>[];
  for (final act in doc.querySelectorAll('.listadoActividades-actividad')) {
    final f = txt(act.querySelector('.listadoActividades-actividad-fecha'));
    final name = txt(act.querySelector('.listadoActividades-actividad-nombre'));
    final hm = RegExp(r'(\d{1,2}:\d{2})').firstMatch(f);
    if (name.isEmpty || hm == null) continue;
    DateTime d;
    final m = RegExp(r'(\d{1,2})/(\p{L}+)', unicode: true).firstMatch(f);
    final mm = m == null ? null : monthOf(m.group(2)!);
    if (m != null && mm != null) {
      final dd = int.parse(m.group(1)!);
      d = DateTime(inferYear(mm, dd, t), mm, dd);
    } else if (RegExp(r'^\s*hoy\b', caseSensitive: false).hasMatch(f)) {
      d = t;
    } else if (RegExp(r'^\s*ma[ñn]ana\b', caseSensitive: false).hasMatch(f)) {
      d = plusDays(t, 1);
    } else {
      continue;
    }
    final start = tryAt(d, hm.group(1)!);
    if (start == null || d.isBefore(t)) continue;
    final sub = txt(act.querySelector('.listadoActividades-actividad-subtitulo'));
    final exclusive = sub.toLowerCase().contains('exclusiv');
    final link = act.querySelector('a.listadoActividades-actividad-enlace')?.attributes['href'];
    out.add(Session(
      source: 'academia',
      cinema: 'Academia de Cine',
      title: name,
      start: start,
      room: 'Sala de proyecciones',
      tags: exclusive ? ['solo académicos'] : [],
      note: exclusive || sub.isEmpty ? null : sub,
      ticketUrl: exclusive ? null : link,
      infoUrl: link,
      poster: act.querySelector('.listadoActividades-actividad-imagen img')?.attributes['src'],
    ));
  }
  return out;
}

final academia = Source(
  id: 'academia',
  name: 'Academia de Cine',
  url: _url,
  fetch: (Net net) async {
    final t = today();
    final out = academiaSessions(parseHtml(await net.getText(_url)), t);
    final next = DateTime(t.year, t.month + 1, 1);
    if (next.difference(t).inDays <= 10) {
      try {
        final mm = next.month.toString().padLeft(2, '0');
        final seen = {for (final s in out) s.key};
        out.addAll(academiaSessions(parseHtml(await net.getText('$_url${next.year}/$mm/01/')), t).where((s) => seen.add(s.key)));
      } catch (_) {/* el mes siguiente aún no está */}
    }
    return out;
  },
);
