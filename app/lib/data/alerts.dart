import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../ui/filters/catalog.dart' show metaRequests;
import 'engine.dart';
import 'meta/meta_store.dart';
import 'model.dart';
import 'sources/source.dart';

/// Avisos de pases nuevos (solo Android).
///
/// - Se vigilan **películas** (por `Session.filmKey`), **fuentes** (cada web de un cine,
///   por `Source.id`) y, con Letterboxd conectado, la **watchlist** entera.
/// - Una tarea periódica de WorkManager relee las webs necesarias cada [AlertPrefs.interval]
///   (Android no deja bajar de 15 minutos y, con la batería, puede espaciarla más), compara
///   con la cartelera guardada y avisa de los pases que no estaban.
/// - Lo mismo se comprueba tras cada actualización hecha a mano en la app.
class AlertPrefs {
  AlertPrefs({
    Map<String, String>? films,
    Map<String, Set<String>>? filmSources,
    Set<String>? sources,
    this.interval = defaultInterval,
    this.watchlist = false,
  })  : films = films ?? {},
        filmSources = filmSources ?? {},
        sources = sources ?? {};

  /// filmKey → título visible (para enseñarlo en la lista aunque ya no esté en cartel).
  final Map<String, String> films;

  /// filmKey → ids de las fuentes (cines) en las que interesa esa película. Sin entrada, o
  /// vacía, vale cualquier cine.
  final Map<String, Set<String>> filmSources;

  /// Cines elegidos para [filmKey]; vacío = cualquier cine.
  Set<String> cinemasOf(String filmKey) => filmSources[filmKey] ?? const {};

  /// ¿Interesa la película [filmKey] en la fuente [sourceId]?
  bool filmIn(String filmKey, String sourceId) {
    if (!films.containsKey(filmKey)) return false;
    final only = cinemasOf(filmKey);
    return only.isEmpty || only.contains(sourceId);
  }

  /// Ids de las fuentes vigiladas.
  final Set<String> sources;

  final Duration interval;

  /// Avisar cuando una película de la watchlist de Letterboxd tenga pases.
  final bool watchlist;

  static const defaultInterval = Duration(hours: 1);
  /// Mínimo de 30 min: cada comprobación relee enteras las webs vigiladas (~12 MB y
  /// ~40 s despierto, medido en el móvil) y a 15 min eran ~480 MB al día.
  static const minInterval = Duration(minutes: 30);
  static const intervals = [Duration(minutes: 30), Duration(hours: 1), Duration(hours: 3), Duration(hours: 6)];

  bool get isEmpty => films.isEmpty && sources.isEmpty && !watchlist;

  static const _kFilms = 'alerts.films.v1';
  static const _kSources = 'alerts.sources.v1';
  static const _kFilmSources = 'alerts.filmSources.v1';
  static const _kInterval = 'alerts.interval.min.v1';
  static const _kWatchlist = 'alerts.watchlist.v1';
  static const kLastRun = 'alerts.lastRun.v1';
  static const kLastResult = 'alerts.lastResult.v1';

  static AlertPrefs read(SharedPreferences p) {
    Map<String, String> films = {};
    try {
      final raw = p.getString(_kFilms);
      if (raw != null) films = (jsonDecode(raw) as Map).map((k, v) => MapEntry(k as String, v as String));
    } catch (_) {}
    Map<String, Set<String>> filmSources = {};
    try {
      final raw = p.getString(_kFilmSources);
      if (raw != null) {
        filmSources = (jsonDecode(raw) as Map).map((k, v) => MapEntry(k as String, {for (final id in v as List) id as String}));
      }
    } catch (_) {}
    final min = p.getInt(_kInterval);
    return AlertPrefs(
      films: films,
      filmSources: filmSources,
      sources: {...?p.getStringList(_kSources)},
      // Un valor guardado por debajo del mínimo (los 15 min de versiones anteriores) sube a él.
      interval: min == null ? defaultInterval : Duration(minutes: min < minInterval.inMinutes ? minInterval.inMinutes : min),
      watchlist: p.getBool(_kWatchlist) ?? false,
    );
  }

  Future<void> write(SharedPreferences p) async {
    await p.setString(_kFilms, jsonEncode(films));
    await p.setString(_kFilmSources, jsonEncode({
      for (final e in filmSources.entries)
        if (films.containsKey(e.key) && e.value.isNotEmpty) e.key: e.value.toList()..sort(),
    }));
    await p.setStringList(_kSources, sources.toList()..sort());
    await p.setInt(_kInterval, interval.inMinutes);
    await p.setBool(_kWatchlist, watchlist);
  }

  AlertPrefs copyWith({
    Map<String, String>? films,
    Map<String, Set<String>>? filmSources,
    Set<String>? sources,
    Duration? interval,
    bool? watchlist,
  }) =>
      AlertPrefs(
        films: films ?? this.films,
        filmSources: filmSources ?? this.filmSources,
        sources: sources ?? this.sources,
        interval: interval ?? this.interval,
        watchlist: watchlist ?? this.watchlist,
      );

  /// Fuentes que hay que leer para comprobar los avisos: las vigiladas, las elegidas para
  /// cada película y, si alguna película vale en cualquier cine (o con la watchlist), todas
  /// las activas.
  List<Source> sourcesToRead(Set<String> disabled) {
    final anywhere = watchlist || films.keys.any((k) => cinemasOf(k).isEmpty);
    final picked = {for (final k in films.keys) ...cinemasOf(k)};
    return [
      for (final s in allSources)
        if (!disabled.contains(s.id) && (anywhere || sources.contains(s.id) || picked.contains(s.id))) s,
    ];
  }
}

/// Pases de [fresh] que no estaban en [prev] y que interesan según [prefs]. Sin [prev]
/// (primera lectura) no hay nada «nuevo». Se ignoran los que ya han empezado, los
/// heredados de una lectura anterior y los «solo para académicos». [inWatchlist] dice si
/// una película (por `filmKey`) está en la watchlist de Letterboxd.
///
/// - Cine vigilado: avisa de cada pase nuevo en él.
/// - Película vigilada o de la watchlist: avisa solo cuando **llega** a un cine (de los
///   elegidos para esa película, si se han elegido), es decir,
///   cuando ese cine no tenía ningún pase suyo por delante. Si luego el cine añade más
///   pases, no vuelve a avisar; si se le acaban y más tarde vuelve, sí.
List<Session> newAlertMatches(
  Snapshot? prev,
  Snapshot fresh,
  AlertPrefs prefs, {
  DateTime? now,
  bool Function(String filmKey)? inWatchlist,
}) {
  if (prev == null || prefs.isEmpty) return const [];
  final t = now ?? DateTime.now();
  // Una fuente que falló en la lectura anterior no tenía sus pases: no se avisa de todo
  // lo suyo como si fuera nuevo al volver.
  final failedBefore = {for (final s in prev.sources) if (!s.ok) s.id};
  final readBefore = {for (final s in prev.sources) s.id};
  final seen = {for (final s in prev.sessions) s.key};
  // Película + cine que ya tenían pases por delante: no es una llegada.
  String where(Session s) => '${s.filmKey}|${s.cinema}';
  final playing = {for (final s in prev.sessions) if (s.start.isAfter(t)) where(s)};
  bool filmWanted(Session s) =>
      prefs.filmIn(s.filmKey, s.source) || (prefs.watchlist && inWatchlist != null && inWatchlist(s.filmKey));
  return [
    for (final s in fresh.sessions)
      if (!s.stale &&
          !s.academicsOnly &&
          s.start.isAfter(t) &&
          readBefore.contains(s.source) &&
          !failedBefore.contains(s.source) &&
          !seen.contains(s.key) &&
          (prefs.sources.contains(s.source) || (filmWanted(s) && !playing.contains(where(s)))))
        s,
  ];
}

/// Notificaciones locales: un aviso por película con sus pases nuevos.
abstract final class AlertNotifier {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static const _watchlistChannel = AndroidNotificationDetails(
    'watchlist_sessions',
    'Tu watchlist',
    channelDescription: 'Películas de tu watchlist de Letterboxd que ya tienen pases',
    importance: Importance.high,
    priority: Priority.high,
    icon: 'ic_stat_watchlist',
    color: Color(0xFF00E054),
    subText: 'Watchlist · Letterboxd',
    groupKey: 'watchlist_sessions',
  );

  static const _channel = AndroidNotificationDetails(
    'new_sessions',
    'Pases nuevos',
    channelDescription: 'Pases nuevos de las películas y los cines que vigilas',
    importance: Importance.high,
    priority: Priority.high,
    icon: 'ic_stat_cartelera',
    color: Color(0xFFF5B841),
    groupKey: 'new_sessions',
  );

  /// [onOpen] recibe el filmKey de la notificación pulsada (con la app abierta o en
  /// segundo plano). Devuelve el filmKey con el que se abrió la app, si fue por un aviso.
  static Future<String?> init({ValueChanged<String>? onOpen}) async {
    if (!Platform.isAndroid) return null;
    await _plugin.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('ic_stat_cartelera')),
      onDidReceiveNotificationResponse: onOpen == null
          ? null
          : (r) {
              final p = r.payload;
              if (p != null && p.isNotEmpty) onOpen(p);
            },
    );
    _ready = true;
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) return launch!.notificationResponse?.payload;
    return null;
  }

  /// Pide el permiso de notificaciones (Android 13+). true si está concedido.
  static Future<bool> requestPermission() async {
    if (!Platform.isAndroid) return false;
    if (!_ready) await init();
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    return await android?.requestNotificationsPermission() ?? false;
  }

  /// Un aviso por película. Las de [watchlist] (por `filmKey`) van con el icono y el canal
  /// de la watchlist de Letterboxd, para que se vea de dónde vienen sin abrirlas.
  static Future<void> notify(List<Session> found, {Set<String> watchlist = const {}}) async {
    if (found.isEmpty || !Platform.isAndroid) return;
    if (!_ready) await init();
    final byFilm = <String, List<Session>>{};
    for (final s in found) {
      (byFilm[s.filmKey] ??= []).add(s);
    }
    for (final e in byFilm.entries) {
      final list = e.value..sort((a, b) => a.start.compareTo(b.start));
      final first = list.first;
      final when = _fmt(first.start);
      final more = list.length > 1 ? ' (+${list.length - 1} más)' : '';
      if (watchlist.contains(e.key)) {
        await _plugin.show(
          id: e.key.hashCode & 0x7fffffff,
          title: first.title,
          body: 'Ya hay sesión · ${first.cinema} · $when$more',
          notificationDetails: const NotificationDetails(android: _watchlistChannel),
          payload: e.key,
        );
        continue;
      }
      await _plugin.show(
        id: e.key.hashCode & 0x7fffffff,
        title: list.length == 1 ? 'Pase nuevo: ${first.title}' : '${list.length} pases nuevos: ${first.title}',
        body: '${first.cinema} · $when$more',
        notificationDetails: const NotificationDetails(android: _channel),
        payload: e.key,
      );
    }
  }

  static const _days = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];
  static String _fmt(DateTime d) =>
      '${_days[d.weekday - 1]} ${d.day}/${d.month}, ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

/// La tarea periódica de WorkManager.
abstract final class AlertScheduler {
  static const _unique = 'cartelera.alerts';
  static const _task = 'check-new-sessions';
  static bool _initialized = false;

  static Future<void> _init() async {
    if (_initialized) return;
    await Workmanager().initialize(alertsCallbackDispatcher);
    _initialized = true;
  }

  /// Programa (o reprograma con la nueva frecuencia) la comprobación, o la quita si no
  /// se vigila nada.
  static Future<void> sync(AlertPrefs prefs) async {
    if (!Platform.isAndroid) return;
    await _init();
    if (prefs.isEmpty) {
      await Workmanager().cancelByUniqueName(_unique);
      return;
    }
    await Workmanager().registerPeriodicTask(
      _unique,
      _task,
      frequency: prefs.interval,
      initialDelay: const Duration(minutes: 2),
      // Con la batería baja se espera: un pase nuevo puede aguardar a la siguiente carga.
      constraints: Constraints(networkType: NetworkType.connected, requiresBatteryNotLow: true),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
    );
  }
}

/// Punto de entrada del isolate de segundo plano.
@pragma('vm:entry-point')
void alertsCallbackDispatcher() {
  Workmanager().executeTask((task, _) async {
    WidgetsFlutterBinding.ensureInitialized();
    try {
      final result = await runAlertCheck();
      final p = await SharedPreferences.getInstance();
      await p.setString(AlertPrefs.kLastRun, DateTime.now().toIso8601String());
      await p.setString(AlertPrefs.kLastResult, result);
      return true;
    } catch (e) {
      try {
        final p = await SharedPreferences.getInstance();
        await p.setString(AlertPrefs.kLastRun, DateTime.now().toIso8601String());
        await p.setString(AlertPrefs.kLastResult, 'Error: $e');
      } catch (_) {}
      return false; // WorkManager lo reintentará
    }
  });
}

/// Fichero de la cartelera guardada (el mismo que usa [CarteleraRepository]).
Future<File> snapshotFile() async {
  final dir = await getApplicationSupportDirectory();
  return File('${dir.path}/cartelera.json');
}

/// Una comprobación completa en segundo plano: lee lo necesario, avisa de lo nuevo y
/// guarda la cartelera mezclada para que la app abra ya al día. Devuelve un resumen.
Future<String> runAlertCheck() async {
  final p = await SharedPreferences.getInstance();
  await p.reload();
  final prefs = AlertPrefs.read(p);
  if (prefs.isEmpty) return 'Nada que vigilar';
  final disabled = {...?p.getStringList('sources.disabled.v1')};
  final list = prefs.sourcesToRead(disabled);
  if (list.isEmpty) return 'Ninguna fuente activa que leer';

  final f = await snapshotFile();
  final prev = await f.exists()
      ? Snapshot.fromJson(jsonDecode(await f.readAsString()) as Map<String, dynamic>)
      : null;
  final fresh = await refreshAll(previous: prev, sources: list, onProgress: (_) {});
  final watchlist = prefs.watchlist ? await _watchlistOf(prev, fresh) : null;
  final found = newAlertMatches(prev, fresh, prefs, inWatchlist: watchlist?.contains);
  final merged = prev == null ? fresh : mergePartialSnapshot(prev, fresh);
  await f.writeAsString(jsonEncode(merged.toJson()));
  await AlertNotifier.notify(found, watchlist: {...?watchlist});
  final ok = fresh.sources.where((s) => s.ok).length;
  return '${found.length} ${found.length == 1 ? 'pase nuevo' : 'pases nuevos'} · $ok de ${list.length} webs leídas';
}

/// Películas (por `filmKey`) de [fresh] que están en la watchlist de Letterboxd. Las que
/// acaban de llegar a la cartelera aún no tienen ficha: se buscan ahora en TMDB (y su slug
/// en Letterboxd) para poder cruzarlas, con un tope para no alargar la tarea.
Future<Set<String>> _watchlistOf(Snapshot? prev, Snapshot fresh) async {
  final meta = MetaStore();
  await meta.load();
  if (!meta.letterboxd.connected) return const {};
  final known = {for (final s in prev?.sessions ?? const <Session>[]) s.filmKey};
  final t = DateTime.now();
  final arrived = [
    for (final s in fresh.sessions)
      if (!known.contains(s.filmKey) && s.start.isAfter(t) && meta.of(s.filmKey) == null) s,
  ];
  if (arrived.isNotEmpty) {
    await meta.enrich(metaRequests(arrived).take(30).toList());
    await meta.flush();
  }
  return {for (final s in fresh.sessions) if (meta.inWatchlist(s.filmKey)) s.filmKey};
}

/// Lectura parcial sobre la cartelera anterior: lo de las fuentes recién leídas sustituye
/// a lo suyo de antes; el resto se queda como estaba. Si se han leído todas las fuentes
/// que había, la fecha pasa a ser la de esta lectura.
Snapshot mergePartialSnapshot(Snapshot prev, Snapshot fresh) {
  final ids = {for (final f in fresh.sources) f.id};
  final sessions = [
    for (final s in prev.sessions)
      if (!ids.contains(s.source)) s,
    ...fresh.sessions,
  ]..sort((a, b) {
      final c = a.start.compareTo(b.start);
      return c != 0 ? c : a.cinema.compareTo(b.cinema);
    });
  final order = {for (var i = 0; i < allSources.length; i++) allSources[i].id: i};
  final statuses = [
    for (final s in prev.sources)
      if (!ids.contains(s.id)) s,
    ...fresh.sources,
  ]..sort((a, b) => (order[a.id] ?? 99).compareTo(order[b.id] ?? 99));
  final all = prev.sources.every((s) => ids.contains(s.id));
  return Snapshot(generatedAt: all ? fresh.generatedAt : prev.generatedAt, sources: statuses, sessions: sessions);
}
