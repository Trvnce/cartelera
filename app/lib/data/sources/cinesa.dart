import '../model.dart';
import '../net.dart';
import '../text.dart';
import 'source.dart';

/// Cinesa. Su web (cinesa.es) pide los horarios a la API de Vista (OCAPI) con un permiso
/// de acceso genérico («Web Host», caduca a las 12 h) que lleva cada página dentro
/// (`window.initialData.api.authToken`); Daniel aprobó usarlo el 16-12-2026. Se lee ese
/// permiso de la portada, luego los días con pases (`film-screening-dates`) y los pases
/// de cada día de los 14 cines de Madrid a la vez (`showtimes/by-business-date/<día>`), con
/// sala, película, director y atributos («Vose» = VOSE; «Es Nuestro Cine» = española). Los
/// eventos que no son cine (ópera, ballet, conciertos, teatro) se quitan.
const _web = 'https://www.cinesa.es';
const _api = 'https://vwc.cinesa.es/WSVistaWebClient/ocapi/v1';

/// Días que se leen (los hay sueltos meses vista: preventas).
const _days = 14;

/// Dirección de la ficha en su web cuando no coincide con el id.
const _slugs = {'loranca': 'plaza-loranca-2', 'las-rozas': 'heron-city-las-rozas'};

const _cinemas = <String, (String, String)>{
  'loranca': ('001', 'Cinesa Loranca (Fuenlabrada)'),
  'parquesur': ('005', 'Cinesa Parquesur (Leganés)'),
  'las-rosas': ('015', 'Cinesa Las Rosas'),
  'proyecciones': ('018', 'Cinesa Proyecciones'),
  'xanadu': ('019', 'Cinesa Xanadú (Arroyomolinos)'),
  'la-moraleja': ('025', 'Cinesa La Moraleja (Alcobendas)'),
  'equinoccio': ('026', 'Cinesa Equinoccio (Majadahonda)'),
  'principe-pio': ('027', 'Cinesa Príncipe Pío'),
  'las-rozas': ('034', 'Cinesa Las Rozas'),
  'la-gavia': ('048', 'Cinesa La Gavia'),
  'mendez-alvaro': ('123', 'Cinesa Méndez Álvaro'),
  'manoteras': ('124', 'Cinesa Manoteras'),
  'nassica': ('125', 'Cinesa Nassica (Getafe)'),
  'oasiz': ('138', 'Cinesa Oasiz (Torrejón)'),
};

/// Eventos, géneros o títulos que no son cine.
final _notCinema = RegExp(r'\b([oó]pera|ballet|concierto|concert|teatro|mon[oó]logo|espect[aá]culo|en directo|live)\b',
    caseSensitive: false);

/// El permiso de acceso que lleva la página de Cinesa.
String cinesaToken(String html) {
  final m = RegExp(r'"authToken"\s*:\s*"([^"]+)"').firstMatch(html);
  if (m == null) throw Exception('La web de Cinesa ya no trae su permiso de acceso');
  return m.group(1)!;
}

String? _text(Object? v) => v is Map ? clean(v['text'] as String?) : null;

/// Pases de un cine ([siteId], p. ej. «027») a partir de las respuestas de cada día.
List<Session> cinesaSessions(List<Map<String, dynamic>> days, String siteId, String sourceId, String cinema, DateTime t) {
  final out = <Session>[];
  for (final day in days) {
    final rd = day['relatedData'];
    final shows = day['showtimes'];
    if (rd is! Map || shows is! List) throw Exception('La API de Cinesa ya no tiene la forma esperada');
    Map<String, Map<String, dynamic>> byId(String key) => {
          for (final x in (rd[key] as List? ?? const []).cast<Map<String, dynamic>>()) '${x['id']}': x,
        };
    final films = byId('films'), screens = byId('screens'), people = byId('castAndCrew');
    final attrs = {for (final a in byId('attributes').entries) a.key: _text(a.value['name']) ?? ''};
    final genres = {for (final g in byId('genres').entries) g.key: _text(g.value['name']) ?? ''};
    final events = {for (final e in byId('events').entries) e.key: _text(e.value['name']) ?? ''};
    for (final s in shows.cast<Map<String, dynamic>>()) {
      if (s['siteId'] != siteId) continue;
      final f = films['${s['filmId']}'];
      if (f == null) continue;
      final rawTitle = _text(f['title']) ?? '';
      final eventText = [events['${s['eventId']}'], events['${f['eventId']}']].whereType<String>().join(' ');
      final genreText = [for (final g in (f['genreIds'] as List? ?? const [])) genres['$g'] ?? ''].join(' ');
      if (_notCinema.hasMatch('$eventText $genreText') || RegExp(r'^\s*([oó]pera|ballet|concierto)\b', caseSensitive: false).hasMatch(rawTitle)) {
        continue;
      }
      final when = DateTime.tryParse('${s['schedule']?['startsAt']}');
      if (when == null) continue;
      final start = madridFromEpoch(when.millisecondsSinceEpoch ~/ 1000);
      if (start.isBefore(t)) continue;
      final names = {for (final a in (s['attributeIds'] as List? ?? const [])) (attrs['$a'] ?? '').toLowerCase()};
      final directors = [
        for (final c in (f['castAndCrew'] as List? ?? const []).cast<Map<String, dynamic>>())
          if ((c['roles'] as List? ?? const []).contains('Director'))
            clean('${people['${c['castAndCrewMemberId']}']?['name']?['givenName'] ?? ''} '
                '${people['${c['castAndCrewMemberId']}']?['name']?['familyName'] ?? ''}'),
      ].where((d) => d.isNotEmpty).toList();
      final release = f['externalIds']?['moviexchangeReleaseId'];
      out.add(Session(
        source: sourceId,
        cinema: cinema,
        title: tidyTitle(stripVersion(rawTitle)),
        rawTitle: rawTitle,
        start: start,
        room: _text(screens['${s['screenId']}']?['name']),
        version: names.contains('vose') ? 'VOSE' : (names.contains('es nuestro cine') ? 'ES' : null),
        director: directors.isEmpty ? null : directors.join(', '),
        durationMin: f['runtimeInMinutes'] is int ? f['runtimeInMinutes'] as int : null,
        tags: [if (names.contains('3d') || s['requires3dGlasses'] == true) '3D'],
        ticketUrl: '$_web/compra/butacas/?showtimeId=${s['id']}',
        infoUrl: '$_web/cines/',
        poster: release == null ? null : 'https://film-cdn.moviexchange.com/api/cdn/release/$release/media/Poster?width=400',
      ));
    }
  }
  return out;
}

/// Los días de pases de los 14 cines, leídos una vez por actualización para todos.
final _loaded = Expando<Future<List<Map<String, dynamic>>>>();

Future<List<Map<String, dynamic>>> _load(Net net) async {
  final token = cinesaToken(await net.getText('$_web/'));
  final headers = {'Authorization': 'Bearer $token', 'Accept': 'application/json'};
  final sites = [for (final c in _cinemas.values) 'siteIds=${c.$1}'].join('&');
  final dates = await net.getJson('$_api/film-screening-dates?$sites', headers: headers);
  final list = (dates is Map ? dates['filmScreeningDates'] : null);
  if (list is! List) throw Exception('La API de Cinesa ya no tiene la forma esperada');
  final days = [for (final d in list.cast<Map<String, dynamic>>()) '${d['businessDate']}']..sort();
  final out = <Map<String, dynamic>>[];
  for (final d in days.take(_days)) {
    out.add((await net.getJson('$_api/showtimes/by-business-date/$d?$sites', headers: headers) as Map).cast<String, dynamic>());
  }
  return out;
}

Future<List<Map<String, dynamic>>> _days14(Net net) => _loaded[net] ??= _load(net).catchError((Object e, StackTrace st) {
      _loaded[net] = null;
      return Future<List<Map<String, dynamic>>>.error(e, st);
    });

/// Las fuentes de Cinesa en Madrid, una por cine. Su `id` es `cinesa:<cine>`.
final cinesaSources = <Source>[
  for (final e in _cinemas.entries)
    Source(
      id: 'cinesa:${e.key}',
      name: e.value.$2,
      url: '$_web/cines/${_slugs[e.key] ?? e.key}/',
      fetch: (Net net) async => cinesaSessions(await _days14(net), e.value.$1, 'cinesa:${e.key}', e.value.$2, today()),
    ),
];
