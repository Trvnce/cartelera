// Prueba EN VIVO del lector de Letterboxd contra la web real (no forma parte de la batería
// normal). Ejecutar a mano:  flutter test test/letterboxd_live_test.dart --tags live
@Tags(['live'])
library;

import 'package:cartelera/data/meta/letterboxd.dart';
import 'package:flutter_test/flutter_test.dart';

/// Letterboxd a ratos pide pasar un reto antibots (403) o frena (429). No es un fallo del
/// lector, que entonces para y lo reintenta otro día: la prueba sale como «omitida».
Future<void> _unlessBlocked(Future<void> Function() body) async {
  try {
    await body();
  } on LetterboxdException catch (e) {
    if (e.status != 403 && e.status != 429) rethrow;
    markTestSkipped('Letterboxd no deja leer ahora (HTTP ${e.status}): no se ha comprobado nada');
  }
}

void main() {
  test('ficha por id de TMDB: slug y nota', () => _unlessBlocked(() async {
    final web = LetterboxdWeb();
    addTearDown(web.close);
    final r = await web.film(603);
    expect(r?.slug, 'the-matrix');
    expect(r?.rating, inInclusiveRange(3.0, 5.0));
    expect(await web.film(999999999), isNull);
  }), timeout: const Timeout(Duration(minutes: 1)));

  test('watchlist pública de varias páginas', () => _unlessBlocked(() async {
    final web = LetterboxdWeb();
    addTearDown(web.close);
    final wl = await web.watchlist('dave');
    expect(wl.length, greaterThan(28));
    await expectLater(web.watchlist('nosuchuserxyz123'), throwsA(isA<LetterboxdException>().having((e) => e.status, 'status', 404)));
  }), timeout: const Timeout(Duration(minutes: 3)));
}
