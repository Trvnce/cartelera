import 'dart:convert';

import 'package:cartelera/data/alert_memory.dart';
import 'package:cartelera/data/alerts.dart';
import 'package:cartelera/data/model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _now = DateTime(2026, 11, 27, 12);

Session _s(String title, {String source = 'renoir', String cinema = 'Renoir Princesa', int day = 28, int hour = 20, List<String>? tags, bool stale = false, String? room}) =>
    Session(room: room, source: source, cinema: cinema, title: title, start: DateTime(2026, 11, day, hour), tags: tags, stale: stale);

SourceStatus _st(String id, {bool ok = true}) =>
    SourceStatus(id: id, name: id, url: 'https://$id', ok: ok, count: 1, at: _now);

Snapshot _snap(List<Session> sessions, {List<SourceStatus>? sources}) =>
    Snapshot(generatedAt: _now, sources: sources ?? [_st('renoir'), _st('academia')], sessions: sessions);

void main() {
  final watchFilm = AlertPrefs(films: {normTitle('Perfect Days'): 'Perfect Days'});

  test('película vigilada: avisa cuando llega a un cine, no de cada pase que se añade', () {
    // Llega: todos sus pases van en el mismo aviso.
    final found = newAlertMatches(_snap([]), _snap([_s('Perfect Days', hour: 18), _s('Perfect Days', hour: 22), _s('Otra', hour: 22)]), watchFilm, now: _now);
    expect(found.map((s) => s.start.hour), [18, 22]);
    // Ya estaba en ese cine: un pase más no avisa.
    final prev = _snap([_s('Perfect Days', hour: 18)]);
    expect(newAlertMatches(prev, _snap([_s('Perfect Days', hour: 18), _s('Perfect Days', hour: 22)]), watchFilm, now: _now), isEmpty);
    // Llega a otro cine: sí avisa.
    final other = _s('Perfect Days', source: 'academia', cinema: 'Academia de Cine');
    expect(newAlertMatches(prev, _snap([_s('Perfect Days', hour: 18), other]), watchFilm, now: _now).single.cinema, 'Academia de Cine');
    // Se le acabaron los pases (solo quedaba uno ya pasado) y vuelve: avisa otra vez.
    final gone = _snap([_s('Perfect Days', day: 26)]);
    expect(newAlertMatches(gone, _snap([_s('Perfect Days', day: 30)]), watchFilm, now: _now), hasLength(1));
  });

  test('un cine vigilado sigue avisando de cada pase nuevo, también de películas vigiladas', () {
    final prefs = watchFilm.copyWith(sources: {'renoir'});
    final prev = _snap([_s('Perfect Days', hour: 18)]);
    final found = newAlertMatches(prev, _snap([_s('Perfect Days', hour: 18), _s('Perfect Days', hour: 22)]), prefs, now: _now);
    expect(found.map((s) => s.start.hour), [22]);
  });

  test('avisa de cualquier pase nuevo en un cine vigilado', () {
    final prefs = AlertPrefs(sources: {'academia'});
    final prev = _snap([]);
    final fresh = _snap([
      _s('Coloquio', source: 'academia', cinema: 'Academia de Cine'),
      _s('Solo socios', source: 'academia', cinema: 'Academia de Cine', tags: ['solo académicos']),
      _s('En otro cine'),
    ]);
    expect(newAlertMatches(prev, fresh, prefs, now: _now).map((s) => s.title), ['Coloquio']);
  });

  test('sin lectura anterior, o si la fuente falló la vez anterior, no hay nada nuevo', () {
    final fresh = _snap([_s('Perfect Days')]);
    expect(newAlertMatches(null, fresh, watchFilm, now: _now), isEmpty);
    final failed = _snap([], sources: [_st('renoir', ok: false)]);
    expect(newAlertMatches(failed, fresh, watchFilm, now: _now), isEmpty);
    // Fuente recién activada: no estaba en la lectura anterior.
    final without = _snap([], sources: [_st('academia')]);
    expect(newAlertMatches(without, fresh, watchFilm, now: _now), isEmpty);
  });

  test('ignora pases ya empezados y los heredados de una lectura vieja', () {
    final prev = _snap([]);
    final fresh = _snap([_s('Perfect Days', day: 27, hour: 10), _s('Perfect Days', stale: true)]);
    expect(newAlertMatches(prev, fresh, watchFilm, now: _now), isEmpty);
  });

  test('película con cines elegidos: solo avisa al llegar a uno de ellos', () {
    final key = normTitle('Perfect Days');
    final prefs = AlertPrefs(films: {key: 'Perfect Days'}, filmSources: {key: {'academia'}});
    final renoir = _s('Perfect Days');
    final academia = _s('Perfect Days', source: 'academia', cinema: 'Academia de Cine');
    // Llega a un cine que no interesa: nada.
    expect(newAlertMatches(_snap([]), _snap([renoir]), prefs, now: _now), isEmpty);
    // Llega al elegido: avisa, aunque ya estuviera en otro.
    expect(newAlertMatches(_snap([renoir]), _snap([renoir, academia]), prefs, now: _now).single.cinema, 'Academia de Cine');
    // Solo se leen los cines elegidos.
    expect(prefs.sourcesToRead({}).map((s) => s.id), ['academia']);
    // Sin cines elegidos, vuelve a valer cualquiera.
    expect(prefs.copyWith(filmSources: {}).sourcesToRead({}).length, greaterThan(1));
  });

  test('los cines elegidos se guardan y se olvidan al dejar de vigilar', () async {
    SharedPreferences.setMockInitialValues({});
    final p = await SharedPreferences.getInstance();
    await AlertPrefs(films: {'x': 'X'}, filmSources: {'x': {'golem', 'renoir'}, 'y': {'cba'}}).write(p);
    final back = AlertPrefs.read(p);
    expect(back.cinemasOf('x'), {'golem', 'renoir'});
    expect(back.cinemasOf('y'), isEmpty); // ya no se vigila
  });

  test('qué fuentes se leen en segundo plano', () {
    final onlyCinema = AlertPrefs(sources: {'academia', 'golem'});
    expect(onlyCinema.sourcesToRead({'golem'}).map((s) => s.id), ['academia']);
    final ids = watchFilm.sourcesToRead({}).map((s) => s.id).toList();
    expect(ids, containsAll(['academia', 'renoir', 'filmoteca']));
  });

  test('la mezcla parcial sustituye solo lo de las fuentes leídas', () {
    final prev = _snap([_s('Vieja Renoir'), _s('Academia', source: 'academia', cinema: 'Academia de Cine')]);
    final fresh = Snapshot(generatedAt: _now.add(const Duration(hours: 1)), sources: [_st('renoir')], sessions: [_s('Nueva Renoir')]);
    final m = mergePartialSnapshot(prev, fresh);
    expect(m.sessions.map((s) => s.title), unorderedEquals(['Nueva Renoir', 'Academia']));
    expect(m.generatedAt, prev.generatedAt); // no se leyó todo
    final all = Snapshot(generatedAt: fresh.generatedAt, sources: [_st('renoir'), _st('academia')], sessions: const []);
    expect(mergePartialSnapshot(prev, all).generatedAt, fresh.generatedAt);
  });

  test('watchlist: avisa de las películas suyas que llegan, sin vigilarlas una a una', () {
    final prefs = AlertPrefs(watchlist: true);
    expect(prefs.isEmpty, isFalse);
    expect(prefs.sourcesToRead({}).map((s) => s.id), containsAll(['academia', 'renoir']));
    final prev = _snap([]);
    final fresh = _snap([_s('Fallen Angels'), _s('Otra')]);
    final wl = {normTitle('Fallen Angels')};
    expect(newAlertMatches(prev, fresh, prefs, now: _now, inWatchlist: wl.contains).map((s) => s.title), ['Fallen Angels']);
    // Sin saber qué hay en la watchlist, o con el aviso apagado, nada.
    expect(newAlertMatches(prev, fresh, prefs, now: _now), isEmpty);
    expect(newAlertMatches(prev, fresh, AlertPrefs(sources: {'golem'}), now: _now, inWatchlist: wl.contains), isEmpty);
    // Más pases de una película de la watchlist que ya estaba en ese cine: sin aviso.
    expect(newAlertMatches(fresh, _snap([_s('Fallen Angels'), _s('Fallen Angels', hour: 22)]), prefs, now: _now, inWatchlist: wl.contains), isEmpty);
  });

  test('las preferencias se guardan y se leen igual', () async {
    final a = AlertPrefs(films: {'x': 'X'}, sources: {'golem'}, interval: const Duration(minutes: 30));
    expect(a.isEmpty, isFalse);
    expect(a.copyWith(films: {}, sources: {}).isEmpty, isTrue);
    expect(a.copyWith(films: {}, sources: {}, watchlist: true).isEmpty, isFalse);
    expect(a.copyWith(watchlist: true).interval, const Duration(minutes: 30));
  });

  test('un cine que solo publica los pases de hoy no «vuelve a llegar» cada mañana', () {
    final memory = AlertMemory();
    final monday = _snap([_s('Perfect Days', day: 27, hour: 20)]);
    memory.learn(monday, _now);
    // Al día siguiente: la lectura guardada ya no tiene pases por delante.
    final tuesday = DateTime(2026, 11, 28, 10);
    final fresh = _snap([_s('Perfect Days', day: 28, hour: 20)]);
    expect(newAlertMatches(monday, fresh, watchFilm, now: tuesday), hasLength(1)); // sin memoria, se repetía
    expect(newAlertMatches(monday, fresh, watchFilm, memory: memory, now: tuesday), isEmpty);
    // Si pasan muchos días sin estar en ese cine, sí es una llegada.
    final later = DateTime(2026, 12, 12, 10);
    final back = Snapshot(generatedAt: later, sources: [_st('renoir')], sessions: [
      Session(source: 'renoir', cinema: 'Renoir Princesa', title: 'Perfect Days', start: DateTime(2026, 12, 12, 20)),
    ]);
    expect(newAlertMatches(monday, back, watchFilm, memory: memory, now: later), hasLength(1));
  });

  test('asignar o cambiar la sala no es un pase nuevo', () {
    final prefs = AlertPrefs(sources: {'renoir'});
    expect(newAlertMatches(_snap([_s('Alien')]), _snap([_s('Alien', room: 'Sala 3')]), prefs, now: _now), isEmpty);
  });

  test('una fuente que falló pero conserva sus pases sí avisa de lo que llegó mientras', () {
    final prev = _snap([_s('Otra', stale: true)], sources: [_st('renoir', ok: false)]);
    final fresh = _snap([_s('Otra'), _s('Perfect Days')]);
    expect(newAlertMatches(prev, fresh, watchFilm, now: _now).map((s) => s.title), ['Perfect Days']);
  });

  test('lo ya contado no se repite aunque la cartelera guardada lo haya perdido', () {
    final prefs = AlertPrefs(sources: {'renoir'});
    final memory = AlertMemory()..learn(_snap([_s('Alien')]), _now);
    expect(newAlertMatches(_snap([]), _snap([_s('Alien')]), prefs, memory: memory, now: _now), isEmpty);
    // Y sobrevive a guardarse y leerse.
    final back = AlertMemory.fromJson(jsonDecode(jsonEncode(memory.toJson())) as Map<String, dynamic>);
    expect(back.sawSlot(_s('Alien')), isTrue);
    expect(back.wasPlaying(_s('Alien', hour: 23), _now), isTrue);
    expect(back.knowsSource('renoir'), isTrue);
    // Lo que ya ha empezado se olvida.
    back.learn(_snap([]), DateTime(2026, 11, 29));
    expect(back.sawSlot(_s('Alien')), isFalse);
  });

  test('un cine que publica la semana entera da un solo aviso; una película vigilada, el suyo', () {
    final prefs = watchFilm.copyWith(sources: {'renoir'});
    final found = [
      for (final t in ['Alien', 'Ordet', 'Vértigo', 'Stalker']) ...[_s(t), _s(t, hour: 22)],
      _s('Perfect Days', hour: 19),
    ];
    final notes = planAlerts(found, prefs);
    expect(notes, hasLength(2));
    expect(notes.first.payload, normTitle('Perfect Days'));
    expect(notes.first.title, 'Pase nuevo: Perfect Days');
    expect(notes.last.payload, 'cinema:Renoir Princesa');
    expect(notes.last.title, '4 películas con pases nuevos en Renoir Princesa');
    expect(notes.last.lines, hasLength(4));
    expect(notes.last.until, DateTime(2026, 11, 28, 22));
    // Una o dos películas: un aviso cada una, que abre su ficha.
    expect(planAlerts([_s('Alien'), _s('Ordet')], prefs).map((n) => n.payload), ['alien', 'ordet']);
  });

  test('la mezcla parcial no arrastra pases de días pasados', () {
    final prev = _snap([_s('Vieja', source: 'academia', day: 20), _s('Futura', source: 'academia')]);
    final fresh = Snapshot(generatedAt: _now, sources: [_st('renoir')], sessions: const []);
    expect(mergePartialSnapshot(prev, fresh).sessions.map((s) => s.title), ['Futura']);
  });

  test('sin red no hay cartelera nueva', () {
    final failed = [_st('renoir', ok: false), _st('academia', ok: false)];
    expect(nothingRead(_snap([_s('Alien', stale: true)], sources: failed)), isTrue);
    expect(nothingRead(_snap([_s('Alien')], sources: failed)), isFalse); // lectura a medias
    expect(nothingRead(_snap([])), isFalse);
  });
}
