// Lectores añadidos el 16-12-2026 tras revisar un reel de cine gratis en Madrid: agenda
// municipal del Ayuntamiento (bibliotecas y centros culturales) y Museo Reina Sofía.
// Solo deben entrar pases de cine: nada de teatro, talleres, cursos ni encuentros.
import 'dart:convert';
import 'dart:io';

import 'package:cartelera/data/engine.dart';
import 'package:cartelera/data/sources/madrid_agenda.dart';
import 'package:cartelera/data/sources/reina_sofia.dart';
import 'package:cartelera/ui/filters/cinema_groups.dart';
import 'package:flutter_test/flutter_test.dart';

dynamic fx(String name) => jsonDecode(File('test/fixtures_madrid/$name').readAsStringSync());
final hoy = DateTime(2026, 12, 16);

void main() {
  test('las fuentes nuevas están en la lista', () {
    final ids = allSources.map((s) => s.id).toList();
    expect(ids.toSet().length, ids.length);
    expect(ids, containsAll(['madrid', 'reinasofia']));
    expect(cinemaGroupOf('Museo Reina Sofía'), CinemaGroup.arthouse);
  });

  group('Agenda del Ayuntamiento', () {
    final s = parseMadridAgenda(fx('ayto_agenda.json'), hoy);

    test('solo proyecciones de un día, sin teatro, cursos, talleres ni premios', () {
      expect(s.map((e) => e.title).toList()..sort(), [
        'El baile',
        'El origen de los guardianes',
        'Ex Machina',
        'Iron boy',
        'La familia perfecta',
        'Bailar la muerte',
        'Los fantasmas atacan al jefe',
        'Love Me Tender',
      ]..sort());
      expect(s.every((e) => e.source == 'madrid' && e.priceEur == 0), isTrue);
    });

    test('título, ciclo, año, sala y hora', () {
      final saramago = s.firstWhere((e) => e.title == 'Los fantasmas atacan al jefe');
      expect(saramago.cinema, 'Biblioteca José Saramago (Fuencarral-El Pardo)');
      expect(saramago.start, DateTime(2026, 12, 16, 11));
      expect(saramago.cycle, 'Quedada de cine Biblioteca José Saramago');
      final love = s.firstWhere((e) => e.title == 'Love Me Tender');
      expect(love.cinema, 'Centro Sociocultural Alberto Sánchez (Puente de Vallecas)');
      expect(love.start, DateTime(2026, 12, 17, 19));
      expect(love.infoUrl, startsWith('https://www.madrid.es/'));
      final baile = s.firstWhere((e) => e.title == 'El baile');
      expect(baile.year, 1959);
      expect(baile.cycle, 'Película');
      expect(s.firstWhere((e) => e.title == 'La familia perfecta').cycle, 'Ciclo 3/3 de cine Arantxa Echevarría');
      expect(s.firstWhere((e) => e.title == 'El origen de los guardianes').cycle, 'Cine en Navidad');
      // Los dos puntos del propio título no son un ciclo.
      expect(madridTitle('Cine infantil. La oveja Shaun: Misión calabaza'), ('La oveja Shaun: Misión calabaza', 'Cine infantil', null));
    });

    test('pases ya pasados fuera', () {
      expect(parseMadridAgenda(fx('ayto_agenda.json'), DateTime(2026, 12, 17)).map((e) => e.title),
          isNot(contains('Los fantasmas atacan al jefe')));
    });

    test('forma inesperada: error', () {
      expect(() => parseMadridAgenda({'x': 1}, hoy), throwsException);
    });
  });

  group('Museo Reina Sofía', () {
    final s = parseReinaSofia(fx('reina_actividades.json'), hoy);

    test('solo «Cine y vídeo», aunque un encuentro sea en la misma sala', () {
      expect(s.map((e) => (e.title, e.start)), [
        ('Millares, 1970 + Morir en Madrid', DateTime(2026, 12, 17, 19)),
        ('Manolo Millares. Visiones del lugar', DateTime(2026, 12, 18, 19)),
        ('Manolo Millares. Teatro y acción', DateTime(2026, 12, 19, 19)),
        ('La rebelión de las cosas', DateTime(2026, 12, 20, 12)),
      ]);
    });

    test('sala, ciclo, ficha y cartel', () {
      final m = s.first;
      expect(m.cinema, 'Museo Reina Sofía');
      expect(m.room, 'Edificio Sabatini, Cine');
      expect(m.cycle, 'Sesión 1. Millares. Cine y teatro');
      expect(m.note, 'Manolo Millares. Millares, 1970 y Frédéric Rossif. Morir en Madrid');
      expect(m.infoUrl, 'https://www.museoreinasofia.es/actividad/manolo-millares-millares-1970-y-frederic-rossif-morir-en-madrid-cine');
      expect(m.poster, 'https://recursos.museoreinasofia.es/styles/small_landscape/public/Actividades/1_0_uhd-millares-cine.jpg.webp');
    });

    test('forma inesperada: error', () {
      expect(() => parseReinaSofia({'result': {}}, hoy), throwsException);
    });
  });
}
