import 'package:html/dom.dart';

import '../model.dart';
import '../net.dart';
import '../text.dart';
import 'source.dart';

/// Cines sin lector propio, desde eCartelera (su robots.txt permite /cines/): una página
/// por cine y día con película, cartel, director, país y pases (hora, formato, compra).
/// `vo`: sala de versión original; si el pase no trae formato, VOSE para películas no
/// españolas y «ES» para españolas.
///
/// Medido el 17-11-2026: eCartelera NO tiene sesiones de Pequeño Cine Estudio, Berlanga,
/// Equis, Casa de América, Casa de México, Artistic, Arapiles, Palacio de la Prensa,
/// Callao, Capitol ni Zoco Majadahonda. (Pequeño Cine Estudio, Artistic y Callao tienen
/// lector propio desde el 09-12-2026; mk2 Palacio de Hielo, desde el 09-12-2026 por la tarde:
/// aquí solo salían 2 días sueltos y su web trae 8.)
const _base = 'https://www.ecartelera.com/cines/';
const _daysAhead = 10;
/// Cada cine es una fuente propia (se puede desactivar por separado):
/// id → (página en eCartelera, nombre, sala de versión original).
const _cinemas = <String, (String, String, bool)>{
  'paz': ('40,0,1.html', 'mk2 Cine Paz', true),
  'ideal': ('54,0,1.html', 'Yelmo Cines Ideal', true),
  'principepio': ('53,0,1.html', 'Cinesa Príncipe Pío', false),
  'kinepolis': ('56,0,1.html', 'Kinépolis Ciudad de la Imagen', false),
  // eCartelera aún lo llama «Yelmo Cines Rivas Futura» (barrio del C. C. H2O); comprobado el
  // 08-12-2026 contra la cartelera del cine: mismos títulos y horas. Es el único cine de Rivas.
  'rivas': ('519,0,1.html', 'Yelmo Cines Rivas H2O', false),
  'toledo': ('471,0,1.html', 'mk2 Cinesur Luz del Tajo (Toledo)', false),
};
const _weekdays = {'lunes': 1, 'martes': 2, 'miercoles': 3, 'miércoles': 3, 'jueves': 4, 'viernes': 5, 'sabado': 6, 'sábado': 6, 'domingo': 7};

/// Fecha de un enlace de la fila de días. eCartelera numera los días en la dirección
/// («40,3,1.html» = hoy + 3), y eso manda: la etiqueta solo dice el día del mes, y a veces
/// hay preventas meses vista («Sábado 13» = 13 de marzo) que no son el 13 de este mes.
/// Si el número no cuadra con la etiqueta, el día se descarta.
DateTime? _dayDate(String label, String href, DateTime t) {
  final m = RegExp(r'(\d{1,2})\s*$').firstMatch(label.trim());
  final o = RegExp(r',(\d+),\d+\.html').firstMatch(href);
  if (o != null) {
    final d = DateTime(t.year, t.month, t.day + int.parse(o.group(1)!));
    return m == null || int.parse(m.group(1)!) == d.day ? d : null;
  }
  return m == null ? null : _dateFromDay(int.parse(m.group(1)!), t);
}

DateTime? _dateFromDay(int day, DateTime t) {
  for (var i = 0; i < 45; i++) {
    final d = t.add(Duration(days: i));
    if (d.day == day) return d;
  }
  return null;
}

/// Países de habla hispana: sus películas, en una sala de versión original, van en «ES».
const _spanishSpeaking = {
  'españa', 'argentina', 'méxico', 'mexico', 'chile', 'colombia', 'perú', 'peru', 'uruguay', 'venezuela', 'cuba',
  'bolivia', 'ecuador', 'paraguay', 'guatemala', 'honduras', 'el salvador', 'nicaragua', 'costa rica', 'panamá',
  'panama', 'república dominicana', 'republica dominicana', 'puerto rico',
};

/// País de la película en `p.data` («122 min. · EE.UU. · Comedia · +16»): el dato que va
/// justo después de la duración. Sin duración no se adivina (podría ser el género).
String? ecarteleraCountry(List<String> data) {
  final i = data.indexWhere((x) => RegExp(r'^\d+ min').hasMatch(x));
  if (i < 0 || i + 1 >= data.length) return null;
  final c = data[i + 1];
  return RegExp(r'^[\d+]').hasMatch(c) ? null : c;
}

/// Versión por país cuando el pase no la trae, en salas de versión original.
String ecarteleraVoVersion(String country) =>
    country.split(RegExp(r'\s*[,/]\s*')).any((c) => _spanishSpeaking.contains(c.trim().toLowerCase())) ? 'ES' : 'VOSE';

(double?, Map<int, double>, double?) _prices(Document doc) {
  double? general;
  double? extra3d;
  final reduced = <int, double>{};
  for (final p in doc.querySelectorAll('p.crow')) {
    final s = txt(p).toLowerCase();
    final nums = RegExp(r'(\d+[,.]\d{1,2})\s*(?:euros|€)').allMatches(s).map((m) => double.parse(m.group(1)!.replaceAll(',', '.'))).toList();
    if (nums.isEmpty) continue;
    // «+2,50 euros Proyecciones 3D»: recargo sobre la tarifa del día.
    final plus = RegExp(r'\+\s*(\d+[,.]\d{1,2})\s*(?:euros|€)[^.]*3d').firstMatch(s);
    if (plus != null) {
      extra3d ??= double.parse(plus.group(1)!.replaceAll(',', '.'));
      continue;
    }
    if (s.startsWith('precios') && general == null) {
      general = nums.first;
    } else if (s.startsWith('reducidos')) {
      _weekdays.forEach((k, v) {
        if (s.contains(k)) reduced[v] = nums.first;
      });
    }
  }
  return (general, reduced, extra3d);
}

List<Session> _parse(Document doc, String sourceId, String name, bool vo, DateTime d, (double?, Map<int, double>, double?) prices) {
  final (general, reduced, extra3d) = prices;
  final out = <Session>[];
  for (final it in doc.querySelectorAll('div.titem')) {
    final a = it.querySelector('.tit a');
    if (a == null) continue;
    final raw = txt(a);
    final (title, cycle) = splitCycle(stripVersion(raw));
    final data = it.querySelectorAll('p.data span').map(txt).toList();
    final dur = data.where((x) => RegExp(r'^\d+ min').hasMatch(x)).map(firstInt).firstOrNull;
    final country = ecarteleraCountry(data);
    final director = it.querySelectorAll('p.dir a').map(txt).join(', ');
    final img = it.querySelector('.tposter img')?.attributes['src'];
    for (final s in it.querySelectorAll('.sessions [data-session-time]')) {
      final time = s.attributes['data-session-time'];
      if (time == null) continue;
      final fmt = clean(s.attributes['data-session-format']);
      var version = detectVersion([fmt, raw]);
      if (version == null && vo && country != null) version = ecarteleraVoVersion(country);
      final DateTime start;
      try {
        start = at(d, time);
      } on FormatException {
        continue;
      }
      final is3d = RegExp(r'\b3d\b', caseSensitive: false).hasMatch(fmt);
      final base = reduced[start.weekday] ?? general;
      final price = base == null ? null : base + (is3d ? extra3d ?? 0 : 0);
      out.add(Session(
        source: sourceId,
        cinema: name,
        title: title,
        rawTitle: raw,
        start: start,
        version: version,
        director: director.isEmpty ? null : director,
        durationMin: dur,
        cycle: cycle,
        tags: fmt.isNotEmpty && detectVersion([fmt]) == null && !const ['2d', 'digital'].contains(fmt.toLowerCase()) ? [fmt] : [],
        priceEur: price,
        priceNote: price == null
            ? null
            : 'Tarifa publicada en eCartelera${reduced.containsKey(start.weekday) ? ' (día reducido)' : ''}'
                '${is3d && extra3d != null ? ' + recargo 3D' : is3d ? '; 3D puede llevar recargo' : ''}',
        ticketUrl: s.attributes['href'],
        infoUrl: a.attributes['href'],
        poster: img,
      ));
    }
  }
  return out;
}

/// Las fuentes de eCartelera, una por cine. Su `id` es `ecartelera:<cine>`.
final ecarteleraSources = <Source>[
  for (final e in _cinemas.entries) _cinemaSource(e.key, e.value.$1, e.value.$2, e.value.$3),
];

Source _cinemaSource(String id, String path, String name, bool vo) {
  final url = _base + path;
  final sourceId = 'ecartelera:$id';
  return Source(
    id: sourceId,
    name: '$name (vía eCartelera)',
    url: url,
    emptyIsOk: true,
    timeout: const Duration(minutes: 6),
    fetch: (Net net) async {
      final t = today();
      final doc = parseHtml(await net.getText(url));
      // Sin pases es normal a última hora; sin la lista de días, la página ha cambiado.
      if (doc.querySelector('ul.days') == null && doc.querySelector('div.titem') == null) {
        throw Exception('La página de eCartelera ya no tiene la forma esperada');
      }
      // Sin películas ni días: eCartelera ha dejado de publicar este cine (pasó con todos los
      // Kinépolis en dic. 2026). Se avisa en vez de dar por buena una cartelera vacía.
      if (doc.querySelector('div.titem') == null && doc.querySelector('ul.days a') == null) {
        throw Exception('eCartelera no publica ahora sesiones de este cine');
      }
      final prices = _prices(doc);
      final days = <(DateTime, String)>[];
      for (final a in doc.querySelectorAll('ul.days a')) {
        final href = a.attributes['href'];
        if (href == null) continue;
        final d = _dayDate(a.attributes['title'] ?? a.text, href, t);
        if (d != null && !d.isAfter(t.add(const Duration(days: _daysAhead)))) days.add((d, href));
      }
      if (days.isEmpty) days.add((t, url));
      final out = <Session>[];
      var failed = 0;
      for (final (d, href) in days) {
        // Un día que no carga (eCartelera a veces enlaza páginas que dan error) se salta:
        // no tumba el resto de la cartelera del cine.
        final Document page;
        try {
          page = href.replaceAll(RegExp(r'/$'), '') == url.replaceAll(RegExp(r'/$'), '') ? doc : parseHtml(await net.getText(href));
        } catch (_) {
          if (d == t) rethrow;
          failed++;
          continue;
        }
        out.addAll(_parse(page, sourceId, name, vo, d, prices));
      }
      if (days.length >= 4 && failed * 2 > days.length) {
        throw PartialRead(out, 'eCartelera no cargó $failed de ${days.length} días de este cine');
      }
      return out;
    },
  );
}
