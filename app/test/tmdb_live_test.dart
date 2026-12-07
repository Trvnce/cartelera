// Prueba EN VIVO del emparejamiento con TMDB sobre la cartelera de ejemplo. Necesita la
// clave:  flutter test test/tmdb_live_test.dart --tags live --dart-define=TMDB_API_KEY=…
@Tags(['live'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:cartelera/data/meta/tmdb.dart';
import 'package:cartelera/data/model.dart';
import 'package:cartelera/ui/filters/catalog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('cuántas películas de la cartelera encuentra', () async {
    if (tmdbApiKey.isEmpty) return markTestSkipped('sin TMDB_API_KEY');
    final snap = Snapshot.fromJson(jsonDecode(File('assets/sample_snapshot.json').readAsStringSync()) as Map<String, dynamic>);
    final films = groupFilms(snap.sessions);
    final c = TmdbClient(tmdbApiKey);
    var found = 0, sure = 0;
    final misses = <String>[];
    for (final f in films) {
      final m = await c.lookup(
        FilmQuery(title: f.title, director: f.director, year: f.year, imdbId: f.sessions.map((s) => s.imdbId).firstWhere((i) => i != null, orElse: () => null)),
        DateTime.now(),
      );
      if (m.found) {
        found++;
        if (m.confident) sure++;
        // ignore: avoid_print
        print('OK  ${f.title} (${f.year ?? '-'}, ${f.director ?? '-'}) → ${m.title} ${m.year} · ${m.directors.join(', ')}${m.confident ? '' : '  [dudosa]'}');
      } else {
        misses.add('${f.title} (${f.year ?? '-'}, ${f.director ?? '-'})');
      }
    }
    c.close();
    // ignore: avoid_print
    print('\n$found de ${films.length} encontradas ($sure seguras). Sin ficha:\n  ${misses.join('\n  ')}');
    expect(found, greaterThan(films.length ~/ 2));
  }, timeout: const Timeout(Duration(minutes: 10)));
}
