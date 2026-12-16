import 'package:html/parser.dart' as hp;

import '../model.dart';
import '../net.dart';
import '../text.dart';
import 'source.dart';

/// Museo Reina Sofía: la portada de actividades es una web Gatsby y sus datos están en
/// /page-data/actividades/page-data.json (lista de actividades con categoría, sala y
/// fechas en segundos Unix). Solo entra la categoría «Cine y vídeo» (id 31): los
/// encuentros, seminarios o visitas no, aunque se hagan en la misma sala del Sabatini.
/// En el título, los nombres de las películas van en cursiva: «Manolo Millares.
/// <em>Millares, 1970</em> y Frédéric Rossif. <em>Morir en Madrid</em>».
const _base = 'https://www.museoreinasofia.es';
const _cinemaName = 'Museo Reina Sofía';

String _plain(String? html) => clean(hp.parseFragment(html ?? '').text);

List<Session> parseReinaSofia(dynamic json, DateTime from) {
  dynamic paragraphs = json;
  for (final k in ['result', 'pageContext', 'node', 'data', 'content', 'paragraphs']) {
    paragraphs = paragraphs is Map ? paragraphs[k] : null;
  }
  if (paragraphs is! List) throw Exception('La agenda del Reina Sofía ya no tiene la forma esperada');
  final out = <Session>[];
  final seen = <String>{};
  for (final p in paragraphs) {
    final acts = (((p as Map?)?['entity'] as Map?)?['activities'] as Map?)?['data'];
    if (acts is! List) continue;
    for (final a in acts.whereType<Map>()) {
      final cats = [for (final c in (a['categories'] as List? ?? const [])) '${(c as Map?)?['entity']?['id'] ?? ''}'];
      if (!cats.contains('31')) continue;
      final path = '${a['url']?['path'] ?? ''}';
      if (path.isEmpty || !seen.add(path)) continue;
      final titleHtml = '${a['title']?['value'] ?? ''}';
      final full = _plain(titleHtml);
      final films = [for (final em in hp.parseFragment(titleHtml).querySelectorAll('em')) clean(em.text)]
          .where((s) => s.length > 1)
          .toList();
      final title = films.isEmpty ? full : films.join(' + ');
      final subtitle = _plain(a['subtitle']?['value'] as String?);
      final src = '${a['mainMedia']?['entity']?['image']?['originalSrc'] ?? ''}';
      final poster = src.isEmpty ? null : 'https://recursos.museoreinasofia.es/styles/small_landscape/public$src.webp';
      final url = absUrl(_base, path)!;
      for (final ev in (a['events'] as List? ?? const []).whereType<Map>()) {
        final room = clean('${ev['entity']?['location']?['entity']?['name'] ?? ''}');
        for (final d in (ev['entity']?['dates'] as List? ?? const [])) {
          final secs = (d as Map?)?['entity']?['date'];
          if (secs is! int) continue;
          final start = madridFromEpoch(secs);
          if (start.isBefore(from)) continue;
          out.add(Session(
            source: 'reinasofia',
            cinema: _cinemaName,
            title: title,
            rawTitle: full,
            start: start,
            room: room.isEmpty ? null : room,
            cycle: subtitle.isEmpty ? null : subtitle,
            note: films.length > 1 || full != title ? full : null,
            infoUrl: url,
            ticketUrl: url,
            poster: poster,
          ));
        }
      }
    }
  }
  return out;
}

final reinaSofia = Source(
  id: 'reinasofia',
  name: _cinemaName,
  url: '$_base/actividades',
  // Entre ciclos puede no haber cine programado.
  emptyIsOk: true,
  fetch: (Net net) async => parseReinaSofia(await net.getJson('$_base/page-data/actividades/page-data.json'), today()),
);
