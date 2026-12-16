import 'package:html/dom.dart';

import '../model.dart';
import '../net.dart';
import '../text.dart';
import 'source.dart';

/// ReservaEntradas: la web de venta de varios cines (Callao, Conde Duque Morasol, Restón…).
/// Cada cine tiene su portada (`/cine/madrid/<cine>/`) que enlaza una página por película
/// (`/sesiones/madrid/<cine>/<película>/<id>/`) con pestañas por día y, en cada pase, sala,
/// butacas libres, formato (DIGITAL/3D), versión si no es la doblada («Formato: (VOSE)») y
/// enlace de compra directo.
const reBase = 'https://www.reservaentradas.com';

String reHome(String cinema) => '$reBase/cine/madrid/$cinema/';

/// Un pase leído de ReservaEntradas.
class ReShow {
  ReShow(this.start, this.room, this.format, this.ticketUrl, this.free, this.total, [this.version]);
  final DateTime start;
  final String? room;
  final String format; // «DIGITAL», «3D»…
  final String? ticketUrl;
  final int? free; // butacas libres
  final int? total;
  final String? version; // «VOSE» si el pase lo dice
  bool get is3d => format.toUpperCase().contains('3D');
}

/// Película de ReservaEntradas con sus pases (solo los de hoy en adelante).
class ReFilm {
  ReFilm(this.title, this.durationMin, this.poster, this.shows);
  final String title;
  final int? durationMin;
  final String? poster;
  final List<ReShow> shows;
}

RegExp _sessions(String cinema) => RegExp('/sesiones/madrid/${RegExp.escape(cinema)}/([^/?#]+)/(\\d+)');

/// Id de la película en la dirección de su página de sesiones.
String? reFilmId(String cinema, String url) => _sessions(cinema).firstMatch(url)?.group(2);

/// Páginas de sesiones de ReservaEntradas de [cinema] enlazadas desde [docs], una por id.
List<String> reSessionPages(String cinema, List<Document> docs) {
  final pat = _sessions(cinema);
  final byId = <String, String>{};
  for (final d in docs) {
    for (final a in d.querySelectorAll('a[href]')) {
      final m = pat.firstMatch(a.attributes['href']!);
      if (m != null) byId.putIfAbsent(m.group(2)!, () => '$reBase/sesiones/madrid/$cinema/${m.group(1)}/${m.group(2)}/');
    }
  }
  return byId.values.toList();
}

/// Lee una página de sesiones de ReservaEntradas. [t] es hoy.
ReFilm? reFilm(Document doc, DateTime t) {
  final title = txt(doc.querySelector('h2.hidden-xs') ?? doc.querySelector('h2'));
  if (title.isEmpty) return null;
  final shows = <ReShow>[];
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
      final pop = el.attributes['popover-content'] ?? '';
      final info = txt(parseHtml(pop.replaceAll(RegExp(r'<br\s*/?>'), ' ')).body);
      final room = RegExp(r'Sala:\s*(\S+)').firstMatch(info)?.group(1);
      final seats = RegExp(r'Plazas disponibles:\s*(\d+)\s*/\s*(\d+)').firstMatch(info);
      final fmt = RegExp(r'Formato:\s*([^\n]*?)\s*(?:Plazas|Numerada|$)').firstMatch(info)?.group(1);
      shows.add(ReShow(
        at(d, hm.group(0)!),
        room == null ? null : 'Sala $room',
        format,
        link.attributes['href'],
        seats == null ? null : int.parse(seats.group(1)!),
        seats == null ? null : int.parse(seats.group(2)!),
        fmt == null ? null : detectVersion([fmt]),
      ));
    }
  }
  final dur = RegExp(r'(\d{2,3})\s*min\.').firstMatch(txt(doc.body));
  return ReFilm(
    tidyTitle(title),
    dur == null ? null : int.parse(dur.group(1)!),
    doc.querySelector('meta[property="og:image"]')?.attributes['content'],
    shows..sort((a, b) => a.start.compareTo(b.start)),
  );
}

/// «SES. ESP. EL CASCANUECES (BALLET DIFERIDO)» y similares: ópera, ballet o conciertos
/// grabados, que el cine vende como «sesión especial».
final _special = RegExp(r'^\s*ses(?:i[oó]n)?\.?\s*esp(?:ecial)?\.?\s*[-:]?\s*', caseSensitive: false);

/// Un cine que solo publica en ReservaEntradas: su portada y la página de cada película.
Source reservaEntradasSource({required String id, required String cinema, required String name}) {
  final home = reHome(cinema);
  return Source(
    id: id,
    name: name,
    url: home,
    fetch: (Net net) async {
      final t = today();
      final doc = parseHtml(await net.getText(home));
      if (doc.querySelector('#sesioneshoy, .tab-content') == null) {
        throw Exception('La página de $name en ReservaEntradas ya no tiene la forma esperada');
      }
      final pages = reSessionPages(cinema, [doc]);
      final out = <Session>[];
      var failed = 0;
      for (final url in pages) {
        final ReFilm? f;
        try {
          f = reFilm(parseHtml(await net.getText(url)), t);
        } catch (_) {
          failed++; // una película que no carga no tumba el resto
          continue;
        }
        if (f == null) continue;
        final special = _special.hasMatch(f.title) || url.contains('/ses-esp-');
        final title = tidyTitle(stripVersion(f.title.replaceFirst(_special, '')));
        for (final sh in f.shows) {
          out.add(Session(
            source: id,
            cinema: name,
            title: title,
            rawTitle: f.title,
            start: sh.start,
            room: sh.room,
            version: sh.version ?? detectVersion([f.title]),
            durationMin: f.durationMin,
            tags: [if (special) 'pase especial', if (sh.is3d) '3D'],
            note: sh.free == 0 ? 'Entradas agotadas en web' : null,
            ticketUrl: sh.ticketUrl ?? url,
            infoUrl: url,
            poster: f.poster,
          ));
        }
      }
      if (pages.length >= 4 && failed * 2 > pages.length) {
        throw PartialRead(out, 'ReservaEntradas no cargó $failed de ${pages.length} películas de $name');
      }
      return out;
    },
  );
}

final condeDuque = reservaEntradasSource(
    id: 'condeduque', cinema: 'condeduqueauditoriomorasol', name: 'Conde Duque Auditorio Morasol');
final reston = reservaEntradasSource(id: 'reston', cinema: 'restoncinema', name: 'Restón Cinema (Valdemoro)');
