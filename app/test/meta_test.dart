import 'dart:convert';

import 'package:cartelera/data/meta/film_meta.dart';
import 'package:cartelera/data/meta/meta_store.dart';
import 'package:cartelera/data/meta/tmdb.dart';
import 'package:cartelera/data/model.dart';
import 'package:cartelera/ui/filters/catalog.dart';
import 'package:cartelera/ui/filters/filter_state.dart';
import 'package:cartelera/ui/widgets/poster.dart' show sizedPoster;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// TMDB de mentira: dos «Drive» (2011 de Refn y 1997) y la ficha de la de 2011.
http.Client fakeTmdb({List<String>? log}) => MockClient((req) async {
      log?.add('${req.url.path}?${req.url.query}');
      final p = req.url.path;
      Map<String, dynamic> body;
      if (p.endsWith('/search/movie')) {
        final year = req.url.queryParameters['year'];
        final all = [
          {'id': 64690, 'title': 'Drive', 'original_title': 'Drive', 'release_date': '2011-09-15', 'popularity': 40},
          {'id': 1111, 'title': 'Drive', 'original_title': 'Drive', 'release_date': '1997-01-01', 'popularity': 2},
        ];
        body = {'results': year == null ? all : all.where((m) => (m['release_date'] as String).startsWith(year)).toList()};
      } else if (p.endsWith('/movie/64690/credits')) {
        body = {'crew': [{'job': 'Director', 'name': 'Nicolas Winding Refn'}]};
      } else if (p.endsWith('/movie/1111/credits')) {
        body = {'crew': [{'job': 'Director', 'name': 'Steve Wang'}]};
      } else if (p.endsWith('/movie/64690')) {
        body = {
          'id': 64690,
          'title': 'Drive',
          'original_title': 'Drive',
          'release_date': '2011-09-15',
          'runtime': 100,
          'overview': 'Un conductor especialista de cine…',
          'genres': [{'name': 'Drama'}, {'name': 'Crimen'}],
          'production_countries': [{'iso_3166_1': 'US', 'name': 'United States of America'}],
          'poster_path': '/drive.jpg',
          'vote_average': 7.6,
          'vote_count': 13000,
          'credits': {
            'crew': [{'job': 'Director', 'name': 'Nicolas Winding Refn'}],
            'cast': [{'name': 'Ryan Gosling'}, {'name': 'Carey Mulligan'}],
          },
          'external_ids': {'imdb_id': 'tt0780504'},
          'videos': {
            'results': [{'site': 'YouTube', 'type': 'Trailer', 'iso_639_1': 'es', 'key': 'abc'}],
          },
        };
      } else if (p.endsWith('/configuration/countries')) {
        return http.Response(jsonEncode([{'iso_3166_1': 'US', 'english_name': 'United States', 'native_name': 'Estados Unidos'}]), 200);
      } else if (p.contains('/find/')) {
        body = {'movie_results': [{'id': 64690}]};
      } else {
        return http.Response('{}', 404);
      }
      return http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json; charset=utf-8'});
    });

void main() {
  final now = DateTime(2026, 12, 7);

  test('el director del cine confirma el candidato correcto', () async {
    final c = TmdbClient('k', client: fakeTmdb());
    final m = await c.lookup(const FilmQuery(title: 'Drive', director: 'Nicolas Winding Refn'), now);
    expect(m.tmdbId, 64690);
    expect(m.confident, isTrue);
    expect(m.countries, ['Estados Unidos']);
    expect(m.cast, ['Ryan Gosling', 'Carey Mulligan']);
    expect(m.trailerKey, 'abc');
    expect(m.posterUrl, endsWith('/drive.jpg'));
  });

  test('con el año exacto basta; con título ambiguo y sin datos, nada', () async {
    final c = TmdbClient('k', client: fakeTmdb());
    expect((await c.lookup(const FilmQuery(title: 'Drive', year: 2011), now)).tmdbId, 64690);
    // Dos «Drive» y ningún dato para distinguirlas: mejor sin ficha que con la equivocada.
    expect((await c.lookup(const FilmQuery(title: 'Drive'), now)).found, isFalse);
  });

  test('un director que no cuadra con ninguno no empareja a ciegas', () async {
    final c = TmdbClient('k', client: fakeTmdb());
    expect((await c.lookup(const FilmQuery(title: 'Drive', director: 'Otra Persona'), now)).found, isFalse);
  });

  test('el id de IMDb del cine va directo', () async {
    final log = <String>[];
    final c = TmdbClient('k', client: fakeTmdb(log: log));
    final m = await c.lookup(const FilmQuery(title: 'Cualquier cosa', imdbId: 'tt0780504'), now);
    expect(m.tmdbId, 64690);
    expect(log.any((l) => l.contains('/search/')), isFalse);
  });

  test('cleanTitle quita lo que añaden los cines', () {
    expect(cleanTitle('Vértigo (V.O.S.E.)'), 'Vértigo');
    expect(cleanTitle('El apartamento + coloquio'), 'El apartamento');
    expect(cleanTitle('2001: Una odisea del espacio 70mm'), '2001: Una odisea del espacio');
  });

  test('parseLetterboxdUser', () {
    expect(parseLetterboxdUser('@dave'), 'dave');
    expect(parseLetterboxdUser('https://letterboxd.com/dave/watchlist/'), 'dave');
    expect(parseLetterboxdUser('  Dave_99 '), 'Dave_99');
    expect(parseLetterboxdUser('no vale'), isNull);
    expect(parseLetterboxdUser('https://letterboxd.com/film/drive/'), isNull);
  });

  test('watchlist y vistas cruzan por slug (web) o por id de TMDB (app)', () {
    final m = FilmMeta(checkedAt: now, tmdbId: 64690, lbSlug: 'drive');
    expect(const LetterboxdState(username: 'x', watchlistSlugs: {'drive'}).inWatchlist(m), isTrue);
    expect(const LetterboxdState(viaApp: true, watchlistTmdb: {64690}).inWatchlist(m), isTrue);
    expect(const LetterboxdState(username: 'x', watchedSlugs: {'otra'}).watched(m), isFalse);
    final back = LetterboxdState.fromJson(jsonDecode(jsonEncode(
        const LetterboxdState(username: 'x', watchlistSlugs: {'drive'}, watchedTmdb: {1}).toJson())) as Map<String, dynamic>);
    expect(back.watchlistSlugs, {'drive'});
    expect(back.watchedTmdb, {1});
  });

  test('filtros de watchlist y vistas, y orden por nota', () {
    Session s(String title, int h) => Session(source: 'x', cinema: 'Cine', title: title, start: DateTime(2026, 12, 7, h));
    final all = [s('Drive', 18), s('Vértigo', 19), s('Rashomon', 20)];
    final when = DateTime(2026, 12, 7, 10);
    final wl = {'drive', 'vertigo'};
    final seen = {'vertigo'};
    final f = applyFilters(all, const FilterState(onlyWatchlist: true, hideWatched: true), when,
        inWatchlist: wl.contains, watched: seen.contains);
    expect(f.map((x) => x.title), ['Drive']);
    // Sin cuenta conectada, «solo watchlist» no deja nada y «ocultar vistas» no quita nada.
    expect(applyFilters(all, const FilterState(hideWatched: true), when), hasLength(3));

    final ratings = {'rashomon': 9.0, 'drive': 7.0};
    final films = groupFilms(all, CatalogSort.rating, (k) => ratings[k]);
    expect(films.map((f) => f.key), ['rashomon', 'drive', 'vertigo']);
  });

  test('FilmMeta se guarda y se recupera', () {
    final m = FilmMeta(checkedAt: now, tmdbId: 1, overview: 'x', genres: ['Drama'], confident: true)
        .withLetterboxd(slug: 'a', rating: 4.1, at: now);
    final back = FilmMeta.fromJson(jsonDecode(jsonEncode(m.toJson())) as Map<String, dynamic>);
    expect(back.tmdbId, 1);
    expect(back.lbRating, 4.1);
    expect(back.confident, isTrue);
    expect(back.genres, ['Drama']);
  });

  test('el director al final del título («Título - Nombre Apellido»)', () {
    expect(withDirectorFromTitle(const FilmQuery(title: 'Cigarrillos, coches y carreteras - Pablo Sangüesa')).director,
        'Pablo Sangüesa');
    expect(withDirectorFromTitle(const FilmQuery(title: 'Cortos - sesión 2')).director, isNull);
    expect(withDirectorFromTitle(const FilmQuery(title: 'Drive - X Y', director: 'Refn')).director, 'Refn');
  });

  test('de dos películas con el mismo título y sin datos, la de estreno', () async {
    final c = TmdbClient('k', client: fakeTmdb());
    // Hay una «Drive» de 2011 y otra de 1997: en 2012 la de 2011 es la de estreno.
    expect((await c.lookup(const FilmQuery(title: 'Drive'), DateTime(2012))).tmdbId, 64690);
  });

  test('los pósters de TMDB se piden al tamaño de cada sitio', () {
    expect(sizedPoster('https://image.tmdb.org/t/p/w780/a.jpg', 500), 'https://image.tmdb.org/t/p/w500/a.jpg');
    expect(sizedPoster('https://cine.es/a.jpg', 500), 'https://cine.es/a.jpg');
    expect(sizedPoster(null, 500), isNull);
  });

  test('programas: el largometraje, y sin suposiciones', () {
    expect(isProgram('Cortometraje: La boda + Largometraje: Los niños salvajes – CIMA 20 años'), isTrue);
    expect(isProgram('El apartamento'), isFalse);
    expect(titleVariants('Cortometraje: La boda + Largometraje: Los niños salvajes – CIMA 20 años').first,
        'Los niños salvajes');
  });

  test('la duración del cine descarta fichas que no cuadran', () {
    expect(durationFits(112, 108), isTrue);
    expect(durationFits(15, 112), isFalse);
    expect(durationFits(null, 90), isTrue);
  });

  test('un único título sin año ni director y sin público en TMDB no se da por bueno', () async {
    final c = TmdbClient('k', client: MockClient((req) async {
      final p = req.url.path;
      if (p.endsWith('/search/movie')) {
        return http.Response(jsonEncode({
          'results': [
            {'id': 7, 'title': 'La boda', 'original_title': 'Hochzeiten', 'release_date': '2012-01-01', 'popularity': 1, 'vote_count': 3},
          ],
        }), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      }
      return http.Response('{}', 404);
    }));
    expect((await c.lookup(const FilmQuery(title: 'La boda'), DateTime(2026, 12, 7))).found, isFalse);
  });

  test('programas y eventos conservan la imagen del cine', () {
    expect(isEventTitle('Cortometraje: La boda + Largometraje: Los niños salvajes'), isTrue);
    expect(isEventTitle('Sesión 1 Animario 26'), isTrue);
    expect(isEventTitle('Vértigo + coloquio'), isTrue);
    expect(isEventTitle('El apartamento'), isFalse);
    expect(isEventTitle('La lengua de las mariposas'), isFalse);
  });
}
