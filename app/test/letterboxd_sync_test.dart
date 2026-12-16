import 'dart:io';

import 'package:cartelera/data/meta/film_meta.dart';
import 'package:cartelera/data/meta/letterboxd.dart';
import 'package:cartelera/data/meta/meta_store.dart';
import 'package:cartelera/data/meta/tmdb.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Web de Letterboxd que no contesta (como cuando la lectura de la web falla).
LetterboxdWeb _deadWeb(List<String> log) => LetterboxdWeb(
      client: MockClient((req) async {
        log.add(req.url.path);
        throw http.ClientException('sin red');
      }),
    );

/// Web de Letterboxd con una watchlist de una película.
LetterboxdWeb _okWeb(List<String> log) => LetterboxdWeb(
      client: MockClient((req) async {
        log.add(req.url.path);
        return http.Response('<div data-film-slug="drive"></div>', 200);
      }),
    );

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('lb'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('con la app parcheada se usa la app aunque se conectara con el usuario público', () async {
    final web = <String>[];
    final meta = MetaStore(
      apiKey: '',
      dir: () async => dir,
      web: () => _deadWeb(web),
      bridgeAvailable: () async => true,
      bridgeWatchlist: () async => {64690},
      bridgeWatched: () async => {1},
      bridgeUsername: () async => 'otro',
    );
    meta.debugSeed(letterboxd: LetterboxdState(username: 'dani', syncedAt: DateTime.now()));

    expect(await meta.syncLetterboxd(), isNull);
    expect(web, isEmpty, reason: 'no hace falta la web');
    expect(meta.letterboxd.viaApp, isTrue);
    expect(meta.letterboxd.username, 'dani');
    expect(meta.letterboxd.watchlistTmdb, {64690});
    expect(meta.letterboxd.watchedTmdb, {1});
    expect(meta.letterboxd.error, isNull);
    expect(meta.bridge, isTrue);
  });

  test('si la app no responde, se sigue con el perfil público', () async {
    final web = <String>[];
    final meta = MetaStore(
      apiKey: '',
      dir: () async => dir,
      web: () => _okWeb(web),
      bridgeAvailable: () async => false,
      bridgeWatchlist: () async => null,
    );
    meta.debugSeed(letterboxd: const LetterboxdState(username: 'dani', viaApp: true));

    expect(await meta.syncLetterboxd(force: true), isNull);
    expect(web, isNotEmpty);
    expect(meta.letterboxd.viaApp, isFalse);
    expect(meta.letterboxd.watchlistSlugs, {'drive'});
  });

  test('sin app y sin web: «Sin conexión con Letterboxd»', () async {
    final meta = MetaStore(
      apiKey: '',
      dir: () async => dir,
      web: () => _deadWeb([]),
      bridgeAvailable: () async => false,
    );
    meta.debugSeed(letterboxd: const LetterboxdState(username: 'dani'));

    expect(await meta.syncLetterboxd(force: true), 'Sin conexión con Letterboxd');
    expect(meta.letterboxd.viaApp, isFalse);
  });

  group('notas de Letterboxd al completar la cartelera', () {
    FilmMeta tmdb(int id, {DateTime? lbAt, String? slug, double? rating}) {
      final m = FilmMeta(checkedAt: DateTime.now(), tmdbId: id, title: 'P$id');
      return lbAt == null ? m : m.withLetterboxd(slug: slug, rating: rating, at: lbAt);
    }

    MetaRequest req(String key) => MetaRequest(key, FilmQuery(title: key));

    String page(String slug, String rating) =>
        '<meta property="og:url" content="https://letterboxd.com/film/$slug/">'
        '<meta name="twitter:data2" content="$rating out of 5">';

    test('las nunca miradas van antes que las que toca refrescar', () async {
      final asked = <String>[];
      final meta = MetaStore(
        apiKey: '',
        dir: () async => dir,
        web: () => LetterboxdWeb(client: MockClient((req) async {
          asked.add(req.url.path);
          return http.Response(page('p', '3.5'), 200);
        })),
      );
      final old = DateTime.now().subtract(const Duration(days: 30));
      meta.debugSeed(meta: {
        'vieja': tmdb(1, lbAt: old, slug: 'vieja', rating: 3),
        'arco': tmdb(804370),
      });
      // La cartelera llega ordenada por próximo pase: «arco» es la última.
      await meta.enrich([req('vieja'), req('arco')]);
      expect(asked, ['/tmdb/804370/', '/tmdb/1/']);
      expect(meta.of('arco')!.lbRating, 3.5);
    });

    test('la misma película en otro cine con otro título no se vuelve a pedir', () async {
      final asked = <String>[];
      final meta = MetaStore(
        apiKey: '',
        dir: () async => dir,
        web: () => LetterboxdWeb(client: MockClient((req) async {
          asked.add(req.url.path);
          return http.Response(page('arco', '3.89'), 200);
        })),
      );
      meta.debugSeed(meta: {
        'arco|cine': tmdb(804370, lbAt: DateTime.now(), slug: 'arco', rating: 3.89),
        'arco|ayto': tmdb(804370),
        'arco|otro': tmdb(804370),
      });
      await meta.enrich([req('arco|ayto'), req('arco|otro')]);
      expect(asked, isEmpty);
      expect(meta.of('arco|ayto')!.lbRating, 3.89);
      expect(meta.of('arco|otro')!.letterboxdUrl, 'https://letterboxd.com/film/arco/');
    });

    test('una página rara (anti-robots) no da la película por inexistente', () async {
      final meta = MetaStore(
        apiKey: '',
        dir: () async => dir,
        web: () => LetterboxdWeb(client: MockClient((req) async => http.Response('<title>Just a moment...</title>', 200))),
      );
      meta.debugSeed(meta: {'arco': tmdb(804370)});
      await meta.enrich([req('arco')]);
      expect(meta.of('arco')!.lbCheckedAt, isNull, reason: 'se reintenta en la próxima tanda');
    });

    test('«TMDB Import Result»: Letterboxd no la tiene', () async {
      final meta = MetaStore(
        apiKey: '',
        dir: () async => dir,
        web: () => LetterboxdWeb(
            client: MockClient((req) async => http.Response('<title>&lrm;TMDB Import Result &bull; Letterboxd</title>', 200))),
      );
      meta.debugSeed(meta: {'rara': tmdb(999)});
      await meta.enrich([req('rara')]);
      expect(meta.of('rara')!.lbCheckedAt, isNotNull);
      expect(meta.of('rara')!.lbRating, isNull);
    });

    test('un corte suelto no para la tanda', () async {
      var calls = 0;
      final meta = MetaStore(
        apiKey: '',
        dir: () async => dir,
        web: () => LetterboxdWeb(client: MockClient((req) async {
          if (calls++ == 0) throw http.ClientException('corte');
          return http.Response(page('p', '4.0'), 200);
        })),
      );
      meta.debugSeed(meta: {'a': tmdb(1), 'b': tmdb(2)});
      await meta.enrich([req('a'), req('b')]);
      expect(meta.of('a')!.lbCheckedAt, isNull);
      expect(meta.of('b')!.lbRating, 4.0);
    });
  });
}
