import '../model.dart';
import '../net.dart';
import '../text.dart';
import 'source.dart';

/// Sala Berlanga: su API de WordPress lista las actividades de cine (categoría 11) y cada
/// ficha trae «18 de Noviembre - 18:15h», si están agotadas, ciclo y datos.
const _api =
    'https://salaberlanga.com/wp-json/wp/v2/actividad?categoria-ciclo=11&per_page=40&orderby=modified&_fields=id,link,title,modified';
const _tickets = 'https://cine.entradas.com/cine/madrid/sala-berlanga/sesiones?showAllDates=true';
final _when = RegExp(r'(\d{1,2})\s+de\s+(\p{L}+)\s*-\s*(\d{1,2}[:.]\d{2})', caseSensitive: false, unicode: true);

/// Duración de la ficha: «90'», «107 min», «90 min.».
int? berlangaDuration(String x) {
  final m = RegExp(r"^(\d+)\s*(?:['’]|min\.?)$", caseSensitive: false).firstMatch(x.trim());
  return m == null ? null : int.parse(m.group(1)!);
}

final berlanga = Source(
  id: 'berlanga',
  name: 'Sala Berlanga',
  url: 'https://salaberlanga.com/programacion/',
  fetch: (Net net) async {
    final t = today();
    final out = <Session>[];
    final reader = PageReader();
    for (final act in (await net.getJson(_api) as List).cast<Map<String, dynamic>>()) {
      final title = tidyTitle(txt(parseHtml((act['title'] as Map)['rendered'] as String).body));
      final link = act['link'] as String;
      final doc = await reader.read(() async => parseHtml(await net.getText(link)));
      if (doc == null) continue;
      final bar = doc.querySelector('.barra-nar-ficha');
      if (bar == null) continue;
      final barText = txt(bar);
      final soldOut = barText.toLowerCase().contains('agotad');
      final buy = bar.querySelectorAll('a').where((a) => (a.attributes['href'] ?? '').contains('entradas.com')).firstOrNull;
      final dataEl = doc.querySelector('.ficha-actividad-date');
      final fields = (dataEl?.text ?? '').split('|').map(clean).where((x) => x.isNotEmpty).toList();
      final year = fields.where((x) => RegExp(r'^(19|20)\d{2}$').hasMatch(x)).map(int.parse).firstOrNull;
      final dur = fields.map(berlangaDuration).whereType<int>().firstOrNull;
      // Género («Comedia»): ni duración, ni edad («Apta para…», «No recomendada…»), ni versión.
      final kind = fields.skip(1).where((x) =>
          RegExp(r'[a-z]').hasMatch(x) &&
          berlangaDuration(x) == null &&
          !RegExp(r'^(V\.?O.*|VOSE|Castellano)$|apta|recomendad|p[uú]blicos|menores', caseSensitive: false).hasMatch(x)).firstOrNull;
      // «Coloquio posterior con…» va en el texto de la ficha.
      final talk = RegExp(r'(Coloquio posterior[^.]{0,160})', caseSensitive: false).firstMatch(txt(doc.querySelector('main') ?? doc.body))?.group(1);
      final cycle = txt(doc.querySelector('.ficha-actividad span a'));
      final og = doc.querySelector('meta[property="og:image"]')?.attributes['content'];
      for (final m in _when.allMatches(barText)) {
        final mon = monthOf(m.group(2)!);
        if (mon == null) continue;
        final day = int.parse(m.group(1)!);
        // La ficha no da el año: un pase de octubre visto en diciembre ya pasó (la API
        // también devuelve actividades antiguas), no es del año que viene.
        final d = DateTime(inferYear(mon, day, t), mon, day);
        if (d.isBefore(t) || d.difference(t).inDays > 150) continue;
        final start = tryAt(d, m.group(3)!);
        if (start == null) continue;
        final note = [kind, if (talk != null) clean(talk), if (soldOut) 'Entradas agotadas en web'].whereType<String>().join(' · ');
        out.add(Session(
          source: 'berlanga',
          cinema: 'Sala Berlanga',
          title: title,
          start: start,
          room: 'Sala única',
          version: detectVersion([fields.join(' ')]),
          year: year,
          durationMin: dur,
          cycle: cycle.isEmpty ? null : cycle,
          note: note.isEmpty ? null : note,
          ticketUrl: buy?.attributes['href'] ?? _tickets,
          infoUrl: link,
          poster: og,
        ));
      }
    }
    return reader.finish(out, 'fichas de la Berlanga');
  },
);
