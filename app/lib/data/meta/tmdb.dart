import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../model.dart' show normTitle;
import 'film_meta.dart';

/// Clave de TMDB, metida al compilar: `--dart-define=TMDB_API_KEY=…` (en GitHub, el secreto
/// del mismo nombre). Sirve la clave de la API (v3) o el token de lectura (v4). Sin ella, la
/// app funciona igual pero sin sinopsis, reparto ni pósters de TMDB.
const tmdbApiKey = String.fromEnvironment('TMDB_API_KEY');

/// Lo que se sabe de la película en la cartelera, para buscarla en TMDB.
class FilmQuery {
  const FilmQuery({required this.title, this.director, this.year, this.durationMin, this.imdbId});
  final String title;
  final String? director;
  final int? year;
  final int? durationMin;
  final String? imdbId;
}

/// Cliente mínimo de TMDB: busca una película de la cartelera y trae su ficha en español.
class TmdbClient {
  TmdbClient(this.key, {http.Client? client}) : _http = client ?? http.Client();

  final String key;
  final http.Client _http;

  static const _base = 'https://api.themoviedb.org/3';

  /// Token v4 (un JWT) o clave v3.
  bool get _bearer => key.startsWith('eyJ');

  void close() => _http.close();

  Future<Map<String, dynamic>?> _get(String path, [Map<String, String> q = const {}]) async {
    final params = {...q, if (!_bearer) 'api_key': key};
    final uri = Uri.parse('$_base$path').replace(queryParameters: params.isEmpty ? null : params);
    for (var attempt = 0; attempt < 3; attempt++) {
      final r = await _http.get(uri, headers: {
        'Accept': 'application/json',
        if (_bearer) 'Authorization': 'Bearer $key',
      }).timeout(const Duration(seconds: 20));
      if (r.statusCode == 429) {
        await Future<void>.delayed(Duration(seconds: 2 * (attempt + 1)));
        continue;
      }
      if (r.statusCode == 404) return null;
      if (r.statusCode != 200) throw TmdbException('HTTP ${r.statusCode}');
      return jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    }
    throw TmdbException('HTTP 429');
  }

  Map<String, String>? _countryNames;

  /// Nombres de país en español (una sola petición por sesión).
  Future<Map<String, String>> _countries() async {
    if (_countryNames != null) return _countryNames!;
    try {
      final uri = Uri.parse('$_base/configuration/countries')
          .replace(queryParameters: {'language': 'es-ES', if (!_bearer) 'api_key': key});
      final r = await _http.get(uri, headers: {if (_bearer) 'Authorization': 'Bearer $key'});
      if (r.statusCode == 200) {
        final list = jsonDecode(utf8.decode(r.bodyBytes)) as List;
        return _countryNames = {
          for (final c in list.cast<Map<String, dynamic>>())
            c['iso_3166_1'] as String: (c['native_name'] as String?) ?? (c['english_name'] as String? ?? ''),
        };
      }
    } catch (_) {}
    return _countryNames = {};
  }

  /// Busca la película y devuelve su ficha; `null` si no hay un candidato fiable.
  Future<FilmMeta> lookup(FilmQuery q, DateTime now) async {
    final match = await _match(withDirectorFromTitle(q), now);
    if (match == null) return FilmMeta(checkedAt: now);
    final meta = await _details(match.id, confident: match.confident, now: now);
    // Mejor sin ficha que con la de otra película: si el emparejamiento no es seguro y la
    // duración que da el cine no cuadra con la de TMDB, se descarta.
    if (!match.confident && !durationFits(q.durationMin, meta.runtime)) return FilmMeta(checkedAt: now);
    return meta;
  }

  /// Películas que encajan con lo que se ha escrito, como las ordena TMDB (las más
  /// conocidas primero). Para elegir a mano la de una entrada.
  Future<List<TmdbHit>> search(String query, {int max = 6}) async {
    final q = cleanTitle(query);
    if (q.length < 2) return const [];
    final r = await _get('/search/movie', {'query': q, 'language': 'es-ES', 'include_adult': 'false'});
    return [
      for (final m in (r?['results'] as List? ?? const []).cast<Map<String, dynamic>>().take(max))
        TmdbHit(
          id: (m['id'] as num).toInt(),
          title: (m['title'] as String?)?.trim().isNotEmpty == true ? m['title'] as String : (m['original_title'] as String? ?? ''),
          originalTitle: m['original_title'] as String?,
          year: int.tryParse((m['release_date'] as String? ?? '').split('-').first),
          posterPath: m['poster_path'] as String?,
          votes: (m['vote_count'] as num?)?.toInt() ?? 0,
        ),
    ];
  }

  Future<({int id, bool confident})?> _match(FilmQuery q, DateTime now) async {
    // 1. Con el id de IMDb (algunos cines lo publican), sin dudas.
    final imdb = q.imdbId?.trim();
    if (imdb != null && RegExp(r'^tt\d+$').hasMatch(imdb)) {
      final found = await _get('/find/$imdb', {'external_source': 'imdb_id'});
      final movies = (found?['movie_results'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
      if (movies.isNotEmpty) return (id: (movies.first['id'] as num).toInt(), confident: true);
    }
    // 2. Por título; si no sale, con lo que va tras «Ciclo X:» o entre comillas.
    // Un programa («Corto + Largo», «Cortometraje: …») o un título sacado de dentro de otro
    // (tras «Ciclo:», entre comillas) es una suposición: solo vale con pruebas (año exacto,
    // director o estreno reciente), nunca por ser el único con ese nombre.
    final program = isProgram(q.title);
    final variants = titleVariants(q.title);
    for (var i = 0; i < variants.length; i++) {
      final m = await _matchTitle(variants[i], q, now, guess: program || i > 0);
      if (m != null) return m;
    }
    return null;
  }

  Future<({int id, bool confident})?> _matchTitle(String title, FilmQuery q, DateTime now, {bool guess = false}) async {
    final results = <Map<String, dynamic>>[];
    final seen = <int>{};
    Future<void> search(Map<String, String> extra) async {
      final r = await _get('/search/movie', {'query': title, 'language': 'es-ES', 'include_adult': 'false', ...extra});
      for (final m in (r?['results'] as List? ?? const []).cast<Map<String, dynamic>>()) {
        if (seen.add((m['id'] as num).toInt())) results.add(m);
      }
    }

    if (q.year != null) await search({'year': '${q.year}'});
    if (results.isEmpty || q.director != null) await search(const {});
    if (results.isEmpty) return null;

    final want = normTitle(title);
    final dirWanted = q.director == null ? <String>{} : nameWords(q.director!);
    final candidates = <({Map<String, dynamic> m, int score, bool exact, bool close, int? year, double pop})>[];
    for (final m in results.take(10)) {
      final t = normTitle(m['title'] as String? ?? '');
      final o = normTitle(m['original_title'] as String? ?? '');
      final exact = t == want || o == want;
      final close = exact || t.startsWith(want) || o.startsWith(want) || (want.startsWith(t) && t.length > 3);
      final y = int.tryParse((m['release_date'] as String? ?? '').split('-').first);
      final pop = (m['popularity'] as num?)?.toDouble() ?? 0;
      var score = exact ? 50 : close ? 20 : 0;
      if (q.year != null && y != null) {
        final d = (q.year! - y).abs();
        score += d == 0 ? 30 : d == 1 ? 15 : -30;
      }
      score += pop.clamp(0, 10).round();
      candidates.add((m: m, score: score, exact: exact, close: close, year: y, pop: pop));
    }
    candidates.sort((a, b) => b.score.compareTo(a.score));

    // Con el director publicado por el cine, se confirma en los créditos de los mejores,
    // aunque el título no se parezca (en TMDB puede estar con otro título: «Fallen Angels»
    // es «Ángeles caídos»).
    // Estrenos tan recientes que TMDB aún no tiene su equipo: no se pueden confirmar ni
    // descartar por el director.
    final noCrew = <int>{};
    if (dirWanted.isNotEmpty) {
      for (final c in candidates.take(8)) {
        final id = (c.m['id'] as num).toInt();
        final credits = await _get('/movie/$id/credits');
        final dirs = [
          for (final p in (credits?['crew'] as List? ?? const []).cast<Map<String, dynamic>>())
            if (p['job'] == 'Director') ...[p['name'] as String? ?? '', p['original_name'] as String? ?? ''],
        ];
        if (dirs.any((d) => nameWords(d).intersection(dirWanted).isNotEmpty)) return (id: id, confident: true);
        if (dirs.isEmpty) noCrew.add(id);
      }
    }

    // De estreno: un cine que no da año ni director casi siempre pone una película de
    // ahora. Si de las que se llaman igual solo una es de estos dos últimos años, es esa.
    bool recent(int? y) => y == null ? false : y >= now.year - 2 && y <= now.year + 1;

    final close = candidates.where((c) => c.close).toList();
    if (close.isEmpty) return null;
    final best = close.first;
    final exacts = close.where((c) => c.exact).toList();
    final id = (best.m['id'] as num).toInt();
    if (q.year != null) {
      // Con año: el mismo título y el año exacto (o ±1 si el cine no dio director).
      final y = best.year;
      if (!best.exact || y == null) return null;
      final d = (q.year! - y).abs();
      if (d == 0) return (id: id, confident: dirWanted.isEmpty);
      return d == 1 && dirWanted.isEmpty ? (id: id, confident: false) : null;
    }
    if (dirWanted.isNotEmpty) {
      // El director no sale en ningún candidato: vale el único de ese título que es de
      // estreno y aún no tiene equipo en TMDB.
      final fresh = exacts.where((c) => noCrew.contains((c.m['id'] as num).toInt()) && (c.year == null || recent(c.year)));
      return fresh.length == 1 ? (id: (fresh.single.m['id'] as num).toInt(), confident: false) : null;
    }
    if (!best.exact) return null;
    // Sin año ni director: un único candidato con ese título…
    // (con algo de público en TMDB: un telefilme con tres votos no se da por bueno), …
    // (sacado de dentro de otro título, solo si es muy conocido: un clásico de un ciclo), …
    final votes1 = exacts.length == 1 ? ((exacts.single.m['vote_count'] as num?)?.toInt() ?? 0) : 0;
    if (exacts.length == 1 && (guess ? votes1 >= 100 : votes1 >= 50 || recent(exacts.single.year))) {
      return (id: id, confident: false);
    }
    // …o el único de estreno de los que se llaman igual…
    final fresh = exacts.where((c) => recent(c.year)).toList();
    if (fresh.length == 1) return (id: (fresh.single.m['id'] as num).toInt(), confident: false);
    if (exacts.length < 2 || guess) return null;
    // …o un clásico que es, con mucho, el más conocido de los que se llaman igual.
    exacts.sort((a, b) => b.pop.compareTo(a.pop));
    final votes = (exacts.first.m['vote_count'] as num?)?.toInt() ?? 0;
    if (votes >= 300 && exacts.first.pop >= 3 * exacts[1].pop) {
      return (id: (exacts.first.m['id'] as num).toInt(), confident: false);
    }
    return null;
  }

  Future<FilmMeta> _details(int id, {required bool confident, required DateTime now}) async {
    final d = await _get('/movie/$id', {
      'language': 'es-ES',
      'append_to_response': 'credits,external_ids,videos',
      'include_video_language': 'es,en,null',
    });
    if (d == null) return FilmMeta(checkedAt: now);
    var overview = (d['overview'] as String?)?.trim();
    if (overview == null || overview.isEmpty) {
      final en = await _get('/movie/$id', {'language': 'en-US'});
      overview = (en?['overview'] as String?)?.trim();
    }
    final credits = d['credits'] as Map<String, dynamic>? ?? const {};
    final crew = (credits['crew'] as List? ?? const []).cast<Map<String, dynamic>>();
    final cast = (credits['cast'] as List? ?? const []).cast<Map<String, dynamic>>();
    final countryNames = await _countries();
    final countries = [
      for (final c in (d['production_countries'] as List? ?? const []).cast<Map<String, dynamic>>())
        countryNames[c['iso_3166_1']] ?? (c['name'] as String? ?? ''),
    ].where((c) => c.isNotEmpty).toList();
    final videos = ((d['videos'] as Map<String, dynamic>?)?['results'] as List? ?? const []).cast<Map<String, dynamic>>();
    String? trailer;
    for (final lang in const ['es', 'en', null]) {
      final v = videos.where((v) =>
          v['site'] == 'YouTube' && v['type'] == 'Trailer' && (lang == null || v['iso_639_1'] == lang));
      if (v.isNotEmpty) {
        trailer = v.first['key'] as String?;
        break;
      }
    }
    final votes = (d['vote_count'] as num?)?.toInt() ?? 0;
    return FilmMeta(
      checkedAt: now,
      tmdbId: id,
      imdbId: ((d['external_ids'] as Map?)?['imdb_id'] as String?) ?? d['imdb_id'] as String?,
      title: d['title'] as String?,
      originalTitle: d['original_title'] as String?,
      year: int.tryParse((d['release_date'] as String? ?? '').split('-').first),
      runtime: ((d['runtime'] as num?)?.toInt() ?? 0) > 0 ? (d['runtime'] as num).toInt() : null,
      overview: overview == null || overview.isEmpty ? null : overview,
      genres: [for (final g in (d['genres'] as List? ?? const []).cast<Map<String, dynamic>>()) g['name'] as String],
      countries: countries,
      directors: [for (final p in crew) if (p['job'] == 'Director') p['name'] as String],
      cast: [for (final p in cast.take(6)) p['name'] as String],
      posterPath: d['poster_path'] as String?,
      trailerKey: trailer,
      // Con pocos votos la nota no dice nada.
      tmdbRating: votes >= 20 ? (d['vote_average'] as num?)?.toDouble() : null,
      tmdbVotes: votes,
      confident: confident,
    );
  }
}

/// Una película encontrada en TMDB al buscar por título.
class TmdbHit {
  const TmdbHit({required this.id, required this.title, this.originalTitle, this.year, this.posterPath, this.votes = 0});
  final int id;
  final String title;
  final String? originalTitle;
  final int? year;
  final String? posterPath;
  final int votes;

  String? get posterUrl => posterPath == null ? null : 'https://image.tmdb.org/t/p/w780$posterPath';

  /// ¿Se llama exactamente así (en español o en su idioma)?
  bool named(String title) {
    final want = normTitle(cleanTitle(title));
    return want.isNotEmpty && (normTitle(this.title) == want || normTitle(originalTitle ?? '') == want);
  }
}

class TmdbException implements Exception {
  TmdbException(this.message);
  final String message;
  @override
  String toString() => 'TMDB: $message';
}

/// Título de la cartelera sin lo que añaden los cines («(V.O.S.E.)», «+ coloquio», «35 mm»…).
String cleanTitle(String t) {
  var s = t.replaceAll(RegExp(r'\s*[\(\[][^\)\]]*[\)\]]'), ' ');
  s = s.split(RegExp(r'\s+[\+|–—]\s+|\s+-\s+')).first;
  s = s.replaceAll(RegExp(r'\b(v\.?o\.?s\.?e\.?|v\.?o\.?|35\s?mm|70\s?mm|4k|3d)\b', caseSensitive: false), ' ');
  return s.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// La duración del cine y la de TMDB cuadran (o falta alguna). El cine redondea, suma
/// presentaciones y cortos: se admite hasta un cuarto de diferencia (mínimo 20 min).
bool durationFits(int? cinema, int? tmdb) {
  if (cinema == null || tmdb == null || cinema <= 0 || tmdb <= 0) return true;
  final tol = (cinema * 0.25).clamp(20, 60);
  return (cinema - tmdb).abs() <= tol;
}

/// Sesión con varias películas o con un corto delante: «Cortometraje: La boda +
/// Largometraje: Los niños salvajes», «Corto + Largo».
bool isProgram(String raw) =>
    RegExp(r'\s\+\s|(corto|largo)metraje\s*:', caseSensitive: false).hasMatch(raw);

/// «Cigarrillos, coches y carreteras - Pablo Sangüesa»: si el cine no da director pero el
/// título acaba en « - Nombre Apellido», ese es el director.
FilmQuery withDirectorFromTitle(FilmQuery q) {
  if (q.director != null && q.director!.trim().isNotEmpty) return q;
  final m = RegExp(r'\s[-–—]\s+([^\-–—:()\d]{3,40})$').firstMatch(q.title.trim());
  if (m == null) return q;
  final name = m.group(1)!.trim();
  final words = name.split(RegExp(r'\s+'));
  final looksLikeName = words.length >= 2 &&
      words.length <= 4 &&
      words.every((w) => w.isNotEmpty && w[0].toUpperCase() == w[0] && w[0].toLowerCase() != w[0]);
  if (!looksLikeName) return q;
  return FilmQuery(title: q.title, director: name, year: q.year, durationMin: q.durationMin, imdbId: q.imdbId);
}

/// Los títulos que se prueban, por orden: el limpio y, si el cine antepone un ciclo
/// («Sesión TETA: Wild Horse Nine», «Centenario Azcona: "La escopeta nacional"»), lo que
/// va entre comillas o tras los dos puntos.
List<String> titleVariants(String raw) {
  final out = <String>[];
  void add(String t) {
    final c = cleanTitle(t);
    if (c.length >= 2 && !out.contains(c)) out.add(c);
  }

  // En un programa con corto y largo, la película es el largometraje.
  final feature = RegExp(r'largometraje\s*:\s*(.+)', caseSensitive: false).firstMatch(raw);
  if (feature != null) add(feature.group(1)!);
  add(raw);
  final quoted = RegExp(r'[«"“]([^»"”]{2,})[»"”]').firstMatch(raw);
  if (quoted != null) add(quoted.group(1)!);
  final colon = raw.indexOf(':');
  if (colon > 0 && colon <= 40) add(raw.substring(colon + 1));
  return out;
}

/// Palabras significativas de un nombre, sin tildes ni letras especiales: «Michał
/// Kwieciński» y «Michal Kwiecinski» dan lo mismo.
Set<String> nameWords(String name) => {
      for (final w in foldLatin(name).toLowerCase().split(RegExp(r'[^a-z0-9]+')))
        if (w.length > 2 && !_particles.contains(w)) w,
    };

const _particles = {'del', 'los', 'las', 'van', 'von', 'der', 'den', 'des', 'les', 'and'};

const _fold = {
  'á': 'a', 'à': 'a', 'ä': 'a', 'â': 'a', 'ã': 'a', 'å': 'a', 'ą': 'a', 'ā': 'a', 'æ': 'ae',
  'é': 'e', 'è': 'e', 'ë': 'e', 'ê': 'e', 'ę': 'e', 'ě': 'e', 'ē': 'e', 'ė': 'e',
  'í': 'i', 'ì': 'i', 'ï': 'i', 'î': 'i', 'ı': 'i', 'ī': 'i',
  'ó': 'o', 'ò': 'o', 'ö': 'o', 'ô': 'o', 'õ': 'o', 'ø': 'o', 'ő': 'o', 'ō': 'o', 'œ': 'oe',
  'ú': 'u', 'ù': 'u', 'ü': 'u', 'û': 'u', 'ů': 'u', 'ű': 'u', 'ū': 'u',
  'ñ': 'n', 'ń': 'n', 'ň': 'n', 'ç': 'c', 'ć': 'c', 'č': 'c', 'ł': 'l', 'ľ': 'l',
  'ś': 's', 'š': 's', 'ş': 's', 'ß': 'ss', 'ź': 'z', 'ż': 'z', 'ž': 'z', 'ř': 'r', 'ť': 't',
  'ď': 'd', 'đ': 'd', 'ğ': 'g', 'ý': 'y', 'ÿ': 'y',
};

/// Quita tildes y letras especiales del alfabeto latino.
String foldLatin(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    final c = String.fromCharCode(r);
    final low = c.toLowerCase();
    b.write(_fold[low] ?? c);
  }
  return b.toString();
}
