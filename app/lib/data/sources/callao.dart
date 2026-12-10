import 'package:html/dom.dart';

import '../model.dart';
import '../net.dart';
import '../text.dart';
import 'source.dart';

/// Cines Callao: /cartelera-de-cine/ es una página hecha a mano (WordPress + Divi): una
/// columna por película con edad, versión («SÓLO VERSIÓN EN CASTELLANO»), cartel, título,
/// días («Viernes 4/12 15:45, 18:00») y botón de compra (ReservaEntradas). La ficha de cada
/// película da origen, director y duración: con el origen se distingue «ES» (española) de
/// «DOBLADA». Precio según su tarifa (la misma página la publica).
///
/// La página va con retraso (a veces faltan días o películas enteras), así que las horas
/// salen de ReservaEntradas, donde vende el cine: una página por película
/// (`/sesiones/madrid/callao/<película>/<id>/`) con pestañas por día y, en cada pase, sala,
/// butacas libres, formato (DIGITAL/3D) y enlace de compra directo. La página del cine
/// queda para ciclo, versión y ficha, y para las películas que ReservaEntradas aún no tiene.
const _base = 'https://cinescallao.es';
const _url = '$_base/cartelera-de-cine/';
const _re = 'https://www.reservaentradas.com';
const _reHome = '$_re/cine/madrid/callao/';
const cinemaCallao = 'Cines Callao';

(double, String) callaoPrice(DateTime s, {bool is3d = false}) => is3d
    ? (s.weekday == DateTime.wednesday ? (7.50, 'Miércoles 3D (no festivo); gafas aparte') : (9.00, 'Tarifa 3D; gafas aparte'))
    : switch (s.weekday) {
        DateTime.wednesday => (4.50, 'Miércoles (no festivo)'),
        DateTime.monday || DateTime.tuesday || DateTime.thursday => (7.50, 'Lunes, martes y jueves (no festivos)'),
        _ => (8.00, 'Viernes, sábado, domingo y festivos'),
      };

/// Un pase leído de ReservaEntradas.
class CallaoShow {
  CallaoShow(this.start, this.room, this.format, this.ticketUrl, this.free, this.total);
  final DateTime start;
  final String? room;
  final String format; // «DIGITAL», «3D»…
  final String? ticketUrl;
  final int? free; // butacas libres
  final int? total;
  bool get is3d => format.toUpperCase().contains('3D');
}

/// Película de ReservaEntradas con sus pases (solo los de hoy en adelante).
class CallaoReFilm {
  CallaoReFilm(this.title, this.durationMin, this.poster, this.shows);
  final String title;
  final int? durationMin;
  final String? poster;
  final List<CallaoShow> shows;
}

final _reSessions = RegExp(r'/sesiones/madrid/callao/([^/?#]+)/(\d+)');

/// Páginas de sesiones de ReservaEntradas enlazadas desde [docs], una por id.
List<String> callaoSessionPages(List<Document> docs) {
  final byId = <String, String>{};
  for (final d in docs) {
    for (final a in d.querySelectorAll('a[href]')) {
      final m = _reSessions.firstMatch(a.attributes['href']!);
      if (m != null) byId.putIfAbsent(m.group(2)!, () => '$_re/sesiones/madrid/callao/${m.group(1)}/${m.group(2)}/');
    }
  }
  return byId.values.toList();
}

/// Lee una página de sesiones de ReservaEntradas. [t] es hoy.
CallaoReFilm? callaoReFilm(Document doc, DateTime t) {
  final title = txt(doc.querySelector('h2.hidden-xs') ?? doc.querySelector('h2'));
  if (title.isEmpty) return null;
  final shows = <CallaoShow>[];
  final panes = {for (final p in doc.querySelectorAll('div.tab-pane')) p.id: p};
  for (final a in doc.querySelectorAll('ul.nav-tabs a[data-toggle="tab"]')) {
    final m = RegExp(r'(\d{1,2})\s*/\s*(\d{1,2})').firstMatch(txt(a));
    final pane = panes[(a.attributes['href'] ?? '').replaceFirst('#', '')];
    if (m == null || pane == null) continue;
    final dd = int.parse(m.group(1)!), mm = int.parse(m.group(2)!);
    if (mm < 1 || mm > 12 || dd < 1 || dd > 31) continue;
    final d = DateTime(inferYear(mm, dd, t), mm, dd);
    if (d.isBefore(t)) continue;
    var format = '';
    for (final el in pane.querySelectorAll('p, .session-container')) {
      if (el.localName == 'p') {
        format = txt(el);
        continue;
      }
      final link = el.querySelector('a');
      final hm = RegExp(r'\d{1,2}[:.]\d{2}').firstMatch(txt(link));
      if (link == null || hm == null) continue;
      final info = txt(parseHtml(el.attributes['popover-content'] ?? '').body);
      final room = RegExp(r'Sala:\s*(\S+)').firstMatch(info)?.group(1);
      final seats = RegExp(r'Plazas disponibles:\s*(\d+)\s*/\s*(\d+)').firstMatch(info);
      shows.add(CallaoShow(
        at(d, hm.group(0)!),
        room == null ? null : 'Sala $room',
        format,
        link.attributes['href'],
        seats == null ? null : int.parse(seats.group(1)!),
        seats == null ? null : int.parse(seats.group(2)!),
      ));
    }
  }
  final dur = RegExp(r'(\d{2,3})\s*min\.').firstMatch(txt(doc.body));
  return CallaoReFilm(
    tidyTitle(title),
    dur == null ? null : int.parse(dur.group(1)!),
    doc.querySelector('meta[property="og:image"]')?.attributes['content'],
    shows..sort((a, b) => a.start.compareTo(b.start)),
  );
}

final _day = RegExp(
    r'(lunes|martes|mi[eé]rcoles|jueves|viernes|s[aá]bado|domingo)\s*(\d{1,2})\s*/\s*(\d{1,2})((?:[\s,\-–y]*\d{1,2}[:.]\d{2}\s*h?)+)',
    caseSensitive: false);
final _time = RegExp(r'\d{1,2}[:.]\d{2}');
final _meta = RegExp(r'\baños\b|p[uú]blicos|menores|versi[oó]n|^estreno$|^ciclo de cine$|pr[oó]ximo estreno|^\W*$', caseSensitive: false);

String _text(Element e) {
  final ps = e.querySelectorAll('p, li, h1, h2, h3, h4, h5');
  return ps.isEmpty ? txt(e) : ps.map(txt).where((x) => x.isNotEmpty).join(' ');
}

/// Una película de la cartelera, antes de leer su ficha.
class CallaoFilm {
  CallaoFilm(this.title, this.cycle, this.versionText, this.times, this.ticketUrl, this.infoUrl, this.poster, this.premiere, [this.reId]);
  final String title;
  final String? cycle;
  final String versionText;
  final List<DateTime> times;
  final String? ticketUrl;
  final String? infoUrl;
  final String? poster;
  final bool premiere;
  final String? reId; // id de su página en ReservaEntradas, si la columna la enlaza
}

/// Enlace de compra de la columna, si es de esta película: la web a veces deja el botón de
/// otra («Vengadores» comprando «Avatar»). Si no cuadra, la página de Callao en ReservaEntradas.
String? _ticket(Element col, String title) {
  final key = normKey(title).split(' ').where((w) => w.length >= 4).firstOrNull;
  for (final a in col.querySelectorAll('a.et_pb_button')) {
    final href = a.attributes['href']?.replaceAll('&#038;', '&');
    if (href == null) continue;
    if (RegExp(r'/cine/madrid/callao/?$').hasMatch(href)) return href;
    if (key != null && normKey(href).contains(key)) return href;
  }
  return null;
}

/// Minúsculas y sin tildes: «Vengadores: Doomsday» → «vengadores doomsday».
String normKey(String s) {
  const from = 'áàäâéèëêíìïîóòöôúùüûñç', to = 'aaaaeeeeiiiioooouuuunc';
  final b = StringBuffer();
  for (final c in s.toLowerCase().split('')) {
    final i = from.indexOf(c);
    b.write(i >= 0 ? to[i] : (RegExp(r'[a-z0-9]').hasMatch(c) ? c : ' '));
  }
  return clean(b.toString());
}

/// Lee las columnas de la cartelera. [t] es hoy: los días ya pasados se descartan.
List<CallaoFilm> callaoFilms(Document doc, DateTime t) {
  final out = <CallaoFilm>[];
  for (final col in doc.querySelectorAll('.et_pb_column')) {
    if (col.querySelector('.et_pb_column') != null) continue;
    final texts = col.querySelectorAll('.et_pb_text_inner').map(_text).where((x) => x.isNotEmpty).toList();
    final times = <DateTime>[];
    for (final x in texts) {
      for (final m in _day.allMatches(x)) {
        final dd = int.parse(m.group(2)!), mm = int.parse(m.group(3)!);
        if (mm < 1 || mm > 12 || dd < 1 || dd > 31) continue;
        final d = DateTime(inferYear(mm, dd, t), mm, dd);
        if (d.isBefore(t)) continue;
        for (final h in _time.allMatches(m.group(4)!)) {
          times.add(at(d, h.group(0)!));
        }
      }
    }
    // Espectáculos que no son cine (p. ej. un musical) se venden en otras webs de entradas.
    final buys = col.querySelectorAll('a').map((a) => Uri.tryParse(a.attributes['href'] ?? '')?.host ?? '').toList();
    if (buys.any((h) => h.endsWith('entradas.com') && !h.contains('reservaentradas'))) continue;
    final reLinks = col.querySelectorAll('a.et_pb_button')
        .map((a) => _reSessions.firstMatch(a.attributes['href'] ?? '')).whereType<RegExpMatch>().toList();
    if (times.isEmpty && reLinks.isEmpty) continue;
    final isCycle = texts.any((x) => x.toLowerCase() == 'ciclo de cine');
    final names = texts.where((x) => x.length <= 90 && !_meta.hasMatch(x) && !_day.hasMatch(x)).toList();
    final link = col.querySelectorAll('.et_pb_image a').where((a) => (a.attributes['href'] ?? '').startsWith(_base)).firstOrNull;
    final img = col.querySelector('.et_pb_image img');
    String? title, cycle;
    if (isCycle && names.length >= 2) {
      cycle = 'Ciclo ${capWords(names[0])}';
      title = names[1];
    } else {
      title = names.firstOrNull ?? img?.attributes['alt'];
    }
    if (title == null || title.isEmpty) continue;
    // El botón a veces es de otra película: solo vale si su dirección lleva el título.
    final key = normKey(title).split(' ').where((w) => w.length >= 4).firstOrNull;
    final reId = key == null ? null : reLinks.where((m) => normKey(m.group(1)!).contains(key)).map((m) => m.group(2)!).firstOrNull;
    out.add(CallaoFilm(
      tidyTitle(title),
      cycle,
      texts.where((x) => RegExp(r'versi[oó]n|v\.?o\.?s\.?e', caseSensitive: false).hasMatch(x)).join(' '),
      times..sort(),
      _ticket(col, title),
      link?.attributes['href'],
      img?.attributes['src'],
      texts.any((x) => x.toLowerCase() == 'estreno'),
      reId,
    ));
  }
  return out;
}

/// Ficha de la película: «Origen: EEUU», «Director: …», «Duración: 121 min».
Map<String, String> callaoSheet(Document doc) {
  final out = <String, String>{};
  for (final p in doc.querySelectorAll('.et_pb_text_inner p')) {
    final m = RegExp(r'^([\p{L} ]{3,20}):\s*(.+)$', unicode: true).firstMatch(txt(p));
    if (m != null) out.putIfAbsent(m.group(1)!.toLowerCase(), () => m.group(2)!);
  }
  return out;
}

/// Versión de un pase: lo que diga la cartelera; «en castellano» es «ES» si la película es
/// española y «DOBLADA» si no (sin origen conocido, se deja sin marcar).
String? callaoVersion(String versionText, String? origin) {
  final v = detectVersion([versionText]);
  if (v != null) return v;
  if (!RegExp(r'castellano|espa[ñn]ol', caseSensitive: false).hasMatch(versionText) || origin == null) return null;
  return RegExp(r'espa[ñn]a', caseSensitive: false).hasMatch(origin) ? 'ES' : 'DOBLADA';
}

final callao = Source(
  id: 'callao',
  name: cinemaCallao,
  url: _url,
  fetch: (Net net) async {
    final t = today();
    final doc = parseHtml(await net.getText(_url));
    if (doc.querySelector('.et_pb_column') == null) throw Exception('La cartelera de Callao ya no tiene la forma esperada');
    final films = callaoFilms(doc, t);

    // Horarios de ReservaEntradas (si falla, se queda la página del cine).
    final re = <String, CallaoReFilm>{}; // id → película
    try {
      final pages = callaoSessionPages([parseHtml(await net.getText(_reHome)), doc]);
      for (final url in pages) {
        try {
          final f = callaoReFilm(parseHtml(await net.getText(url)), t);
          if (f != null) re[_reSessions.firstMatch(url)!.group(2)!] = f;
        } catch (_) {/* una película que no carga no tumba el resto */}
      }
    } catch (_) {/* ReservaEntradas caído: solo la página del cine */}

    // Empareja cada película del cine con la suya en ReservaEntradas (por enlace o título).
    final used = <String>{};
    String? match(CallaoFilm f) {
      if (f.reId != null && re.containsKey(f.reId)) return f.reId;
      final k = normKey(f.title);
      return re.entries.where((e) => normKey(e.value.title) == k).map((e) => e.key).firstOrNull;
    }

    final out = <Session>[];
    Future<void> emit(CallaoFilm? f, CallaoReFilm? r) async {
      var sheet = const <String, String>{};
      if (f?.infoUrl != null) {
        try {
          sheet = callaoSheet(parseHtml(await net.getText(f!.infoUrl!)));
        } catch (_) {/* sin ficha: la película sale igual, sin origen ni director */}
      }
      final version = f == null ? null : callaoVersion(f.versionText, sheet['origen']);
      final shows = r != null && r.shows.isNotEmpty
          ? r.shows
          : [for (final s in f?.times ?? const <DateTime>[]) CallaoShow(s, null, '', null, null, null)];
      for (final sh in shows) {
        final (price, pnote) = callaoPrice(sh.start, is3d: sh.is3d);
        final soldOut = sh.free == 0;
        out.add(Session(
          source: 'callao',
          cinema: cinemaCallao,
          title: f?.title ?? r!.title,
          start: sh.start,
          room: sh.room,
          version: version,
          director: sheet['director'],
          durationMin: firstInt(sheet['duración']) ?? r?.durationMin,
          cycle: f?.cycle,
          tags: [if (f?.cycle != null) 'ciclo', if (f?.premiere ?? false) 'estreno', if (sh.is3d) '3D'],
          note: soldOut ? 'Entradas agotadas en web' : null,
          priceEur: price,
          priceNote: sh.is3d ? pnote : '$pnote; 3D aparte',
          ticketUrl: sh.ticketUrl ?? f?.ticketUrl ?? _reHome,
          infoUrl: f?.infoUrl ?? _url,
          poster: f?.poster ?? r?.poster,
        ));
      }
    }

    for (final f in films) {
      final id = match(f);
      if (id != null) used.add(id);
      await emit(f, id == null ? null : re[id]);
    }
    for (final e in re.entries) {
      if (!used.contains(e.key) && e.value.shows.isNotEmpty) await emit(null, e.value);
    }
    return out;
  },
);
