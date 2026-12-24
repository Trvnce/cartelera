import 'package:html/dom.dart';

import '../model.dart';
import '../net.dart';
import '../text.dart';
import 'source.dart';

/// Cines Plaza Coslada. Tienda sacatuentrada: `/es/hoy`, pese al nombre, trae TODOS los días
/// a la venta: una tarjeta por película y, por cada fecha, las horas con su compra directa
/// (los días sin pases llevan un «Comprar» oculto). La ficha (`/es/detalles/<película>`)
/// añade director, año, duración y el idioma de la copia. No dice la sala.
const _base = 'https://cinesplazacoslada.sacatuentrada.es/';
const _url = '${_base}es/hoy';
const _name = 'Cines Plaza Coslada';

/// Ficha de una película: pares «Etiqueta: valor».
Map<String, String> plazaCosladaInfo(Document doc) => {
      for (final label in doc.querySelectorAll('span.font-bold'))
        if (txt(label).endsWith(':')) txt(label).toLowerCase().replaceFirst(':', ''): txt(label.nextElementSibling),
    };

/// Tarjetas de película y la dirección de su ficha.
List<(Element, String?)> plazaCosladaCards(Document doc) => [
      for (final c in doc.querySelectorAll('.contenedor-producto'))
        (c, absUrl(_base, c.querySelector('a[href*="detalles/"]')?.attributes['href'])),
    ];

/// Pases de una tarjeta, con los datos de su ficha ([info], vacío si no cargó).
List<Session> plazaCosladaSessions(Element card, String? infoUrl, Map<String, String> info) {
  final rawTitle = txt(card.querySelector('.titulo'));
  if (rawTitle.isEmpty) return const [];
  final title = tidyTitle(stripVersion(
      rawTitle.replaceAll(RegExp(r'\((?:dolby atmos|vose[^)]*|3d)\)', caseSensitive: false), ' ')));
  final version = detectVersion([rawTitle]) ?? spokenVersion(info['idioma hablado'], info['subtítulos']);
  final director = info['director'] ?? '';
  final img = card.querySelector('.poster img');
  final poster = img?.attributes['data-src'] ?? img?.attributes['src'];
  final out = <Session>[];
  for (final times in card.querySelectorAll('.sesiones')) {
    final m = RegExp(r'(\d{2})/(\d{2})/(\d{2})').firstMatch(txt(times.parent?.querySelector('.fechas')));
    if (m == null) continue;
    final d = DateTime(2000 + int.parse(m[3]!), int.parse(m[2]!), int.parse(m[1]!));
    for (final a in times.querySelectorAll('a')) {
      final start = RegExp(r'^\d{1,2}[:.]\d{2}$').hasMatch(txt(a)) ? tryAt(d, txt(a)) : null;
      if (start == null) continue;
      out.add(Session(
        source: 'plazacoslada',
        cinema: _name,
        title: title,
        rawTitle: rawTitle,
        start: start,
        version: version,
        director: director.isEmpty ? null : director,
        year: firstInt(info['año de producción']),
        durationMin: firstInt(info['duración']),
        tags: [if (RegExp(r'\b3D\b', caseSensitive: false).hasMatch(rawTitle)) '3D'],
        ticketUrl: absUrl(_base, a.attributes['href']),
        infoUrl: infoUrl,
        poster: poster == null || poster.contains('no_image') ? null : poster,
      ));
    }
  }
  return out;
}

final plazaCoslada = Source(
  id: 'plazacoslada',
  name: _name,
  url: _url,
  fetch: (Net net) async {
    final cards = plazaCosladaCards(parseHtml(await net.getText(_url)));
    if (cards.isEmpty) throw Exception('La cartelera de Plaza Coslada ya no tiene la forma esperada');
    final out = <Session>[];
    for (final (card, infoUrl) in cards) {
      var info = const <String, String>{};
      if (infoUrl != null) {
        try {
          info = plazaCosladaInfo(parseHtml(await net.getText(infoUrl)));
        } catch (_) {/* sin ficha: el pase sale igual, con menos datos */}
      }
      out.addAll(plazaCosladaSessions(card, infoUrl, info));
    }
    return out;
  },
);
