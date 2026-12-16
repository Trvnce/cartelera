import 'dart:convert';

import '../model.dart';
import '../net.dart';
import '../text.dart';
import 'source.dart';

/// Kinépolis. Cada página de kinepolis.es lleva dentro (en `Drupal.settings`) la
/// cartelera de todos sus cines de España, unas tres semanas: películas (`films`) y pases
/// (`sessions`) con cine (`complexOperator`), sala, hora UTC y atributos de versión
/// («English,es» = subtitulada en castellano; «nosubt,Spanish» = en castellano). Son ~10 MB
/// (300 KB comprimidos): se baja una vez y se lee una vez para los dos cines de Madrid.
/// Los «eventos» que no son cine (Kinepolis Live: humor, hipnosis…; conciertos, ópera,
/// ballet) se quitan. Compra: `direct-vista-redirect/<sesión>/0/<cine>/0`.
const _web = 'https://kinepolis.es';
const _images = 'https://cdn.kinepolis.es/images';

const _cinemas = <String, (String, String)>{
  'ciudad-de-la-imagen': ('KMAD', 'Kinépolis Ciudad de la Imagen (Pozuelo)'),
  'diversia': ('KALCO', 'Kinépolis Diversia (Alcobendas)'),
};

/// Eventos que no son cine: espectáculos en directo, conciertos, ópera, ballet, teatro…
final _notCinema = RegExp(r'live|concier|concert|[oó]pera|ballet|teatro|mon[oó]logo|espect[aá]culo|deporte|f[uú]tbol',
    caseSensitive: false);

/// «VOSE Love Actually» → «Love Actually».
final _versionPrefix = RegExp(r'^\s*(V\.?O\.?S\.?E\.?|VOS|V\.?O\.?)\s+');

/// Saca el objeto de `Drupal.settings` que trae `variables` (la cartelera) de la página.
Map<String, dynamic> kinepolisSettings(String html) {
  const marker = 'jQuery.extend(Drupal.settings,';
  var i = html.indexOf(marker);
  while (i >= 0) {
    final start = i + marker.length;
    final end = html.indexOf(');</script>', start);
    if (end < 0) break;
    final chunk = html.substring(start, end);
    if (chunk.contains('"current_movies"')) return jsonDecode(chunk) as Map<String, dynamic>;
    i = html.indexOf(marker, end);
  }
  throw Exception('La web de Kinépolis ya no trae su cartelera dentro');
}

/// Versión por los atributos del pase. [originalLanguage] es el idioma original de la
/// película («ES», «EN»…): en castellano sin subtítulos es «ES» si ya era española.
String? kinepolisVersion(String raw, String? originalLanguage) {
  final a = raw.split(',').map((x) => x.trim().toLowerCase()).toSet();
  final spanish = a.contains('spanish');
  if (spanish) return (originalLanguage ?? '').toUpperCase() == 'ES' ? 'ES' : 'DOBLADA';
  if (a.contains('es')) return 'VOSE';
  if (a.contains('nosubt') || a.length > 1) return 'VO';
  return null;
}

bool _isCinema(Map? event) {
  if (event == null || event['isActive'] != true) return true;
  return !_notCinema.hasMatch('${event['name'] ?? ''} ${event['shortName'] ?? ''}');
}

/// Pases de un cine ([complex], p. ej. «KMAD») a partir de los ajustes de la página.
List<Session> kinepolisSessions(Map<String, dynamic> settings, String complex, String sourceId, String cinema, DateTime t) {
  final cm = settings['variables']?['current_movies'];
  if (cm is! Map || cm['sessions'] is! List) throw Exception('La cartelera de Kinépolis ya no tiene la forma esperada');
  final films = <String, Map<String, dynamic>>{
    for (final f in (cm['films'] as List? ?? const []).cast<Map<String, dynamic>>()) '${f['id']}': f,
  };
  final out = <Session>[];
  for (final s in (cm['sessions'] as List).cast<Map<String, dynamic>>()) {
    if (s['complexOperator'] != complex || s['isPublicScreening'] == false) continue;
    final film = films['${s['film']?['id']}'];
    if (film == null || !_isCinema(s['event'] as Map?) || !_isCinema(film['event'] as Map?)) continue;
    final when = DateTime.tryParse('${s['showtime']}');
    if (when == null) continue;
    final start = madridFromEpoch(when.millisecondsSinceEpoch ~/ 1000);
    if (start.isBefore(t)) continue;
    final rawTitle = clean(film['title'] as String? ?? film['name'] as String?);
    final raw = '${s['rawSessionAttributes'] ?? ''}';
    final poster = (film['images'] as List? ?? const [])
        .cast<Map<String, dynamic>>()
        .where((m) => m['mediaType'] == 'Poster Graphic')
        .map((m) => m['url'] as String?)
        .whereType<String>()
        .firstOrNull;
    out.add(Session(
      source: sourceId,
      cinema: cinema,
      title: tidyTitle(stripVersion(rawTitle.replaceFirst(_versionPrefix, ''))),
      rawTitle: rawTitle,
      start: start,
      room: s['hall'] == null ? null : 'Sala ${s['hall']}',
      version: kinepolisVersion(raw, film['originalAudioLanguage'] as String?),
      durationMin: film['duration'] is int ? film['duration'] as int : null,
      tags: [if (RegExp(r'(^|,)3D(,|$)').hasMatch(raw)) '3D'],
      ticketUrl: '$_web/direct-vista-redirect/${s['vistaSessionId']}/0/$complex/0',
      infoUrl: '$_web/?complex=$complex',
      poster: poster == null ? null : Uri.encodeFull('$_images$poster'),
    ));
  }
  return out;
}

/// La página pesa mucho: se lee una sola vez por actualización para los dos cines.
final _parsed = Expando<Future<Map<String, dynamic>>>();

Future<Map<String, dynamic>> _settings(Net net) =>
    _parsed[net] ??= net.getText('$_web/').then(kinepolisSettings).catchError((Object e, StackTrace st) {
      _parsed[net] = null;
      return Future<Map<String, dynamic>>.error(e, st);
    });

/// Las fuentes de Kinépolis en Madrid. Su `id` es `kinepolis:<cine>`.
final kinepolisSources = <Source>[
  for (final e in _cinemas.entries)
    Source(
      id: 'kinepolis:${e.key}',
      name: e.value.$2,
      url: '$_web/?complex=${e.value.$1}',
      fetch: (Net net) async => kinepolisSessions(await _settings(net), e.value.$1, 'kinepolis:${e.key}', e.value.$2, today()),
    ),
];
