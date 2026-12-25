import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'model.dart';
import 'safe_file.dart';

/// Lo que los avisos ya saben, más allá de la última cartelera guardada.
///
/// Comparar solo con la lectura anterior daba avisos repetidos: hay cines que únicamente
/// publican los pases de hoy, así que cada mañana sus películas parecían recién llegadas, y
/// si una web fallaba a medias, lo que volvía a salir parecía nuevo. Aquí se apunta cada pase
/// visto (hasta que empieza) y cuándo se vio por última vez cada película en cada cine.
class AlertMemory {
  AlertMemory({Map<String, DateTime>? slots, Map<String, DateTime>? runs, Set<String>? sources})
      : _slots = slots ?? {},
        _runs = runs ?? {},
        _sources = sources ?? {};

  /// Pases ya vistos ([Session.slot]) y su hora.
  final Map<String, DateTime> _slots;

  /// Película + cine y el último día en que tuvo un pase ahí.
  final Map<String, DateTime> _runs;

  /// Fuentes que se han leído bien alguna vez.
  final Set<String> _sources;

  /// Una película que lleva más de esto sin pases en un cine «vuelve a llegar».
  static const runGap = Duration(days: 7);

  static String runOf(Session s) => '${s.filmKey}|${s.cinema}';

  bool sawSlot(Session s) => _slots.containsKey(s.slot);
  bool knowsSource(String id) => _sources.contains(id);

  /// ¿Estaba ya esta película en este cine (hoy o en los últimos días)?
  bool wasPlaying(Session s, DateTime now) {
    final last = _runs[runOf(s)];
    return last != null && now.difference(last) <= runGap;
  }

  /// Apunta lo que trae una lectura y olvida lo que ya no hace falta.
  void learn(Snapshot snap, DateTime now) {
    for (final f in snap.sources) {
      if (f.ok) _sources.add(f.id);
    }
    for (final s in snap.sessions) {
      if (!s.start.isAfter(now)) continue;
      _slots[s.slot] = s.start;
      _runs[runOf(s)] = now;
    }
    _slots.removeWhere((_, start) => start.isBefore(now));
    _runs.removeWhere((_, last) => now.difference(last) > runGap);
  }

  Map<String, dynamic> toJson() => {
        'v': 1,
        'slots': {for (final e in _slots.entries) e.key: e.value.toIso8601String()},
        'runs': {for (final e in _runs.entries) e.key: e.value.toIso8601String()},
        'sources': _sources.toList(),
      };

  factory AlertMemory.fromJson(Map<String, dynamic> j) {
    Map<String, DateTime> dates(Object? m) =>
        {for (final e in (m as Map? ?? const {}).entries) e.key as String: DateTime.parse(e.value as String)};
    return AlertMemory(slots: dates(j['slots']), runs: dates(j['runs']), sources: {...(j['sources'] as List? ?? const []).cast<String>()});
  }

  static Future<File> _file() async => File('${(await getApplicationSupportDirectory()).path}/avisos.json');

  /// Lo guardado; vacío si no hay nada o está dañado.
  static Future<AlertMemory> load() async {
    try {
      final f = await _file();
      if (await f.exists()) return AlertMemory.fromJson(jsonDecode(await f.readAsString()) as Map<String, dynamic>);
    } catch (_) {}
    return AlertMemory();
  }

  Future<void> save() async {
    try {
      await writeSafely(await _file(), jsonEncode(toJson()));
    } catch (_) {}
  }
}
