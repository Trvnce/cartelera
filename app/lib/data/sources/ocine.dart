import '../model.dart';
import '../net.dart';
import '../text.dart';
import 'source.dart';

/// Ocine: cada cine tiene su web de venta (`tickets.<cine>.es`) con una API propia. Un POST
/// sin cuerpo a `/api/v1/sessions` devuelve la cartelera (unos 5 días): películas con sus
/// pases (sala, butacas libres, fecha y hora). Cada pase apunta a una «subpelícula»
/// (`idPelicula`) que es la misma película en un formato o versión concretos («Dune
/// Parte Tres (ATMOS) (VOSE)»); solo para las películas que tienen algún pase en V.O.
/// (propiedades 13 y 14) se lee cada subpelícula (`GET /api/v1/pelicula/<id>`) para saber
/// cuál lo es. Las demás van dobladas si su título original es otro, o sin marcar.
const _cinemas = <String, (String, String)>{
  // id → (web de venta, nombre)
  'xmadrid': ('tickets.ocineurbanxmadrid.es', 'Ocine Urban X-Madrid (Alcorcón)'),
  'caleido': ('tickets.ocineurbancaleido.es', 'Ocine Urban Caleido'),
  'eboli': ('tickets.ocineplazaeboli.es', 'Ocine Plaza Éboli (Pinto)'),
  'quadernillos': ('tickets.ocinequadernillos.es', 'Ocine Quadernillos (Alcalá de Henares)'),
};

const _vo = {13, 14}; // «Versió original», «Versió VOSE»
const _prop3d = 4;

Set<int> _props(Object? p) => {for (final x in (p as List? ?? const [])) if (x is int) x};

/// Versión de una subpelícula por su ficha (`/api/v1/pelicula/<id>`).
String? ocineVersion(Map<String, dynamic> sub) {
  final p = _props(sub['propietats']);
  if (p.contains(14)) return 'VOSE';
  if (p.contains(13)) return 'VO';
  return detectVersion([sub['titol'] as String?]);
}

/// Pases de la respuesta de `/api/v1/sessions`. [subs] da la versión de cada subpelícula
/// ya leída; [t] es hoy.
List<Session> ocineSessions(Map<String, dynamic> data, String host, String sourceId, String cinema, DateTime t,
    {Map<int, String?> subs = const {}}) {
  final out = <Session>[];
  eachItem<Map<String, dynamic>>(data['pelicules'] as List? ?? const [], (p) {
    if (p['esdeveniment'] == true && p['categoria'] != 'grup') return;
    final rawTitle = clean(p['titol'] as String?);
    final title = tidyTitle(stripVersion(rawTitle));
    final original = clean(p['titolOriginal'] as String?);
    final foreign = original.isNotEmpty && normTitle(original) != normTitle(rawTitle);
    final props = _props(p['propietats']);
    for (final s in (p['sessions'] as List? ?? const []).cast<Map<String, dynamic>>()) {
      final d = DateTime.tryParse('${s['data']}');
      final h = '${s['hora'] ?? ''}';
      if (d == null || !RegExp(r'^\d{1,2}:\d{2}').hasMatch(h)) continue;
      final start = tryAt(d, h);
      if (start == null || start.isBefore(t)) continue;
      final sub = s['idPelicula'];
      final dubbed = foreign ? 'DOBLADA' : null;
      // Subpelícula leída: su versión manda. Si no, la del título; y si la película tiene
      // pases en V.O. sin saber cuáles, mejor sin marcar que marcar mal.
      final version = subs.containsKey(sub)
          ? subs[sub] ?? dubbed
          : detectVersion([rawTitle]) ?? (props.any(_vo.contains) ? null : dubbed);
      final mins = int.tryParse('${p['durada'] ?? ''}');
      final free = s['disponibles'];
      final room = clean(s['nomSala'] as String?);
      out.add(Session(
        source: sourceId,
        cinema: cinema,
        title: title,
        rawTitle: rawTitle,
        start: start,
        room: room.isEmpty ? null : capWords(room),
        version: version,
        durationMin: mins == null || mins == 0 ? null : mins,
        tags: [if (props.contains(_prop3d)) '3D'],
        note: free == 0 ? 'Entradas agotadas en web' : null,
        ticketUrl: 'https://$host/?plan=${s['planificacio']}&extern=1&idioma=es',
        infoUrl: 'https://$host/',
        poster: p['posterUrl'] is String ? 'https://$host${p['posterUrl']}' : null,
      ));
    }
  });
  return out;
}

Source _source(String id, String host, String name) => Source(
      id: 'ocine:$id',
      name: name,
      url: 'https://$host/',
      fetch: (Net net) async {
        final data = await net.getJson('https://$host/api/v1/sessions', post: true);
        if (data is! Map<String, dynamic> || data['pelicules'] is! List) {
          throw Exception('La API de $name ya no tiene la forma esperada');
        }
        // Subpelículas de las películas con algún pase en V.O.: se mira cuál lo es.
        final subs = <int, String?>{};
        final tried = <int>{};
        for (final p in (data['pelicules'] as List).cast<Map<String, dynamic>>()) {
          if (!_props(p['propietats']).any(_vo.contains)) continue;
          for (final s in (p['sessions'] as List? ?? const []).cast<Map<String, dynamic>>()) {
            final id = s['idPelicula'];
            if (id is! int || !tried.add(id)) continue;
            try {
              subs[id] = ocineVersion(await net.getJson('https://$host/api/v1/pelicula/$id') as Map<String, dynamic>);
            } catch (_) {/* sin ficha: el pase sale sin versión */}
          }
        }
        return ocineSessions(data, host, 'ocine:$id', name, today(), subs: subs);
      },
    );

/// Las fuentes de Ocine, una por cine. Su `id` es `ocine:<cine>`.
final ocineSources = <Source>[for (final e in _cinemas.entries) _source(e.key, e.value.$1, e.value.$2)];
