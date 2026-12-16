// Lectores de los cines de Madrid añadidos el 16-12-2026 (Kovu sirvió de pista de dónde
// publica cada uno), contra trozos con la forma real de cada web ese día, sin red.
import 'dart:convert';
import 'dart:io';

import 'package:cartelera/data/engine.dart';
import 'package:cartelera/data/model.dart';
import 'package:cartelera/data/sources/capitol.dart';
import 'package:cartelera/data/sources/kinepolis.dart';
import 'package:cartelera/data/sources/la_rambla.dart';
import 'package:cartelera/data/sources/ocine.dart';
import 'package:cartelera/data/sources/odeon.dart';
import 'package:cartelera/data/sources/palacio_prensa.dart';
import 'package:cartelera/data/sources/pillalas.dart';
import 'package:cartelera/data/sources/plaza_coslada.dart';
import 'package:cartelera/data/sources/reservaentradas.dart';
import 'package:cartelera/data/sources/source.dart';
import 'package:cartelera/data/sources/yelmo.dart';
import 'package:cartelera/data/sources/spazio.dart';
import 'package:cartelera/data/text.dart';
import 'package:cartelera/ui/filters/cinema_groups.dart';
import 'package:flutter_test/flutter_test.dart';

String fx(String name) => File('test/fixtures_madrid/$name').readAsStringSync();
final hoy = DateTime(2026, 12, 16);

void main() {
  test('las fuentes nuevas están en la lista, con ids únicos', () {
    final ids = allSources.map((s) => s.id).toList();
    expect(ids.toSet().length, ids.length);
    expect(ids, containsAll(['capitol', 'palacioprensa', 'condeduque', 'reston', 'zoco', 'odeon:sambil',
      'odeon:alcala-norte', 'odeon:gran-plaza-2', 'odeon:tres-cantos', 'ocine:xmadrid', 'ocine:caleido', 'ocine:eboli',
      'ocine:quadernillos', 'plazacoslada', 'larambla', 'spazio']));
  });

  test('grupos de cines en los filtros', () {
    expect(cinemaGroupOf('Odeon Sambil (Leganés)'), CinemaGroup.chains);
    expect(cinemaGroupOf('Cines Zoco Majadahonda'), CinemaGroup.original);
    expect(cinemaGroupOf('Palacio de la Prensa'), CinemaGroup.chains);
    expect(cinemaGroupOf('Restón Cinema (Valdemoro)'), CinemaGroup.chains);
    expect(cinemaGroupOf('Ocine Plaza Éboli (Pinto)'), CinemaGroup.chains);
    expect(cinemaGroupOf('Cines La Rambla (Coslada)'), CinemaGroup.chains);
    expect(cinemaGroupOf('Cines Plaza Coslada'), CinemaGroup.chains);
    expect(cinemaGroupOf('Spazio Cines (Parla)'), CinemaGroup.chains);
  });

  test('hora de Madrid desde segundos Unix (invierno y verano)', () {
    expect(madridFromEpoch(1797435000), DateTime(2026, 12, 16, 16, 30));
    expect(madridFromEpoch(DateTime.utc(2026, 7, 1, 18).millisecondsSinceEpoch ~/ 1000), DateTime(2026, 7, 1, 20));
    expect(madridFromEpoch(DateTime.utc(2026, 3, 29, 0, 30).millisecondsSinceEpoch ~/ 1000), DateTime(2026, 3, 29, 1, 30));
    expect(madridFromEpoch(DateTime.utc(2026, 3, 29, 1, 30).millisecondsSinceEpoch ~/ 1000), DateTime(2026, 3, 29, 3, 30));
  });

  group('ReservaEntradas (Conde Duque, Restón)', () {
    test('pases con sala, butacas y versión del propio pase', () {
      final f = reFilm(parseHtml(fx('reservaentradas_film.html')), hoy)!;
      expect(f.title, 'Club kid');
      expect(f.durationMin, 121);
      expect(f.shows.map((s) => (s.start, s.room, s.free, s.version)), [
        (DateTime(2026, 12, 16, 17, 30), 'Sala 5', 29, null),
        (DateTime(2026, 12, 16, 20), 'Sala 5', 0, 'VOSE'),
        (DateTime(2026, 12, 17, 19, 15), 'Sala 2', 72, null),
      ]);
    });

    test('páginas de películas de un cine, sin mezclar con otros', () {
      final doc = parseHtml('<a href="https://www.reservaentradas.com/sesiones/madrid/restoncinema/guru/1741/">a</a>'
          '<a href="https://www.reservaentradas.com/sesiones/madrid/restoncinema/dune-parte-tres/1718?proximamente=true&">b</a>'
          '<a href="https://www.reservaentradas.com/sesiones/madrid/callao/guru/99/">c</a>');
      expect(reSessionPages('restoncinema', [doc]), [
        'https://www.reservaentradas.com/sesiones/madrid/restoncinema/guru/1741/',
        'https://www.reservaentradas.com/sesiones/madrid/restoncinema/dune-parte-tres/1718/',
      ]);
    });
  });

  group('Odeon', () {
    test('pases del JSON de la página: sala, versión por formato o idioma, compra', () {
      final got = odeonSessions(fx('odeon.html'), 'odeon-sambil', 'odeon:sambil', 'Odeon Sambil (Leganés)', hoy);
      expect(got.map((s) => (s.title, s.start, s.room, s.version)), [
        ('Cartas de estado (Yellow letters)', DateTime(2026, 12, 16, 16), 'Sala 7', 'VOSE'),
        ('La bola negra', DateTime(2026, 12, 16, 21), 'Sala 4', 'ES'),
        ('Vengadores: Doomsday', DateTime(2026, 12, 17, 15, 45), 'Sala 4', 'DOBLADA'),
      ]); // el pase del 15 ya pasó
      expect(got.last.ticketUrl, 'https://odeonmulticines.com/odeon-sambil/show/12162?session=120382');
      expect(got.last.durationMin, 149);
      expect(got.last.year, 2025);
      expect(got.last.poster, startsWith('https://cdn.odeonmulticines.com/show-posters/'));
    });

    test('sin datos dentro, error claro', () {
      expect(() => odeonSessions('<html></html>', 'odeon-sambil', 'odeon:sambil', 'Odeon Sambil', hoy), throwsException);
    });
  });

  group('Ocine', () {
    final data = jsonDecode(fx('ocine.json')) as Map<String, dynamic>;
    const host = 'tickets.ocineurbanxmadrid.es';

    test('versión de cada subpelícula', () {
      expect(ocineVersion({'titol': 'Dune Parte Tres (ATMOS) (VOSE)', 'propietats': [2, 5, 14]}), 'VOSE');
      expect(ocineVersion({'titol': 'Dune Parte Tres (ATMOS)', 'propietats': [2, 5]}), isNull);
    });

    test('pases con sala, agotados y versión por subpelícula', () {
      final got = ocineSessions(data, host, 'ocine:xmadrid', 'Ocine Urban X-Madrid (Alcorcón)', hoy,
          subs: {10770: null, 10773: null, 10774: 'VOSE'});
      final dune = got.where((s) => s.title == 'Dune Parte Tres').toList();
      expect(dune.map((s) => (s.start, s.room, s.version)), [
        (DateTime(2026, 12, 18, 15, 45), 'Sala 6', 'DOBLADA'),
        (DateTime(2026, 12, 18, 16, 15), 'Sala 3', 'VOSE'),
        (DateTime(2026, 12, 18, 19, 30), 'Sala 3', 'DOBLADA'),
      ]);
      expect(dune.last.note, 'Entradas agotadas en web');
      expect(dune.first.ticketUrl, 'https://$host/?plan=232424&extern=1&idioma=es');
      expect(dune.first.poster, 'https://$host/api/v1/pelicula/10771/poster?v=10165');
      expect(dune.first.durationMin, 150);
      // Título original igual al español y sin V.O.: sin marcar (puede ser española).
      final bola = got.where((s) => s.title == 'La Bola Negra').toList();
      expect(bola.map((s) => s.version), [null, null]);
    });

    test('sin leer las subpelículas, los pases de una película con V.O. quedan sin marcar', () {
      final got = ocineSessions(data, host, 'ocine:xmadrid', 'X', hoy);
      expect(got.where((s) => s.title == 'Dune Parte Tres').map((s) => s.version).toSet(), {null});
    });
  });

  group('Capitol', () {
    test('fichas enlazadas desde la lista de cine, una por película', () {
      expect(capitolFilmPages(parseHtml(fx('capitol_cine.html'))), [
        'https://www.capitolgranvia.com/es/cartelera/club-kid/',
        'https://www.capitolgranvia.com/es/cartelera/la-bola-negra/',
      ]);
    });

    test('pases por día con su compra; la versión sale de la etiqueta del pase', () {
      final got = capitolSessions(parseHtml(fx('capitol_film.html')), 'https://www.capitolgranvia.com/es/cartelera/la-bola-negra/', hoy);
      expect(got.map((s) => (s.title, s.start, s.version)), [
        ('La bola negra', DateTime(2026, 12, 16, 18, 15), null),
        ('La bola negra', DateTime(2026, 12, 16, 21), null),
        ('La bola negra', DateTime(2026, 12, 17, 15, 30), 'VOSE'),
      ]);
      expect(got.first.ticketUrl, 'https://capitol.admit-one.eu/?p=tickets&perfCode=38946');
      expect(got.first.durationMin, 155);
      expect(got.first.poster, contains('cartel'));
    });
  });

  group('Palacio de la Prensa (Janto)', () {
    final events = palacioFilmEvents(jsonDecode(fx('janto_events.json')) as Map<String, dynamic>);

    test('solo cine, cine en V.O. y pases especiales (sin monólogos)', () {
      expect(events.keys.toSet(), {'RayGunn', 'RayGunnvose', 'BigLebowski'});
    });

    test('pases con hora de Madrid, sala, precio y agotados', () {
      final data = jsonDecode(fx('janto_sessions.json')) as Map<String, dynamic>;
      final got = palacioSessions(events['RayGunn']!, data, hoy);
      expect(got.map((s) => (s.title, s.start, s.room, s.version, s.priceEur)), [
        ('Ray gunn', DateTime(2026, 12, 16, 16, 30), 'Sala 1', null, 5.5),
        ('Ray gunn', DateTime(2026, 12, 16, 19), 'Sala 1', null, 5.5),
      ]);
      expect(got.last.note, 'Entradas agotadas en web');
      expect(got.first.ticketUrl, 'https://palaciodelaprensa.com/espectaculo/ray-gunn/RayGunn');
      final vose = palacioSessions(events['RayGunnvose']!, data, hoy);
      expect(vose.first.version, 'VOSE');
      expect(vose.first.title, 'Ray gunn');
      final esp = palacioSessions(events['BigLebowski']!, data, hoy);
      expect((esp.first.title, esp.first.version), ('The big lebowski', 'VOSE'));
      expect(esp.first.tags, ['pase especial']);
    });
  });

  group('Pillalas (Zoco Majadahonda)', () {
    final doc = parseHtml(fx('pillalas.html'));

    test('días enlazados, sin preventas lejanas', () {
      expect(pillalasDays(doc, 'cines-zoco-de-majadahonda', hoy), [DateTime(2026, 12, 17), DateTime(2026, 12, 18)]);
    });

    test('pases por versión, con director, sala y madrugada al día siguiente', () {
      final got = pillalasSessions(doc, DateTime(2026, 12, 17), 'zoco', 'Cines Zoco Majadahonda');
      expect(got.map((s) => (s.title, s.start, s.room, s.version, s.director)), [
        ('Club kid', DateTime(2026, 12, 17, 20, 10), 'Sala 3', 'VOSE', 'Jordan Firstman'),
        ('La bola negra', DateTime(2026, 12, 17, 17), 'Sala 1', 'ES', 'Javier Ambrossi, Javier Calvo'),
        ('La bola negra', DateTime(2026, 12, 18, 0, 15), 'Sala 1', 'ES', 'Javier Ambrossi, Javier Calvo'),
      ]);
      expect(got.first.ticketUrl, 'https://www.pillalas.com/pase/majadahonda/cines-zoco-de-majadahonda/club-kid/1100430/');
      expect(got.first.poster, 'https://media.pillalas.com/imagenes/9cfdd53a.jpg');
      expect(got.first.durationMin, 121);
    });
  });

  test('versión según la ficha de la copia', () {
    expect(spokenVersion('Doblada Castellano', 'Sin Subtítulos'), 'DOBLADA');
    expect(spokenVersion('ORIGINAL CASTELLANO', 'SIN SUBTITULOS'), 'ES');
    expect(spokenVersion('Original Otras Lenguas', 'Castellano'), 'VOSE');
    expect(spokenVersion('Original Catalan', 'Sin Subtítulos'), null);
    expect(spokenVersion(null, null), null);
  });

  group('Plaza Coslada', () {
    final cards = plazaCosladaCards(parseHtml(fx('coslada.html')));

    test('pases de todos los días, sin los «Comprar» ocultos, con datos de la ficha', () {
      final (card, url) = cards.first;
      expect(url, 'https://cinesplazacoslada.sacatuentrada.es/es/detalles/yellow-letters-1');
      final got = plazaCosladaSessions(card, url, plazaCosladaInfo(parseHtml(fx('coslada_film.html'))));
      expect(got.map((s) => (s.title, s.start, s.version)), [
        ('Cartas de Estado (Yellow Letters)', DateTime(2026, 12, 17, 17), 'VOSE'),
        ('Cartas de Estado (Yellow Letters)', DateTime(2026, 12, 17, 18, 30), 'VOSE'),
        ('Cartas de Estado (Yellow Letters)', DateTime(2026, 12, 17, 20), 'VOSE'),
      ]);
      expect((got.first.director, got.first.year, got.first.durationMin), ('Ilker Çatak', 2025, 128));
      expect(got.first.ticketUrl, startsWith('https://cinesplazacoslada.sacatuentrada.es/es/pelicula/numeradas/yellow-letters-1/'));
    });

    test('sin ficha, los pases salen igual y el título va sin «(Dolby Atmos)»', () {
      final got = plazaCosladaSessions(cards.last.$1, null, const {});
      expect(got.map((s) => (s.title, s.start, s.version)), [
        ('Noche de paz 2', DateTime(2026, 12, 16, 17, 30), null),
        ('Noche de paz 2', DateTime(2026, 12, 16, 19, 45), null),
        ('Noche de paz 2', DateTime(2026, 12, 17, 19, 30), null),
      ]);
    });
  });

  group('La Rambla (Coslada)', () {
    test('pases del día con sala, versión de la ficha y enlace que abre fuera de la sesión', () {
      final doc = parseHtml(fx('rambla.html'));
      expect(ramblaDay(doc), DateTime(2026, 12, 16));
      final (id, s) = ramblaSessions(doc, {'3834': 'ES'}).single;
      expect((id, s.title, s.start, s.room, s.version, s.durationMin),
          ('3834', 'Burundanga', DateTime(2026, 12, 16, 20, 10), 'Sala 5', 'ES', 88));
      expect(s.ticketUrl, 'https://kinetike.com:83/views/sesionesFuturas.aspx?idPelicula=3834&cine=RAMBLA');
      expect(s.poster, 'https://kinetike.com:83/Imagenes/peliculas/197424.jpg');
    });

    test('prefijos del título y espectáculos en directo', () {
      List<(String, Session)> withTitle(String t) =>
          ramblaSessions(parseHtml(fx('rambla.html').replaceFirst('alt="BURUNDANGA"', 'alt="$t"')));
      final vose = withTitle('EN VOSE -- ROSE').single.$2;
      expect((vose.title, vose.version), ('Rose', 'VOSE'));
      final tresD = withTitle('EN 3D --- VENGADORES: DOOMSDAY').single.$2;
      expect(tresD.title, 'Vengadores: Doomsday');
      expect(tresD.tags, ['3D']);
      expect(withTitle('EL MUSICAL DE LOS CUENTOS'), isEmpty);
    });

    test('formulario del día siguiente', () {
      final (url, fields) = ramblaNextDay(parseHtml(fx('rambla.html')))!;
      expect(url, startsWith('https://kinetike.com:83/views/peliculas.aspx?s='));
      expect(fields['__VIEWSTATE'], 'abc/+=');
      expect(fields, containsPair('imgSiguiente.x', '5'));
    });
  });

  group('Spazio', () {
    test('solo las fichas en cartelera, no las de «Próximamente»', () {
      expect(spazioFilmPages(parseHtml(fx('spazio.html'))),
          ['https://www.spaziocines.es/e/spazio-cines/ahora-los-suegros-son-ellos/158/95826']);
    });

    test('pases con sala, también varias horas en una línea', () {
      final html = fx('spazio_film.html').replaceFirst('Sala 1: 19:45', 'Sala 1: 19:45 y 21:45');
      final got = spazioSessions(parseHtml(html), 'https://x/', hoy);
      expect(got.map((s) => (s.title, s.start, s.room, s.durationMin)), [
        ('Ahora los suegros son ellos', DateTime(2026, 12, 16, 18), 'Sala 5', 105),
        ('Ahora los suegros son ellos', DateTime(2026, 12, 16, 19, 45), 'Sala 1', 105),
        ('Ahora los suegros son ellos', DateTime(2026, 12, 16, 21, 45), 'Sala 1', 105),
      ]);
    });

    test('una tilde cortada en la sinopsis no pierde los pases', () {
      final bytes = utf8.encode(fx('spazio_film.html'));
      final i = bytes.indexOf(0xC3);
      final broken = [...bytes.sublist(0, i + 1), 0x2E, ...bytes.sublist(i + 2)];
      expect(() => utf8.decode(broken), throwsFormatException);
      expect(spazioSessions(spazioPage(broken), 'https://x/', hoy), hasLength(2));
    });
  });

  group('Kinépolis (cartelera dentro de su web)', () {
    test('dos cines de Madrid; ya no sale por eCartelera', () {
      final ids = allSources.map((s) => s.id).toList();
      expect(ids, containsAll(['kinepolis:ciudad-de-la-imagen', 'kinepolis:diversia']));
      expect(ids, isNot(contains('ecartelera:kinepolis')));
      expect(cinemaGroupOf('Kinépolis Diversia (Alcobendas)'), CinemaGroup.chains);
    });

    test('versión por los atributos del pase', () {
      expect(kinepolisVersion('2D,English,es', 'EN'), 'VOSE');
      expect(kinepolisVersion('2D,nosubt,Spanish', 'EN'), 'DOBLADA');
      expect(kinepolisVersion('2D,nosubt,Spanish', 'ES'), 'ES');
      expect(kinepolisVersion('2D,en,English', 'EN'), 'VO');
    });

    test('solo pases de cine, con hora de Madrid, sala, versión, cartel y compra', () {
      final settings = kinepolisSettings(fx('kinepolis.html'));
      final mad = kinepolisSessions(settings, 'KMAD', 'kinepolis:ciudad-de-la-imagen', 'Kinépolis Ciudad de la Imagen', hoy);
      // Fuera: el concierto (BTS) y el espectáculo en directo (Kinepolis Live). KineForum es cine.
      expect(mad.map((s) => (s.title, s.start, s.room, s.version)), [
        ('Vengadores: Doomsday', DateTime(2026, 12, 18, 15, 10), 'Sala 16', 'VOSE'),
        ('Vengadores: Doomsday', DateTime(2026, 12, 19, 16, 15), 'Sala 20', 'DOBLADA'),
        ('Love Actually', DateTime(2026, 12, 17, 19), 'Sala 3', 'VOSE'),
      ]);
      expect(mad.first.ticketUrl, 'https://kinepolis.es/direct-vista-redirect/222008/0/KMAD/0');
      expect(mad[1].poster,
          'https://cdn.kinepolis.es/images/ES/65459BAD-CA99-4711-A97B-E049A5FA94D2/HO00006382/0000013412/Vengadores:_Doomsday.jpg');
      expect(mad.first.durationMin, 150);

      final div = kinepolisSessions(settings, 'KALCO', 'kinepolis:diversia', 'Kinépolis Diversia', hoy);
      expect(div.map((s) => (s.title, s.room, s.version, s.tags.join(','))), [('Vengadores: Doomsday', 'Sala 11', 'DOBLADA', '3D')]);
    });

    test('sin la cartelera dentro, error claro', () {
      expect(() => kinepolisSettings('<html></html>'), throwsException);
    });
  });

  group('Yelmo (API de Cinépolis)', () {
    test('11 cines de Madrid; Ideal y Rivas ya no salen por eCartelera', () {
      final ids = allSources.map((s) => s.id).toList();
      expect(ids.where((i) => i.startsWith('yelmo:')).length, 11);
      expect(ids, containsAll(['yelmo:ideal', 'yelmo:la-vaguada', 'yelmo:lesix-luxury-cineyelmo']));
      expect(ids, isNot(contains('ecartelera:ideal')));
      expect(ids, isNot(contains('ecartelera:rivas')));
    });

    test('versión por idioma del pase', () {
      expect(yelmoVersion('SUB ESP', sameTitle: false), 'VOSE');
      expect(yelmoVersion('ESP', sameTitle: false), 'DOBLADA');
      expect(yelmoVersion('ESP', sameTitle: true), 'ES');
      expect(yelmoVersion('ORI', sameTitle: false), 'VO');
      expect(yelmoVersion('COR', sameTitle: false), isNull);
    });

    test('pases con sala, versión, cartel y compra', () {
      final got = yelmoSessions(jsonDecode(fx('yelmo_movies.json')) as Map<String, dynamic>,
          jsonDecode(fx('yelmo_billboard.json')) as Map<String, dynamic>, 'yelmo:ideal', 'ideal-madrid', 'Yelmo Ideal', hoy);
      expect(got.map((s) => (s.title, s.start, s.room, s.version, s.tags.join(','))), [
        ('La bola negra', DateTime(2026, 12, 16, 17, 5), 'Sala 1', 'ES', ''),
        ('Vengadores: Doomsday', DateTime(2026, 12, 17, 18, 30), 'Sala 3', 'VOSE', ''),
        ('Vengadores: Doomsday', DateTime(2026, 12, 17, 20), 'Sala 4', 'DOBLADA', '3D'),
      ]); // el pase del 15 ya pasó
      expect(got[1].ticketUrl,
          'https://cineyelmo.com/es/asientos?country=es&cinema=ideal-madrid&selected=ideal-madrid&movie=vengadores-doomsday&session=39400');
      expect(got[1].poster, endsWith('/VengadoresDoomsday/Es/720x1022.jpg'));
      expect(got[1].durationMin, 165);
      expect(got.first.source, 'yelmo:ideal');
    });

    test('respuesta sin horarios: error claro', () {
      expect(() => yelmoSessions(const {}, const {'data': null}, 'yelmo:ideal', 'ideal-madrid', 'Yelmo Ideal', hoy), throwsException);
    });
  });
}
