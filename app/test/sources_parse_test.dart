// Lectores nuevos (Pequeño Cine Estudio, Artistic Metropol, Callao) contra trozos con la
// misma forma que sus webs (muestras del 09-12-2026), sin red.
import 'package:cartelera/data/sources/artistic.dart';
import 'package:cartelera/data/sources/callao.dart';
import 'package:cartelera/data/sources/mk2_palacio.dart';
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

  group('mk2 Palacio de Hielo', () {
    // La forma de /es/cartelera el 09-12-2026, recortada: dos pestañas de días.
    const html = '''
<html><head><base href="https://www.mk2palaciodehielo.es/"></head><body>
<div class="contenedor_cines clearfix" ></div><div class="rotulo_dia  activo rotulo_dia0 cambiar-dia" data-num="0">Hoy</div><div class="contenedor_cines clearfix cines-0" ><div class="horarios" >	<div class="peli">		<a href="https://www.mk2palaciodehielo.es/es/detalles/6326/desposados"><div class="col-sm-4 col-xs-5">
	<img src="data/fotos/jpg004tz.jpg" class="img-responsive display-ib" />		</div></a>		<div class="col-sm-8 col-xs-7">			<p><small class="cartel-novedad" >ESTRENO</small></p>			<p class="gibsonT text-header-span paddingB0"><a href="https://www.mk2palaciodehielo.es/es/detalles/6326/desposados" class="negro"><b>Desposados</b></a></p>			<p class="gibsonL">de Vicente Villanueva</p>			<p class="gibsonL ">87 minutos</p>			<p class="gibsonL reset-lh"><small>No recomendada a menores de 16 años</small></p>		</div>	</div>	<div class="horas horas-cine">		<a class="btn btn-default metrica" href="https://www.reservaentradas.com/entrada/madrid/cinesdreams/desposados/373326/" data-ho="1" target="_blank"><span></span>20:00</a>		<a class="btn btn-default metrica" href="https://www.reservaentradas.com/entrada/madrid/cinesdreams/desposados/373327/" data-ho="2" target="_blank"><span></span>00:30</a>	</div></div><div class="horarios" >	<div class="peli">		<a href="https://www.mk2palaciodehielo.es/es/detalles/6302/club-kid"><div class="col-sm-4 col-xs-5"><img src="data/fotos/club-kid-109714.jpg" /></div></a>		<div class="col-sm-8 col-xs-7">			<p class="gibsonT text-header-span paddingB0"><a href="https://www.mk2palaciodehielo.es/es/detalles/6302/club-kid" class="negro"><b>Club kid</b></a></p>			<p class="gibsonL">de Jordan Firstman</p>			<p class="gibsonL ">126 minutos</p>		</div>	</div>	<div class="horas horas-cine">		<a class="btn btn-default metrica" href="https://www.reservaentradas.com/entrada/madrid/cinesdreams/club-kid/373330/" data-ho="3" target="_blank"><span>VOSE</span>21:55</a>	</div></div></div>
<div class="rotulo_dia rotulo_dia2 cambiar-dia" data-num="2">Viernes 11/12</div><div class="contenedor_cines clearfix cines-2" ><div class="horarios" >	<div class="peli">		<a href="https://www.mk2palaciodehielo.es/es/detalles/6400/ballet"><div><img src="data/fotos/ballet.jpg" /></div></a>		<div>			<p class="gibsonT text-header-span paddingB0"><a href="#"><b>BALLET LE CORSAIRE</b></a></p>			<p class="gibsonL">de varios</p>		</div>	</div>	<div class="horas horas-cine">		<a class="btn btn-default metrica" href="https://www.reservaentradas.com/entrada/madrid/cinesdreams/ballet/1/"><span>Diferido</span>19:00</a>	</div></div></div>
<div class="rotulo_dia rotulo_dia30 cambiar-dia" data-num="30">Martes 23/02</div><div class="contenedor_cines clearfix cines-30" ><div class="horarios" ><div class="peli"><a href="#"><img src="data/fotos/x.jpg" /></a><div><p class="gibsonT"><b>Lejos</b></p></div></div><div class="horas horas-cine"><a class="metrica" href="#"><span></span>20:00</a></div></div></div>
</body></html>''';

    test('días, películas, versión y pases de la cartelera', () {
      final s = mk2PalacioSessions(parseHtml(html), DateTime(2026, 12, 9));
      expect(s.length, 4); // el evento de febrero queda fuera de los días que se leen
      final d = s.first;
      expect((d.title, d.start, d.version), ('Desposados', DateTime(2026, 12, 9, 20), null));
      expect((d.director, d.durationMin), ('Vicente Villanueva', 87));
      expect(d.tags, ['estreno']);
      expect(d.poster, 'https://www.mk2palaciodehielo.es/data/fotos/jpg004tz.jpg');
      expect(d.infoUrl, 'https://www.mk2palaciodehielo.es/es/detalles/6326/desposados');
      expect(d.ticketUrl, 'https://www.reservaentradas.com/entrada/madrid/cinesdreams/desposados/373326/');
      // La sesión de las 00:30 es la madrugada que sigue al día de su pestaña.
      expect(s[1].start, DateTime(2026, 12, 10, 0, 30));
      final c = s[2];
      expect((c.title, c.start, c.version), ('Club kid', DateTime(2026, 12, 9, 21, 55), 'VOSE'));
      expect(c.tags, isEmpty);
      final b = s[3];
      expect((b.title, b.start, b.version, b.director), ('Ballet le corsaire', DateTime(2026, 12, 11, 19), null, null));
      expect(b.tags, ['diferido']);
    });

    test('sin pestañas de días es un error, no una cartelera vacía', () {
      expect(() => mk2PalacioSessions(parseHtml('<html><body><p>Mantenimiento</p></body></html>'), DateTime(2026, 12, 9)), throwsException);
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
