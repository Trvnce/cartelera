import 'package:html/dom.dart';

import '../model.dart';
import '../net.dart';
import '../text.dart';
import 'source.dart';

/// Cines La Rambla (Coslada; no confundir con el de Cambrils). Vende en Kinetike, una web
/// ASP.NET: la portada enseña las películas de un día, con sala y hora, y la flecha «día
/// siguiente» reenvía el formulario de la página (`imgSiguiente`). No usa cookies: la sesión
/// va en la dirección del formulario. La ficha (`sesionesFuturas.aspx?idPelicula=`) añade el
/// idioma de la copia y sirve de enlace de compra, porque el de cada hora solo funciona
/// dentro de la sesión.
const _views = 'https://kinetike.com:83/views/';
const _url = '${_views}init.aspx?cine=RAMBLA';
const _name = 'Cines La Rambla (Coslada)';
const _days = 9;

String _filmPage(String id) => '${_views}sesionesFuturas.aspx?idPelicula=$id&cine=RAMBLA';

/// Día que enseña la página.
DateTime? ramblaDay(Document doc) {
  final m = RegExp(r'(\d{2})/(\d{2})/(\d{4})').firstMatch(txt(doc.querySelector('#lblContFecha')));
  return m == null ? null : DateTime(int.parse(m[3]!), int.parse(m[2]!), int.parse(m[1]!));
}

/// Dirección y campos que hay que reenviar para pasar al día siguiente.
(String, Map<String, String>)? ramblaNextDay(Document doc) {
  final action = absUrl(_views, doc.querySelector('form#formulario')?.attributes['action']);
  if (action == null || doc.querySelector('#imgSiguiente') == null) return null;
  return (
    action,
    {
      for (final i in doc.querySelectorAll('input[type="hidden"]'))
        if (i.attributes['name'] != null) i.attributes['name']!: i.attributes['value'] ?? '',
      'imgSiguiente.x': '5',
      'imgSiguiente.y': '5',
    },
  );
}

/// Versión según la ficha de la película.
String? ramblaVersion(Document doc) =>
    spokenVersion(txt(doc.querySelector('#lblIdioma')), txt(doc.querySelector('#lblSubt')));

/// Pases de un día, con el id de su película. [versions]: id → versión de su ficha.
List<(String, Session)> ramblaSessions(Document doc, [Map<String, String?> versions = const {}]) {
  final out = <(String, Session)>[];
  for (final card in doc.querySelectorAll('.panel_peli')) {
    final img = card.querySelector('input[type="image"]');
    final rawTitle = clean(img?.attributes['alt']);
    // Espectáculos en directo («El musical de los cuentos»): no son cine.
    if (rawTitle.isEmpty || rawTitle.toUpperCase().startsWith('EL MUSICAL ')) continue;
    // «EN 3D --- VENGADORES: DOOMSDAY», «EN VOSE -- ROSE».
    final title = tidyTitle(stripVersion(
        rawTitle.replaceFirst(RegExp(r'^EN\s+(?:3D|VOSE?|V\.O\.S?\.?E?\.?)\s*-+\s*', caseSensitive: false), '')));
    final info = txt(card.querySelector('.infoPeliSesion'));
    for (final a in card.querySelectorAll('a[href*="numEntradas.aspx"]')) {
      final m = RegExp(r'idPelicula=(\d+)&cine=RAMBLA&fecha=(\d{2})/(\d{2})/(\d{4})&hora=(\d{1,2}:\d{2})&sala=(\d+)')
          .firstMatch(a.attributes['href']!);
      if (m == null) continue;
      final start = tryAt(DateTime(int.parse(m[4]!), int.parse(m[3]!), int.parse(m[2]!)), m[5]!);
      if (start == null) continue;
      out.add((
        m[1]!,
        Session(
          source: 'larambla',
          cinema: _name,
          title: title,
          rawTitle: rawTitle,
          start: start,
          room: 'Sala ${m[6]}',
          version: detectVersion([rawTitle]) ?? versions[m[1]],
          durationMin: firstInt(RegExp(r'(\d+)\s*min').firstMatch(info)?.group(1)),
          tags: [if (RegExp(r'\b3D\b', caseSensitive: false).hasMatch(rawTitle)) '3D'],
          ticketUrl: _filmPage(m[1]!),
          infoUrl: _filmPage(m[1]!),
          poster: absUrl(_views, img?.attributes['src']),
        ),
      ));
    }
  }
  return out;
}

final laRambla = Source(
  id: 'larambla',
  name: _name,
  url: 'https://cineslarambla.es/',
  fetch: (Net net) async {
    var doc = parseHtml(await net.getText(_url));
    var day = ramblaDay(doc);
    if (day == null) throw Exception('La venta de La Rambla ya no tiene la forma esperada');
    final pages = [doc];
    String? problem;
    while (pages.length < _days) {
      final next = ramblaNextDay(doc);
      if (next == null) break;
      try {
        doc = parseHtml(await net.postForm(next.$1, next.$2));
      } catch (_) {
        problem = 'La Rambla solo cargó ${pages.length} de $_days días';
        break;
      }
      final d = ramblaDay(doc);
      if (d == null || !d.isAfter(day!)) break; // no hay más días
      day = d;
      pages.add(doc);
    }
    final versions = <String, String?>{};
    for (final id in {for (final p in pages) ...ramblaSessions(p).map((e) => e.$1)}) {
      try {
        versions[id] = ramblaVersion(parseHtml(await net.getText(_filmPage(id))));
      } catch (_) {/* sin ficha: pase sin versión */}
    }
    final out = [for (final p in pages) ...ramblaSessions(p, versions).map((e) => e.$2)];
    if (problem != null) throw PartialRead(out, problem);
    return out;
  },
);
