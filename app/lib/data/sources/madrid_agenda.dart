import '../model.dart';
import '../net.dart';
import '../text.dart';
import 'source.dart';

/// Ayuntamiento de Madrid: agenda municipal en datos abiertos (próximos 100 días), con
/// bibliotecas municipales, centros culturales y socioculturales. Cada actividad trae su
/// tipo, y aquí solo entra «CineActividadesAudiovisuales» (nada de teatro, exposiciones…).
///
/// Medido el 16-12-2026 (1243 actividades, 47 de cine):
/// - Unas pocas «de cine» no son proyecciones (un curso, un taller de lectura, una entrega de
///   premios): se quitan por el título ([_notFilm]).
/// - Los cineclubs de las bibliotecas vienen como UNA actividad de meses (p. ej. «Cineclub
///   Buenavista», todos los jueves de octubre a junio) sin decir qué película toca cada día:
///   se descartan, porque no hay título que enseñar. Solo entran las de un solo día.
const _url =
    'https://datos.madrid.es/dataset/206974-0-agenda-eventos-culturales-100/resource/206974-0-agenda-eventos-culturales-100-json/download/206974-0-agenda-eventos-culturales-100.json';
const _cineType = 'CineActividadesAudiovisuales';

final _notFilm = RegExp(r'\b(curso|taller|talleres|entrega de premios|certamen literario|creaci[oó]n audiovisual|ficci[oó]n sonora)\b',
    caseSensitive: false, unicode: true);

/// «'Quedada de cine' Biblioteca José Saramago: Los fantasmas atacan al jefe» → título y ciclo.
/// Quita prefijos («Ciclo de cine.», «Cine infantil.», «Película.», «Cine:») y comillas.
(String, String?, int?) madridTitle(String raw) {
  var t = clean(raw);
  String? cycle;
  final dot = RegExp(r'^((?:ciclo|cine infantil|pel[ií]cula)\b[^.]{0,70})\.\s+(.+)$', caseSensitive: false, unicode: true).firstMatch(t);
  if (dot != null) {
    cycle = dot.group(1);
    t = dot.group(2)!;
  }
  final colon = RegExp(r'^(.{3,80}?):\s+(.+)$').firstMatch(t);
  if (colon != null && RegExp(r'cine|quedada|ciclo|f[oó]rum|club', caseSensitive: false).hasMatch(colon.group(1)!)) {
    cycle ??= colon.group(1);
    t = colon.group(2)!;
  }
  // «Cine en Navidad 'El origen de los guardianes'»: el título va entre comillas.
  final quoted = RegExp(r"^(.{3,60}?)\s+['‘´`](.+?)['’´`]$").firstMatch(t);
  if (quoted != null && RegExp('cine', caseSensitive: false).hasMatch(quoted.group(1)!)) {
    cycle ??= quoted.group(1);
    t = quoted.group(2)!;
  }
  t = clean(t.replaceAll(RegExp(r"^['‘´`]+|['’´`]+$"), ''));
  int? year;
  final y = RegExp(r'\s*\(((?:19|20)\d{2})\)$').firstMatch(t);
  if (y != null) {
    year = int.parse(y.group(1)!);
    t = t.substring(0, y.start);
  }
  return (t, cycle == null ? null : clean(cycle.replaceAll(RegExp(r"['‘’´`]"), '')), year);
}

/// «Biblioteca Pública Municipal José Saramago (Fuencarral-El Pardo)» → «Biblioteca José
/// Saramago (Fuencarral-El Pardo)».
String madridVenue(String raw) => clean(raw.replaceFirst(RegExp('Biblioteca Pública Municipal', caseSensitive: false), 'Biblioteca'));

List<Session> parseMadridAgenda(dynamic json, DateTime from) {
  final graph = json is Map ? json['@graph'] : null;
  if (graph is! List) throw Exception('La agenda del Ayuntamiento ya no tiene la forma esperada');
  final out = <Session>[];
  for (final e in graph) {
    if (e is! Map) continue;
    if (!'${e['@type'] ?? ''}'.endsWith(_cineType)) continue;
    final title = clean('${e['title'] ?? ''}');
    if (title.isEmpty || _notFilm.hasMatch(title)) continue;
    final start = DateTime.tryParse('${e['dtstart'] ?? ''}'.replaceFirst(' ', 'T').replaceFirst(RegExp(r'\.\d+$'), ''));
    final end = DateTime.tryParse('${e['dtend'] ?? ''}'.replaceFirst(' ', 'T').replaceFirst(RegExp(r'\.\d+$'), ''));
    if (start == null || end == null) continue;
    // Solo actividades de un día y con hora: las de meses (cineclubs) no dicen qué película.
    if (start.year != end.year || start.month != end.month || start.day != end.day) continue;
    if (start.hour == 0 && start.minute == 0) continue;
    if (start.isBefore(from)) continue;
    final venue = madridVenue('${e['event-location'] ?? ''}');
    if (venue.isEmpty) continue;
    final (name, cycle, year) = madridTitle(title);
    final free = e['free'] == 1 || e['free'] == '1';
    final price = clean('${e['price'] ?? ''}');
    final link = '${e['link'] ?? ''}'.replaceFirst('http://', 'https://');
    out.add(Session(
      source: 'madrid',
      cinema: venue,
      title: name,
      rawTitle: title,
      start: start,
      year: year,
      cycle: cycle,
      priceEur: free ? 0.0 : null,
      priceNote: free ? 'Gratis' : (price.isEmpty ? null : price),
      note: free ? 'Entrada libre hasta completar aforo' : null,
      infoUrl: link.isEmpty ? null : link,
      ticketUrl: link.isEmpty ? null : link,
    ));
  }
  return out;
}

final madridAgenda = Source(
  id: 'madrid',
  name: 'Bibliotecas y centros culturales (Ayto. de Madrid)',
  url: 'https://datos.madrid.es/dataset/206974-0-agenda-eventos-culturales-100',
  emptyIsOk: true,
  fetch: (Net net) async => parseMadridAgenda(await net.getJson(_url), today()),
);
