// Arreglos de la revisión de lectores (10-12-2026), contra trozos con la forma real de cada
// web ese día, sin red.
import 'package:cartelera/data/engine.dart';
import 'package:cartelera/data/model.dart';
import 'package:cartelera/data/sources/academia.dart';
import 'package:cartelera/data/sources/berlanga.dart';
import 'package:cartelera/data/sources/callao.dart';
import 'package:cartelera/data/sources/cineteca.dart';
import 'package:cartelera/data/sources/ecartelera.dart';
import 'package:cartelera/data/sources/filmoteca.dart';
import 'package:cartelera/data/sources/source.dart';
import 'package:cartelera/data/text.dart';
import 'package:flutter_test/flutter_test.dart';

String doreCard(String fecha, String titulo, String sub, String desc, {bool venta = true}) => '''
<div class="col s12" data-fecha="$fecha"><div class="para-sombra"><div class="categoria row"><p class="font-bold"></p></div>
<div class="producto row"><div class="imagen col s12"><img class="lazy" src="https://cdn.tenemosplan.com/tenemosplan/no_image.jpg" data-src="https://cdn.tenemosplan.com/x.webp"></div>
<div class="info col s12"><h2 class="titulo font-bold">$titulo</h2><h3 class="subtitulo font-bold">$sub</h3><div class="descripcion">$desc</div></div>
<div class="enlaces col s12"><div class="row contenedor">
<a href="https://entradasfilmoteca.sacatuentrada.es/es/productos/descripcion/x" class="mas-info col s6">+&nbsp;INFO</a>
${venta ? '<a href="https://entradasfilmoteca.sacatuentrada.es/es/entradas/x/$fecha" class="col s6">Comprar</a>' : ''}
</div></div></div></div></div>''';

void main() {
  group('Cine Doré', () {
    test('director sin el título original delante', () {
      expect(doreDirector('Sous les toits de Paris, René Clair'), 'René Clair');
      expect(doreDirector("Le Livre d'image, Jean-Luc Godard"), 'Jean-Luc Godard');
      expect(doreDirector('Per qualche dollaro in più, Sergio Leone'), 'Sergio Leone');
      expect(doreDirector('José Romero, Patricio Hidalgo'), 'José Romero, Patricio Hidalgo');
      expect(doreDirector('Manoel de Oliveira'), 'Manoel de Oliveira');
      expect(doreDirector(''), isNull);
    });

    test('pases con y sin venta; el bono se salta', () {
      final html = doreCard('2000-01-01', 'BONO 10 FILMOTECA', '', 'Precios reducidos') +
          doreCard('2026-12-12', 'Gipsy Queen (2019)', 'Hüseyin Tabak',
              'Fecha y Hora: Sábado 12 de diciembre a las 20:30h (Sala 1. O DIKHIPEN. PLURALIDAD GITANA)*Aunque…') +
          doreCard('2026-12-30', 'Bajo los techos de París (1930)', 'Sous les toits de Paris, René Clair',
              'Fecha y Hora: Miércoles 30 de diciembre a las 17:30h (Sala 1. ¡AL HOLLYWOOD PARISINO!)', venta: false);
      final s = doreSessions(parseHtml(html));
      expect(s.map((x) => (x.title, x.start, x.room, x.year)), [
        ('Gipsy Queen', DateTime(2026, 12, 12, 20, 30), 'Sala 1', 2019),
        ('Bajo los techos de París', DateTime(2026, 12, 30, 17, 30), 'Sala 1', 1930),
      ]);
      expect(s.first.ticketUrl, 'https://entradasfilmoteca.sacatuentrada.es/es/entradas/x/2026-12-12');
      expect(s.last.ticketUrl, isNull); // «Próximamente»: aún sin venta
      expect(s.last.director, 'René Clair');
    });
  });

  group('Cines Callao', () {
    String pase(String href, String hora, {int libres = 412}) => '''
<div class="col-lg-3 session-container tip popoverizable" popover-content="
  &lt;span style='font-size:14px;'&gt;Sala: &lt;b&gt;2&lt;/b&gt;
  &lt;br/&gt;Plazas disponibles: &lt;b&gt;$libres&lt;/b&gt; / 429
  &lt;br&gt;Numerada: &lt;b&gt; Sí &lt;/b&gt;&lt;/span&gt;" popover-title="Información">
  <div class="margin-top-0"><span class="label-cinema"><br></span></div>
  <a class="label vtasuccess sesion" href="$href"> $hora </a></div>''';

    final re = '''
<html><head><meta property="og:image" content="https://callao.reservaentradas.com/v.jpg"></head><body>
<h2 class="visible-xs">VENGADORES: DOOMSDAY</h2><h2 class="hidden-xs">VENGADORES: DOOMSDAY</h2>
<p>150 min.</p>
<ul class="nav nav-tabs">
 <li class="active"><a data-toggle="tab" href="#1">Mi <br> 09 / 12</a></li>
 <li><a data-toggle="tab" href="#2">Ju <br> 17 / 12</a></li>
 <li><a data-toggle="tab" href="#3">Vi <br> 18 / 12</a></li>
</ul>
<div class="tab-content">
 <div id="1" class="tab-pane fade in active"><div><p>DIGITAL</p><div class="sessions-list">${pase('https://www.reservaentradas.com/entrada/madrid/callao/vengadores-doomsday/1/?step=2', '18:00')}</div></div></div>
 <div id="2" class="tab-pane fade"><div><p>DIGITAL</p><div class="sessions-list">
   ${pase('https://www.reservaentradas.com/entrada/madrid/callao/vengadores-doomsday/26283/?step=2', '15:45')}
   ${pase('https://www.reservaentradas.com/entrada/madrid/callao/vengadores-doomsday/26284/?step=2', '19:00', libres: 0)}
 </div><p>3D</p><div class="sessions-list">${pase('https://www.reservaentradas.com/entrada/madrid/callao/vengadores-doomsday/26290/?step=2', '22:15')}</div></div></div>
 <div id="3" class="tab-pane fade"><div><p>DIGITAL</p><div class="sessions-list">${pase('https://www.reservaentradas.com/entrada/madrid/callao/vengadores-doomsday/26286/?step=2', '15:45')}</div></div></div>
</div></body></html>''';

    test('pases de ReservaEntradas con sala, butacas, formato y compra directa', () {
      final f = callaoReFilm(parseHtml(re), DateTime(2026, 12, 10))!;
      expect((f.title, f.durationMin, f.poster), ('Vengadores: Doomsday', 150, 'https://callao.reservaentradas.com/v.jpg'));
      expect(f.shows.map((s) => (s.start, s.room, s.format, s.free)), [
        (DateTime(2026, 12, 17, 15, 45), 'Sala 2', 'DIGITAL', 412),
        (DateTime(2026, 12, 17, 19), 'Sala 2', 'DIGITAL', 0),
        (DateTime(2026, 12, 17, 22, 15), 'Sala 2', '3D', 412),
        (DateTime(2026, 12, 18, 15, 45), 'Sala 2', 'DIGITAL', 412),
      ]); // el 9 ya pasó
      expect(f.shows[2].is3d, isTrue);
      expect(f.shows.first.ticketUrl, 'https://www.reservaentradas.com/entrada/madrid/callao/vengadores-doomsday/26283/?step=2');
      expect(callaoPrice(DateTime(2026, 12, 17, 22), is3d: true).$1, 9.0);
    });

    test('páginas de sesiones enlazadas, una por id', () {
      final pages = callaoSessionPages([
        parseHtml('<a href="https://www.reservaentradas.com/sesiones/madrid/callao/historias-del-kronen/570/">x</a>'
            '<a href="https://www.reservaentradas.com/sesiones/madrid/callao/vengadores-doomsday/567?proximamente=true&">y</a>'),
        parseHtml('<a href="https://www.reservaentradas.com/sesiones/madrid/callao/vengadores-doomsday/567?proximamente=true&">z</a>'),
      ]);
      expect(pages, [
        'https://www.reservaentradas.com/sesiones/madrid/callao/historias-del-kronen/570/',
        'https://www.reservaentradas.com/sesiones/madrid/callao/vengadores-doomsday/567/',
      ]);
    });

    test('el musical (se vende en entradas.com) no entra; el ciclo sin fechas sí, con su id', () {
      const html = '''
<div class="et_pb_column et_pb_column_1_3">
 <div class="et_pb_text_inner"><p>ESTRENO</p></div>
 <div class="et_pb_text_inner"><p>Salta Conmigo</p></div>
 <div class="et_pb_text_inner"><p>Sábado 12/12 17:30, 21:30</p></div>
 <a class="et_pb_button" href="https://www.entradas.com/artist/salta-conmigo-el-show-musical/?affiliate=3XP">Comprar</a>
</div>
<div class="et_pb_column et_pb_column_1_3">
 <div class="et_pb_text_inner"><p>Ciclo de cine</p></div>
 <div class="et_pb_text_inner"><p>XENON</p></div>
 <div class="et_pb_text_inner"><p>Jamón, jamón</p></div>
 <div class="et_pb_text_inner"><p>PRÓXIMO ESTRENO</p></div>
 <a class="et_pb_button" href="https://www.reservaentradas.com/sesiones/madrid/callao/avatar-fuego-y-ceniza/539/">Comprar</a>
 <a class="et_pb_button" href="https://www.reservaentradas.com/sesiones/madrid/callao/jamon-jamon/569/">Comprar</a>
</div>''';
      final films = callaoFilms(parseHtml(html), DateTime(2026, 12, 10));
      expect(films.map((f) => (f.title, f.cycle, f.reId)), [('Jamón, jamón', 'Ciclo Xenon', '569')]);
    });
  });

  test('Academia: «Hoy · 19:00» y «10/Dic · 19:00»', () {
    String act(String f, String n) =>
        '<div class="listadoActividades-actividad"><div class="listadoActividades-actividad-fecha">$f</div>'
        '<div class="listadoActividades-actividad-nombre">$n</div></div>';
    final s = academiaSessions(parseHtml(act('Hoy · 19:00', 'Ink') + act('11/Dic · 19:00', 'Obsession') + act('Sin fecha', 'X')),
        DateTime(2026, 12, 10));
    expect(s.map((x) => (x.title, x.start)), [('Ink', DateTime(2026, 12, 10, 19)), ('Obsession', DateTime(2026, 12, 11, 19))]);
  });

  test('Berlanga: duración en minutos', () {
    expect(['España', '1989', '90 min.', 'Comedia'].map(berlangaDuration).whereType<int>(), [90]);
    expect(berlangaDuration('107 min'), 107);
    expect(berlangaDuration("91'"), 91);
    expect(berlangaDuration('Comedia'), isNull);
  });

  test('Cineteca: versión por el campo Idioma', () {
    expect(cinetecaVersion('Idioma: Versión original en español y japonés con subtítulos en español'), 'VOSE');
    expect(cinetecaVersion('Idioma: V.O.S.E.'), 'VOSE');
    expect(cinetecaVersion('Idioma: Versión original en español'), 'ES');
    expect(cinetecaVersion('Idioma: Sin diálogos'), isNull);
    expect(cinetecaVersion(''), isNull);
  });

  test('eCartelera: país tras la duración y castellano de Hispanoamérica', () {
    expect(ecarteleraCountry(['122 min.', 'EE.UU.', 'Comedia', '+16']), 'EE.UU.');
    expect(ecarteleraCountry(['Animación', '+7']), isNull); // sin duración no se adivina
    expect(ecarteleraVoVersion('Argentina'), 'ES');
    expect(ecarteleraVoVersion('España'), 'ES');
    expect(ecarteleraVoVersion('Polonia'), 'VOSE');
  });

  group('Motor', () {
    Session s(String t, int h) => Session(source: 'x', cinema: 'C', title: t, start: DateTime(2026, 12, 10, h));
    SourceStatus st(int count, {bool ok = true}) =>
        SourceStatus(id: 'x', name: 'X', url: 'u', ok: ok, count: count, at: DateTime(2026, 12, 9));

    test('caída fuerte de pases es un aviso; una vez, no para siempre', () {
      expect(dropWarning(st(60), 10), contains('Solo 10 pases'));
      expect(dropWarning(st(60), 25), isNull);
      expect(dropWarning(st(8), 0), isNull); // fuente pequeña: no se compara
      expect(dropWarning(st(10, ok: false), 2), isNull); // la anterior ya avisó
      expect(dropWarning(null, 0), isNull);
    });

    test('sin título ni repetidos', () {
      expect(cleanSessions([s('A', 18), s('A', 18), s(' ', 19), s('B', 20)]).map((x) => x.title), ['A', 'B']);
    });

    test('horas imposibles no pasan', () {
      expect(() => at(DateTime(2026, 12, 10), '25:70'), throwsFormatException);
      expect(at(DateTime(2026, 12, 10), '24:30'), DateTime(2026, 12, 11, 0, 30));
    });
  });
}
