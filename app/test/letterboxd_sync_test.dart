import 'dart:io';

import 'package:cartelera/data/meta/film_meta.dart';
import 'package:cartelera/data/meta/letterboxd.dart';
import 'package:cartelera/data/meta/meta_store.dart';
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
}
