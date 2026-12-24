import '../model.dart';
import '../net.dart';
import '../text.dart';
import 'source.dart';

/// Artistic Metropol: su web es un calendario de WordPress («The Events Calendar») con
/// API pública: un evento por pase, titulado «SALA 1: ROSE (2026) Doblada al español».
/// Se saltan los pases privados (alquiler de sala) y el curso «Estudios de cine».
/// La versión sale del título («V.O.S.E.», «Doblada al español»); si no dice nada, se deja
/// sin marcar (suelen ser películas españolas). Las entradas, en Giglon.
const _web = 'https://artisticmetropol.es/calendario-de-sesiones/';
const _api = 'https://artisticmetropol.es/wp-json/tribe/events/v1/events';
const _days = 21;
const _maxPages = 6;
const cinemaArtistic = 'Artistic Metropol';

final _title = RegExp(r'^\s*sala\s*(\d+)\s*:\s*(.+?)\s*(?:\(\s*((?:19|20)\d{2})\s*\)\s*(.*))?$', caseSensitive: false);
final _skip = RegExp(r'privad|estudios de cine|\bcurso\b|alquiler', caseSensitive: false);
final _buy = RegExp(r'''href=["']([^"']+)["']''');

/// Un evento del calendario → pase (o null si no es una proyección abierta al público).
Session? artisticSession(Map<String, dynamic> e) {
  final raw = clean(txt(parseHtml(e['title'] as String? ?? '').body));
  final start = DateTime.tryParse((e['start_date'] as String? ?? '').replaceFirst(' ', 'T'));
  if (raw.isEmpty || start == null || _skip.hasMatch(raw)) return null;
  final m = _title.firstMatch(raw);
  final room = m == null ? null : 'Sala ${m.group(1)}';
  var name = m?.group(2) ?? raw;
  final year = m?.group(3) == null ? null : int.parse(m!.group(3)!);
  final extra = clean(m?.group(4));
  final version = detectVersion([extra, name]);
  name = clean(stripVersion(name).replaceAll(RegExp(r'\s*(v\.?\s?o\.?\s?s\.?\s?e\.?|doblada al espa[ñn]ol)\s*$', caseSensitive: false), ''));
  final (title, cycle) = splitCycle(tidyTitle(name));
  final buy = _buy.firstMatch(e['description'] as String? ?? '')?.group(1)?.replaceAll('&amp;', '&');
  final img = e['image'];
  return Session(
    source: 'artistic',
    cinema: cinemaArtistic,
    title: title,
    rawTitle: raw,
    start: start,
    room: room,
    version: version,
    year: year,
    cycle: cycle,
    tags: RegExp(r'cineclub', caseSensitive: false).hasMatch(raw) ? ['ciclo'] : [],
    ticketUrl: buy,
    infoUrl: e['url'] as String?,
    poster: img is Map ? img['url'] as String? : null,
  );
}

final artistic = Source(
  id: 'artistic',
  name: cinemaArtistic,
  url: _web,
  fetch: (Net net) async {
    final t = today();
    final end = plusDays(t, _days);
    String two(int n) => n.toString().padLeft(2, '0');
    String day(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';
    String? url = '$_api?per_page=50&start_date=${day(t)}%2000:00:00&end_date=${day(end)}%2023:59:59';
    final out = <Session>[];
    final reader = PageReader();
    for (var page = 0; url != null && page < _maxPages; page++) {
      final here = url;
      final data = await reader.read(() async => await net.getJson(here) as Map<String, dynamic>);
      if (data == null) break; // sin esta no se sabe cuál es la siguiente
      final events = data['events'];
      if (events is! List) throw Exception('La API de Artistic Metropol ya no tiene la forma esperada');
      eachItem<Map<String, dynamic>>(events, (e) {
        final s = artisticSession(e);
        if (s != null) out.add(s);
      });
      url = data['next_rest_url'] as String?;
    }
    return reader.finish(out, 'páginas de Artistic Metropol');
  },
);
