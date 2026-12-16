import 'dart:convert';

import '../model.dart';
import '../net.dart';
import '../text.dart';
import 'source.dart';

/// Odeon Multicines: cada cine tiene su página (`odeonmulticines.com/<cine>/`) y la web
/// trae dentro los datos de toda la cartelera (unos 9 días) en un JSON (`<script
/// data-page="app">`, de Inertia): películas (`inertia__shows`) y pases por día
/// (`inertia__sessions`) con sala y formato. La versión original sale en el formato
/// («Digital VOSE», «Atmos VOSE»); si no, la película va doblada salvo que su idioma
/// original sea el castellano (`og_language_id` 1). Compra: `/<cine>/show/<id>?session=<id>`.
const _base = 'https://odeonmulticines.com';

const _cinemas = <String, String>{
  'odeon-sambil': 'Odeon Sambil (Leganés)',
  'odeon-alcala-norte': 'Odeon Alcalá Norte',
  'odeon-gran-plaza-2': 'Odeon Gran Plaza 2 (Majadahonda)',
  'odeon-tres-cantos': 'Odeon Tres Cantos',
};

/// Idiomas originales que cuentan como castellano (1 = español; 2 sale en películas
/// españolas como «Burundanga»).
const _spanish = {1, 2};

/// Pases de una página de cine de Odeon. [t] es hoy: lo anterior se descarta.
List<Session> odeonSessions(String html, String slug, String sourceId, String cinema, DateTime t) {
  final doc = parseHtml(html);
  final raw = doc.querySelector('script[data-page="app"]')?.text;
  if (raw == null) throw Exception('La página de $cinema ya no trae sus datos');
  final props = (jsonDecode(raw) as Map<String, dynamic>)['props'] as Map<String, dynamic>;
  final shows = <String, Map<String, dynamic>>{
    for (final s in (props['inertia__shows'] as List? ?? const []).cast<Map<String, dynamic>>()) '${s['id']}': s,
  };
  final out = <Session>[];
  for (final g in (props['inertia__sessions'] as List? ?? const []).cast<Map<String, dynamic>>()) {
    final show = shows['${g['show_id']}'];
    if (show == null) continue;
    final rawTitle = clean(show['title'] as String?);
    final title = tidyTitle(stripVersion(rawTitle));
    final lang = show['og_language_id'];
    final days = g['sessions'];
    if (days is! Map) continue;
    for (final list in days.values) {
      for (final s in (list as List).cast<Map<String, dynamic>>()) {
        final start = DateTime.tryParse((s['showtime'] ?? s['time'] ?? '').toString().replaceFirst(' ', 'T'));
        if (start == null || start.isBefore(t)) continue;
        if (s['is_shown_online'] == false) continue;
        final format = clean(s['format_name'] as String?);
        final version = detectVersion([format, rawTitle]) ?? (_spanish.contains(lang) ? 'ES' : 'DOBLADA');
        final room = clean(s['auditorium_name'] as String?)
            .replaceFirstMapped(RegExp(r'^sala\s*0*(\d+)', caseSensitive: false), (m) => 'Sala ${m[1]}');
        out.add(Session(
          source: sourceId,
          cinema: cinema,
          title: title,
          rawTitle: rawTitle,
          start: DateTime(start.year, start.month, start.day, start.hour, start.minute),
          room: room.isEmpty ? null : room,
          version: version,
          year: int.tryParse('${show['year'] ?? ''}'),
          durationMin: show['duration'] is int ? show['duration'] as int : null,
          tags: [if (RegExp(r'\b3D\b', caseSensitive: false).hasMatch(format)) '3D'],
          ticketUrl: '$_base/$slug/show/${show['id']}?session=${s['id']}',
          infoUrl: '$_base/$slug/show/${show['id']}',
          poster: show['poster'] as String?,
        ));
      }
    }
  }
  return out;
}

/// Las fuentes de Odeon, una por cine. Su `id` es `odeon:<cine>`.
final odeonSources = <Source>[
  for (final e in _cinemas.entries)
    Source(
      id: 'odeon:${e.key.replaceFirst('odeon-', '')}',
      name: e.value,
      url: '$_base/${e.key}/',
      fetch: (Net net) async =>
          odeonSessions(await net.getText('$_base/${e.key}/'), e.key, 'odeon:${e.key.replaceFirst('odeon-', '')}', e.value, today()),
    ),
];
