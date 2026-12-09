// Lectores nuevos (Pequeño Cine Estudio, Artistic Metropol, Callao) contra trozos con la
// misma forma que sus webs (muestras del 09-12-2026), sin red.
import 'package:cartelera/data/sources/artistic.dart';
import 'package:cartelera/data/sources/callao.dart';
import 'package:cartelera/data/sources/pce.dart';
import 'package:cartelera/data/sources/source.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> evento(String title, String start, {String desc = ''}) =>
    {'title': title, 'start_date': start, 'description': desc, 'url': 'https://artisticmetropol.es/sesion/x/', 'image': false};

void main() {
  group('Artistic Metropol', () {
    test('sala, título, año y versión salen del título del evento', () {
      final s = artisticSession(evento('SALA 2: ROSE (2026) Doblada al español', '2026-12-09 16:00:00',
          desc: '<p><a class="fasc-button" href="https://www.giglon.com/todos?idEvent=rose-2026">COMPRAR ENTRADAS</a></p>'))!;
      expect(s.room, 'Sala 2');
      expect(s.title, 'Rose');
      expect(s.year, 2026);
      expect(s.version, 'DOBLADA');
      expect(s.start, DateTime(2026, 12, 9, 16));
      expect(s.ticketUrl, 'https://www.giglon.com/todos?idEvent=rose-2026');
      final v = artisticSession(evento('SALA 2: NAVIDADES INFERNALES (1980) V.O.S.E.', '2026-12-09 22:00:00'))!;
      expect((v.title, v.version, v.year), ('Navidades infernales', 'VOSE', 1980));
      final e = artisticSession(evento('SALA 1: CORREN LAS LIEBRES (2026 )', '2026-12-09 12:00:00'))!;
      expect((e.title, e.version), ('Corren las liebres', null));
    });

    test('se saltan pases privados y el curso', () {
      expect(artisticSession(evento('SALA 2: Pase PRIVADO', '2026-12-09 18:00:00')), isNull);
      expect(artisticSession(evento('SALA 2: ESTUDIOS DE CINE Diciembre 2026 con Alejandro Mucientes', '2026-12-10 11:00:00')), isNull);
    });
  });

  group('Cines Callao', () {
    const html = '''
<div class="et_pb_column et_pb_column_1_3">
 <div class="et_pb_text_inner"><p>ESTRENO</p></div>
 <div class="et_pb_text_inner"><p>Mayores de 16 años</p></div>
 <div class="et_pb_text_inner"><p>SÓLO VERSIÓN EN CASTELLANO</p></div>
 <div class="et_pb_module et_pb_image"><a href="https://cinescallao.es/club-kid/"><img src="https://cinescallao.es/club.jpg" alt="CLUB KID"></a></div>
 <div class="et_pb_text_inner"><p><strong>CLUB KID</strong></p></div>
 <div class="et_pb_text_inner"><p><span>Viernes 4/12<strong> 15:45, 18:00</strong></span></p><p>______</p>
   <p>Lunes 7<span>/12<strong> 19:30</strong></span></p><p>Jueves 03/12 <strong>---</strong></p></div>
 <a class="et_pb_button" href="https://www.reservaentradas.com/cine/madrid/callao/">Comprar entradas</a>
</div>
<div class="et_pb_column et_pb_column_1_3">
 <div class="et_pb_text_inner"><p>Vengadores: Doomsday</p></div>
 <div class="et_pb_text_inner"><p>No recomendada para menores de 12 años</p></div>
 <div class="et_pb_text_inner"><p>Jueves 17 /12 15:45, 19:00</p></div>
 <a class="et_pb_button" href="https://www.reservaentradas.com/sesiones/madrid/callao/avatar-fuego-y-ceniza/539/">Comprar</a>
</div>''';

    test('películas, días y horas de la cartelera', () {
      final films = callaoFilms(parseHtml(html), DateTime(2026, 12, 5));
      expect(films.map((f) => f.title), ['Club kid', 'Vengadores: Doomsday']);
      final club = films.first;
      expect(club.times, [DateTime(2026, 12, 7, 19, 30)]); // el viernes 4 ya pasó
      expect(club.infoUrl, 'https://cinescallao.es/club-kid/');
      expect(club.premiere, isTrue);
      expect(films.last.times.length, 2);
      // El botón es de otra película: se usa la página general de Callao.
      expect(films.last.ticketUrl, isNull);
    });

    test('«en castellano» es ES o DOBLADA según el origen', () {
      final sheet = callaoSheet(parseHtml('<div class="et_pb_text_inner"><p>Duración: 121 min</p><p>Origen: EEUU</p><p>Director: <span>Jordan Firstman</span></p></div>'));
      expect(sheet['director'], 'Jordan Firstman');
      expect(callaoVersion('SÓLO VERSIÓN EN CASTELLANO', sheet['origen']), 'DOBLADA');
      expect(callaoVersion('SÓLO VERSIÓN EN CASTELLANO', 'España, Francia'), 'ES');
      expect(callaoVersion('SÓLO VERSIÓN EN CASTELLANO', null), isNull);
    });

    test('tarifa por día', () {
      expect(callaoPrice(DateTime(2026, 12, 9, 18)).$1, 4.50); // miércoles
      expect(callaoPrice(DateTime(2026, 12, 10, 18)).$1, 7.50); // jueves
      expect(callaoPrice(DateTime(2026, 12, 12, 18)).$1, 8.00); // sábado
    });
  });

  group('Pequeño Cine Estudio', () {
    String item(String id, String days, String sheet, String img) => '''
<div id="comp-a__$id"><wow-image id="img_comp-a__$id" data-image-info='{"imageData":{"uri":"$img"}}'><img src="x"></wow-image></div>
<div id="comp-b__$id" data-testid="richTextElement"><p><span>$days</span></p></div>
<div id="comp-c__$id" data-testid="richTextElement"><p><span>$sheet</span></p></div>
<div id="comp-d__$id"><a href="https://feverup.com/m/95546">comprar entradas</a></div>''';

    test('días, ficha, versión y cartel de cada película', () {
      final html = item('11111111-1111-1111-1111-111111111111', 'V04/12-19.15h<br>S05/12- 22.15h<br>X09/12-22.00h',
              'Título original Chopin, Chopin!<br>Año 2025<br>Duración 110 min.<br>País Polonia<br>Dirección Michal Kwiecinski', 'p1~mv2.jpg') +
          item('22222222-2222-2222-2222-222222222222', 'M08/12-19.00h', 'Título original La voz quebrada<br>Año 2026<br>País España <br>Dirección Manuel Menchón', 'p2~mv2.jpg');
      final got = pceSessions(parseHtml(html), DateTime(2026, 12, 5));
      expect(got.map((s) => (s.title, s.start, s.version)), [
        ('Chopin, Chopin!', DateTime(2026, 12, 5, 22, 15), 'VOSE'),
        ('Chopin, Chopin!', DateTime(2026, 12, 9, 22), 'VOSE'),
        ('La voz quebrada', DateTime(2026, 12, 8, 19), 'ES'),
      ]);
      final c = got.first;
      expect((c.year, c.durationMin, c.director), (2025, 110, 'Michal Kwiecinski'));
      expect(c.poster, 'https://static.wixstatic.com/media/p1~mv2.jpg');
      expect(c.ticketUrl, 'https://feverup.com/m/95546');
    });
  });
}
