import '../model.dart';
import '../net.dart';
import '../text.dart';
import 'source.dart';

/// Palacio de la Prensa: la web vende con Janto, que tiene una API pública. La lista de
/// eventos (`/v5/events/01`) mezcla cine con monólogos y espectáculos: solo se leen los de
/// tipo «cine» (102), «cine v.o.s.e.» (106) y «pases especiales» (56). Cada evento tiene
/// sus pases en `/v5/sessions/<evento>/short/01` (hora en segundos Unix, sala, agotado).
/// El precio del evento va en céntimos. La V.O. es otro evento («(V.O.S.E.) RAY GUNN»).
const _web = 'https://palaciodelaprensa.com';
const _api = 'https://apiw5.janto.es/v5';
const cinemaPalacio = 'Palacio de la Prensa';

/// Janto distingue cada cine por la web que pregunta.
const _headers = {'Origin': _web, 'Referer': '$_web/'};

const _film = '102', _filmVose = '106', _special = '56';

/// Eventos de cine de la lista: id → evento.
Map<String, Map<String, dynamic>> palacioFilmEvents(Map<String, dynamic> data) {
  final events = data['events'];
  if (events is! Map) throw Exception('La API del Palacio de la Prensa ya no tiene la forma esperada');
  return {
    for (final e in events.values.cast<Map<String, dynamic>>())
      if ({_film, _filmVose, _special}.contains((e['type'] as Map?)?['type'])) e['id'] as String: e,
  };
}

final _prefix = RegExp(r'^\s*(?:pase especial|la cueva show presenta)\s*:?\s*', caseSensitive: false);

/// Pases de un evento. [t] es hoy.
List<Session> palacioSessions(Map<String, dynamic> event, Map<String, dynamic> data, DateTime t) {
  final rawTitle = clean(event['name'] as String?);
  final type = (event['type'] as Map?)?['type'];
  final special = type == _special || _prefix.hasMatch(rawTitle);
  final version = type == _filmVose ? 'VOSE' : detectVersion([rawTitle]);
  final title = tidyTitle(stripVersion(rawTitle.replaceFirst(_prefix, '')));
  final cents = int.tryParse('${event['price'] ?? ''}');
  final url = '$_web/espectaculo/${event['urlName']}/${event['id']}';
  final sessions = data['sessions'];
  if (sessions is! Map) return const [];
  final out = <Session>[];
  for (final s in sessions.values.cast<Map<String, dynamic>>()) {
    final secs = s['startSession'];
    if (secs is! int) continue;
    final start = madridFromEpoch(secs);
    if (start.isBefore(t)) continue;
    final room = clean(((s['venue'] as Map?)?['room'] as Map?)?['name'] as String?);
    out.add(Session(
      source: 'palacioprensa',
      cinema: cinemaPalacio,
      title: title,
      rawTitle: rawTitle,
      start: start,
      room: room.isEmpty ? null : room,
      version: version,
      durationMin: s['duration'] is int && s['duration'] > 0 ? s['duration'] as int : null,
      tags: [if (special) 'pase especial'],
      note: s['soldOut'] == 1 ? 'Entradas agotadas en web' : null,
      priceEur: cents == null || cents == 0 ? null : cents / 100,
      priceNote: event['severalPrices'] == 1 ? 'Desde' : null,
      ticketUrl: url,
      infoUrl: url,
      poster: event['image'] as String?,
    ));
  }
  return out;
}

final palacioPrensa = Source(
  id: 'palacioprensa',
  name: cinemaPalacio,
  url: _web,
  fetch: (Net net) async {
    final t = today();
    final events = palacioFilmEvents(
        await net.getJson('$_api/events/01?combinedsalesentities=20,99,105', headers: _headers) as Map<String, dynamic>);
    final out = <Session>[];
    var failed = 0;
    for (final e in events.values) {
      try {
        final data = await net.getJson('$_api/sessions/${e['id']}/short/01', headers: _headers) as Map<String, dynamic>;
        out.addAll(palacioSessions(e, data, t));
      } catch (_) {
        failed++;
      }
    }
    if (failed > 0 && failed * 2 >= events.length) {
      throw PartialRead(out, 'No cargaron $failed de ${events.length} películas del Palacio de la Prensa');
    }
    return out;
  },
);
