import '../model.dart';
import '../net.dart';
import '../text.dart';
import 'source.dart';

/// Cine Yelmo (Cinépolis). Su web (cineyelmo.com) pide los horarios a la API GraphQL de
/// Cinépolis con una clave pública que lleva dentro (`x-apikey`; Daniel aprobó usarla el
/// 16-12-2026). Por cine, dos consultas: `movies` (películas en cartel: título, original,
/// duración, cartel) y `billboardByCinema` (pases por película, día e idioma, con sala).
/// El idioma del pase da la versión: «SUB ESP» = VOSE; «ESP» = doblada, o castellano si
/// el título original es el mismo. Si cambian la clave, el lector falla con error claro.
const _api = 'https://api-g.cinepolis.com/v2/billboards/graphql';
const _key = 'lQM6Mkvri1iHksKKCfpAiwGXq0YUZA7Nn6XAXRPr4i13LwXo';
const _headers = {'x-apikey': _key, 'country-id': 'ES', 'language': 'es'};
const _web = 'https://cineyelmo.com/es';

const _cinemas = <String, String>{
  'ideal-madrid': 'Yelmo Ideal',
  'la-vaguada-madrid': 'Yelmo La Vaguada',
  'tresaguas-madrid': 'Yelmo TresAguas (Alcorcón)',
  'premium-parque-corredor-madrid': 'Yelmo Premium Parque Corredor (Torrejón)',
  'planetocio-madrid': 'Yelmo Planetocio (Collado Villalba)',
  'cinepolis-plaza-norte-2': 'Yelmo Plaza Norte 2 (San Sebastián de los Reyes)',
  'plenilunio-madrid': 'Yelmo Plenilunio',
  'islazul-madrid': 'Yelmo Islazul',
  'lesix-luxury-cineyelmo': 'Yelmo Luxury Lesix (Rivas)',
  'palafox-luxury-madrid': 'Yelmo Luxury Palafox',
  'rivas-h2o-madrid': 'Yelmo Rivas H2O',
};

const _moviesQuery = r'''query Movies($countryId: String!, $category: String, $cinemas: String, $limit: Int, $isAbsoluteMediaPath: Boolean) {
  movies(countryId: $countryId, category: $category, cinemas: $cinemas, limit: $limit, isAbsoluteMediaPath: $isAbsoluteMediaPath) {
    edges { node { id name originalName length releaseDate media { code type sizes { large } } } }
  }
}''';

const _billboardQuery = r'''query Billboard($countryId: String!, $cinemaId: String!, $timezone: String!, $isAbsoluteExperiencePath: Boolean) {
  billboardByCinema(countryId: $countryId, cinemaId: $cinemaId, timezone: $timezone, isAbsoluteExperiencePath: $isAbsoluteExperiencePath) {
    schedules { cinemaId movieId dates { date languages { language displayLanguage showtimes {
      format { name } sessionId datetime screen experience { name } availability } } } }
  }
}''';

/// Versión de un pase por su idioma.
String? yelmoVersion(String? language, {required bool sameTitle}) => switch ((language ?? '').trim().toUpperCase()) {
      'SUB ESP' || 'VOSE' => 'VOSE',
      'ESP' => sameTitle ? 'ES' : 'DOBLADA',
      'ORI' || 'ING' => 'VO',
      _ => null,
    };

List<Map<String, dynamic>> _edges(Map<String, dynamic> movies) =>
    ((movies['data']?['movies']?['edges']) as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();

/// Películas con pases en la cartelera del cine que no vienen en la lista de películas.
Set<String> yelmoMissingMovies(Map<String, dynamic> movies, Map<String, dynamic> billboard) {
  final known = {for (final e in _edges(movies)) if (e['node'] is Map) '${e['node']['id']}'};
  final schedules = billboard['data']?['billboardByCinema']?['schedules'];
  if (schedules is! List) return const {};
  return {for (final s in schedules.whereType<Map>()) if (!known.contains('${s['movieId']}')) '${s['movieId']}'};
}

/// Une dos respuestas de películas (en cartel y próximos estrenos).
Map<String, dynamic> mergeYelmoMovies(Map<String, dynamic> a, Map<String, dynamic> b) => {
      'data': {
        'movies': {'edges': [..._edges(a), ..._edges(b)]},
      },
    };

/// Pases de un cine a partir de las dos respuestas. [t] es hoy.
List<Session> yelmoSessions(
    Map<String, dynamic> movies, Map<String, dynamic> billboard, String sourceId, String cinemaId, String cinema, DateTime t) {
  final films = <String, Map<String, dynamic>>{
    for (final e in ((movies['data']?['movies']?['edges']) as List? ?? const []).cast<Map<String, dynamic>>())
      if (e['node'] is Map) '${e['node']['id']}': (e['node'] as Map).cast<String, dynamic>(),
  };
  final schedules = billboard['data']?['billboardByCinema']?['schedules'];
  if (schedules is! List) throw Exception('La API de Yelmo ya no tiene la forma esperada');
  final out = <Session>[];
  for (final s in schedules.cast<Map<String, dynamic>>()) {
    final movieId = '${s['movieId']}';
    final f = films[movieId];
    final name = clean(f?['name'] as String?);
    final rawTitle = name.isEmpty ? capWords(movieId.replaceAll('-', ' ')) : name;
    final original = clean(f?['originalName'] as String?);
    final same = original.isEmpty || normTitle(original) == normTitle(rawTitle);
    final poster = ((f?['media'] as List?) ?? const [])
        .cast<Map<String, dynamic>>()
        .where((m) => m['code'] == 'poster')
        .map((m) => m['sizes']?['large'] as String?)
        .whereType<String>()
        .firstOrNull;
    for (final d in (s['dates'] as List? ?? const []).cast<Map<String, dynamic>>()) {
      for (final l in (d['languages'] as List? ?? const []).cast<Map<String, dynamic>>()) {
        final version = yelmoVersion(l['language'] as String?, sameTitle: same);
        for (final st in (l['showtimes'] as List? ?? const []).cast<Map<String, dynamic>>()) {
          final start = DateTime.tryParse('${st['datetime']}');
          if (start == null || start.isBefore(t)) continue;
          final format = clean(st['format']?['name'] as String?);
          final screen = clean('${st['screen'] ?? ''}');
          out.add(Session(
            source: sourceId,
            cinema: cinema,
            title: tidyTitle(stripVersion(rawTitle)),
            rawTitle: rawTitle,
            start: DateTime(start.year, start.month, start.day, start.hour, start.minute),
            room: screen.isEmpty ? null : (RegExp(r'^\d+$').hasMatch(screen) ? 'Sala $screen' : screen),
            version: version,
            durationMin: firstInt(f?['length'] as String?),
            tags: [if (format.toUpperCase().contains('3D')) '3D'],
            ticketUrl: '$_web/asientos?country=es&cinema=$cinemaId&selected=$cinemaId&movie=$movieId&session=${st['sessionId']}',
            infoUrl: '$_web?cinema=$cinemaId',
            poster: poster,
          ));
        }
      }
    }
  }
  return out;
}

String _id(String cinemaId) => 'yelmo:${cinemaId.replaceFirst(RegExp(r'-madrid$'), '')}';

Source _source(String cinemaId, String name) => Source(
      id: _id(cinemaId),
      name: name,
      url: '$_web?cinema=$cinemaId',
      fetch: (Net net) async {
        Future<Map<String, dynamic>> ask(String query, Map<String, Object> vars) async =>
            (await net.postJson(_api, {'query': query, 'variables': vars}, headers: _headers) as Map).cast<String, dynamic>();
        final movies = await ask(_moviesQuery,
            {'countryId': 'ES', 'category': 'now-playing', 'cinemas': cinemaId, 'limit': 100, 'isAbsoluteMediaPath': true});
        final board = await ask(_billboardQuery,
            {'countryId': 'ES', 'cinemaId': cinemaId, 'timezone': 'Europe/Madrid', 'isAbsoluteExperiencePath': true});
        if (board['errors'] != null) throw Exception('La API de Yelmo ha respondido con error');
        // Las preventas y los reestrenos (p. ej. «El viaje de Chihiro») tienen pases pero no
        // están en «now-playing», sino en «coming-soon»: sin esto salían sin cartel y con el
        // título sacado del identificador.
        if (yelmoMissingMovies(movies, board).isNotEmpty) {
          try {
            final soon = await ask(_moviesQuery,
                {'countryId': 'ES', 'category': 'coming-soon', 'cinemas': cinemaId, 'limit': 100, 'isAbsoluteMediaPath': true});
            return yelmoSessions(mergeYelmoMovies(movies, soon), board, _id(cinemaId), cinemaId, name, today());
          } catch (_) {
            // Sin la lista de próximos estrenos, esos pases salen igual, sin cartel.
          }
        }
        return yelmoSessions(movies, board, _id(cinemaId), cinemaId, name, today());
      },
    );

/// Las fuentes de Yelmo, una por cine. Su `id` es `yelmo:<cine>`.
final yelmoSources = <Source>[for (final e in _cinemas.entries) _source(e.key, e.value)];
