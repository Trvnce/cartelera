// Prueba EN VIVO: cuántas películas de cada cine llegan con póster de la propia web del cine
// (y cuáles no). No forma parte de la batería normal. Ejecutar a mano:
//   flutter test test/posters_live_test.dart --tags live
@Tags(['live'])
library;

import 'dart:io';

import 'package:cartelera/data/classify.dart';
import 'package:cartelera/data/engine.dart';
import 'package:cartelera/data/model.dart';
import 'package:cartelera/data/net.dart';
import 'package:cartelera/data/posters.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('pósters de las webs de los cines', () async {
    final net = await Net.create();
    final sessions = <Session>[];
    try {
      await Future.wait(allSources.map((src) async {
        try {
          sessions.addAll((await src.fetch(net)).map(classify));
        } catch (e) {
          // ignore: avoid_print
          print('${src.id}: ERROR $e');
        }
      }));
      final own = {for (final s in sessions) if (s.poster != null) '${s.source}|${s.filmKey}'};
      final dir = await Directory.systemTemp.createTemp('posters');
      await fillPosters(sessions, net, File('${dir.path}/posters.json'));
      final films = <String, Session>{};
      for (final s in sessions) {
        films.putIfAbsent('${s.source}|${s.filmKey}', () => s);
      }
      final bySource = <String, List<Session>>{};
      for (final s in films.values) {
        (bySource[s.source.split(':').first] ??= []).add(s);
      }
      var total = 0, missing = 0;
      for (final e in bySource.entries) {
        final list = e.value;
        final mine = list.where((s) => own.contains('${s.source}|${s.filmKey}')).length;
        // De la web del mismo cine: el host del póster coincide con el de su ficha (o su CDN).
        bool fromSite(Session s) {
          final p = Uri.tryParse(s.poster ?? '')?.host ?? '', i = Uri.tryParse(s.infoUrl ?? '')?.host ?? '';
          String root(String h) => h.split('.').reversed.take(2).toList().reversed.join('.');
          return p.isNotEmpty && i.isNotEmpty && root(p) == root(i);
        }
        final site = list.where((s) => !own.contains('${s.source}|${s.filmKey}') && fromSite(s)).length;
        final none = list.where((s) => s.poster == null).toList();
        total += list.length;
        missing += none.length;
        // ignore: avoid_print
        print('${e.key}: ${list.length} películas · del lector $mine · de su ficha $site · prestado ${list.length - mine - site - none.length} · sin póster ${none.length}');
        for (final s in none) {
          // ignore: avoid_print
          print('   SIN  ${s.title} | ${s.infoUrl ?? s.ticketUrl ?? '-'}');
        }
      }
      // ignore: avoid_print
      print('TOTAL: $total películas · sin póster $missing');
    } finally {
      net.close();
    }
  }, timeout: const Timeout(Duration(minutes: 8)));
}
