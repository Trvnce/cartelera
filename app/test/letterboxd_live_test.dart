// Prueba EN VIVO del lector de Letterboxd contra la web real (no forma parte de la batería
// normal). Ejecutar a mano:  flutter test test/letterboxd_live_test.dart --tags live
@Tags(['live'])
library;

import 'package:cartelera/data/meta/letterboxd.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ficha por id de TMDB: slug y nota', () async {
    final web = LetterboxdWeb();
    final r = await web.film(603);
    expect(r?.slug, 'the-matrix');
    expect(r?.rating, inInclusiveRange(3.0, 5.0));
    expect(await web.film(999999999), isNull);
    web.close();
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('watchlist pública de varias páginas', () async {
    final web = LetterboxdWeb();
    final wl = await web.watchlist('dave');
    expect(wl.length, greaterThan(28));
    await expectLater(web.watchlist('nosuchuserxyz123'), throwsA(isA<LetterboxdException>()));
    web.close();
  }, timeout: const Timeout(Duration(minutes: 3)));
}
