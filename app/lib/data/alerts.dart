import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../ui/filters/catalog.dart' show metaRequests;
import 'alert_memory.dart';
import 'engine.dart';
import 'meta/meta_store.dart';
import 'model.dart';
import 'safe_file.dart';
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

/// Pases de [fresh] que no estaban en [prev] (ni en [memory]) y que interesan según [prefs].
/// Sin [prev] (primera lectura) no hay nada «nuevo». Se ignoran los que ya han empezado, los
/// heredados de una lectura anterior y los «solo para académicos». [inWatchlist] dice si
/// una película (por `filmKey`) está en la watchlist de Letterboxd.
///
/// - Cine vigilado: avisa de cada pase nuevo en él.
/// - Película vigilada o de la watchlist: avisa solo cuando **llega** a un cine (de los
///   elegidos para esa película, si se han elegido), es decir,
///   cuando ese cine no tenía ningún pase suyo por delante ni lo ha tenido en los últimos
///   días ([AlertMemory.runGap]). Si luego el cine añade más pases, no vuelve a avisar; si se
///   le acaban y más tarde vuelve, sí.
///
/// Un cambio de sala no es un pase nuevo ([Session.slot]).
List<Session> newAlertMatches(
  Snapshot? prev,
  Snapshot fresh,
  AlertPrefs prefs, {
  AlertMemory? memory,
  DateTime? now,
  bool Function(String filmKey)? inWatchlist,
}) {
  if (prev == null || prefs.isEmpty) return const [];
  final t = now ?? DateTime.now();
  // De una fuente que nunca se ha leído bien no hay con qué comparar: no se avisa de todo lo
  // suyo como si fuera nuevo. Si falló la vez anterior pero se conservan sus pases de antes
  // (o se recuerdan), sí se compara: lo que llegó mientras fallaba también cuenta.
  final kept = {for (final s in prev.sessions) s.source};
  final known = {
    for (final s in prev.sources)
      if (s.ok || kept.contains(s.id) || (memory?.knowsSource(s.id) ?? false)) s.id,
  };
  final seen = {for (final s in prev.sessions) s.slot};
  // Película + cine que ya tenían pases por delante: no es una llegada.
  final playing = {for (final s in prev.sessions) if (s.start.isAfter(t)) AlertMemory.runOf(s)};
  bool filmWanted(Session s) =>
      prefs.filmIn(s.filmKey, s.source) || (prefs.watchlist && inWatchlist != null && inWatchlist(s.filmKey));
  bool arrives(Session s) => !playing.contains(AlertMemory.runOf(s)) && !(memory?.wasPlaying(s, t) ?? false);
  return [
    for (final s in fresh.sessions)
      if (!s.stale &&
          !s.academicsOnly &&
          s.start.isAfter(t) &&
          known.contains(s.source) &&
          !seen.contains(s.slot) &&
          !(memory?.sawSlot(s) ?? false) &&
          (prefs.sources.contains(s.source) || (filmWanted(s) && arrives(s))))
        s,
  ];
}

/// Compara, apunta lo visto en la memoria de avisos y avisa. Lo usan la actualización a mano
/// y la comprobación en segundo plano, así que lo que ya ha contado una no lo repite la otra.
Future<List<Session>> checkAlerts(
  Snapshot? prev,
  Snapshot fresh,
  AlertPrefs prefs, {
  bool Function(String filmKey)? inWatchlist,
}) async {
  final now = DateTime.now();
  final memory = await AlertMemory.load();
  final found = newAlertMatches(prev, fresh, prefs, memory: memory, now: now, inWatchlist: inWatchlist);
  if (prev != null) memory.learn(prev, now);
  memory.learn(fresh, now);
  // Antes de avisar: si Android corta aquí, mejor perder un aviso que repetirlo en cada intento.
  await memory.save();
  await AlertNotifier.notify(planAlerts(found, prefs, inWatchlist: inWatchlist));
  return found;
}

/// Una notificación ya redactada.
class AlertNote {
  const AlertNote({
    required this.payload,
    required this.title,
    required this.body,
    this.lines = const [],
    this.watchlist = false,
    required this.until,
  });

  /// `filmKey` de la película, o [cinemaPayload] + nombre del cine en un resumen.
  final String payload;
  final String title;
  final String body;

  /// Lo que se ve al desplegarla.
  final List<String> lines;

  /// Va por el canal de la watchlist, con su icono.
  final bool watchlist;

  /// Cuando empieza el último pase del que habla: desde entonces ya no sirve y se quita sola.
  final DateTime until;

  static const cinemaPayload = 'cinema:';
}

/// Reparte los pases nuevos en notificaciones:
///
/// - Una por cada película vigilada o de la watchlist.
/// - De los cines vigilados, una por película si son una o dos; si el cine ha publicado de
///   golpe la semana entera, un solo resumen con la lista (antes llegaban decenas seguidas).
List<AlertNote> planAlerts(List<Session> found, AlertPrefs prefs, {bool Function(String filmKey)? inWatchlist}) {
  final byFilm = <String, List<Session>>{};
  final byCinema = <String, List<Session>>{};
  final fromWatchlist = <String>{};
  for (final s in [...found]..sort((a, b) => a.start.compareTo(b.start))) {
    final wl = prefs.watchlist && (inWatchlist?.call(s.filmKey) ?? false);
    if (wl) fromWatchlist.add(s.filmKey);
    if (wl || prefs.filmIn(s.filmKey, s.source)) {
      (byFilm[s.filmKey] ??= []).add(s);
    } else {
      (byCinema[s.cinema] ??= []).add(s);
    }
  }
  final notes = <AlertNote>[];
  final digests = <AlertNote>[];
  for (final e in byCinema.entries) {
    final titles = <String, List<Session>>{};
    for (final s in e.value) {
      (titles[s.filmKey] ??= []).add(s);
    }
    if (titles.length <= 2) {
      for (final t in titles.entries) {
        (byFilm[t.key] ??= []).addAll(t.value);
      }
      continue;
    }
    final names = [for (final l in titles.values) l.first.title];
    digests.add(AlertNote(
      payload: '${AlertNote.cinemaPayload}${e.key}',
      title: '${titles.length} películas con pases nuevos en ${e.key}',
      body: names.join(', '),
      lines: [
        for (final l in titles.values.take(6)) '${l.first.title} · ${_fmt(l.first.start)}',
        if (titles.length > 6) 'y ${titles.length - 6} más',
      ],
      until: e.value.last.start,
    ));
  }
  for (final e in byFilm.entries) {
    final list = e.value..sort((a, b) => a.start.compareTo(b.start));
    final first = list.first;
    final more = list.length > 1 ? ' (+${list.length - 1} más)' : '';
    final cinemas = {for (final s in list) s.cinema};
    final wl = fromWatchlist.contains(e.key);
    notes.add(AlertNote(
      payload: e.key,
      title: wl
          ? first.title
          : list.length == 1
              ? 'Pase nuevo: ${first.title}'
              : '${list.length} pases nuevos: ${first.title}',
      body: '${wl ? 'Ya hay sesión · ' : ''}${first.cinema} · ${_fmt(first.start)}$more',
      lines: [
        if (list.length > 1)
          for (final c in cinemas.take(6)) '$c · ${_fmt(list.firstWhere((s) => s.cinema == c).start)}',
        if (cinemas.length > 6) 'y ${cinemas.length - 6} cines más',
      ],
      watchlist: wl,
      until: list.last.start,
    ));
  }
  return [...notes, ...digests];
}

const _weekdays = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];
String _fmt(DateTime d) =>
    '${_weekdays[d.weekday - 1]} ${d.day}/${d.month}, ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// Notificaciones locales de los pases nuevos.
abstract final class AlertNotifier {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static AndroidNotificationDetails _details(
    bool watchlist, {
    bool silent = false,
    bool summary = false,
    StyleInformation? style,
    DateTime? until,
  }) {
    final left = until?.difference(DateTime.now()).inMilliseconds;
    return AndroidNotificationDetails(
      watchlist ? 'watchlist_sessions' : 'new_sessions',
      watchlist ? 'Tu watchlist' : 'Pases nuevos',
      channelDescription: watchlist
          ? 'Películas de tu watchlist de Letterboxd que ya tienen pases'
          : 'Pases nuevos de las películas y los cines que vigilas',
      importance: Importance.high,
      priority: Priority.high,
      icon: watchlist ? 'ic_stat_watchlist' : 'ic_stat_cartelera',
      color: watchlist ? const Color(0xFF00E054) : const Color(0xFFF5B841),
      subText: watchlist ? 'Watchlist · Letterboxd' : null,
      groupKey: watchlist ? 'watchlist_sessions' : 'new_sessions',
      setAsGroupSummary: summary,
      silent: silent,
      styleInformation: style,
      timeoutAfter: left != null && left > 0 ? left : null,
    );
  }

  /// [onOpen] recibe el payload de la notificación pulsada (con la app abierta o en
  /// segundo plano). Devuelve el payload con el que se abrió la app, si fue por un aviso.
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

  static AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  /// Pide el permiso de notificaciones (Android 13+). true si está concedido.
  static Future<bool> requestPermission() async {
    if (!Platform.isAndroid) return false;
    if (!_ready) await init();
    return await _android?.requestNotificationsPermission() ?? false;
  }

  /// ¿Deja Android que la app enseñe notificaciones? (Se pueden quitar en sus ajustes.)
  static Future<bool> enabled() async {
    if (!Platform.isAndroid) return true;
    try {
      return await _android?.areNotificationsEnabled() ?? true;
    } catch (_) {
      return true;
    }
  }

  /// Enseña [notes]. Solo suena la primera: las demás de la misma tanda llegan calladas y
  /// agrupadas debajo.
  static Future<void> notify(List<AlertNote> notes) async {
    if (notes.isEmpty || !Platform.isAndroid) return;
    if (!_ready) await init();
    var first = true;
    for (final n in notes) {
      try {
        await _plugin.show(
          id: n.payload.hashCode & 0x7fffffff,
          title: n.title,
          body: n.body,
          notificationDetails: NotificationDetails(
            android: _details(
              n.watchlist,
              silent: !first,
              until: n.until,
              style: n.lines.isEmpty ? BigTextStyleInformation(n.body) : InboxStyleInformation(n.lines, contentTitle: n.title),
            ),
          ),
          payload: n.payload,
        );
        first = false;
      } catch (_) {
        // Una notificación que Android rechaza no se lleva por delante a las demás.
      }
    }
    for (final wl in const [false, true]) {
      final group = [for (final n in notes) if (n.watchlist == wl) n];
      if (group.length < 2) continue;
      try {
        await _plugin.show(
          id: wl ? 2 : 1,
          title: wl ? 'Tu watchlist' : 'Pases nuevos',
          body: '${group.length} avisos',
          notificationDetails: NotificationDetails(
            android: _details(
              wl,
              summary: true,
              silent: true,
              until: group.map((n) => n.until).reduce((a, b) => a.isAfter(b) ? a : b),
              style: InboxStyleInformation([for (final n in group.take(6)) n.title]),
            ),
          ),
        );
      } catch (_) {}
    }
  }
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
    safeWriter = 'fondo';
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

/// Marca de que la app está leyendo las webs con la pantalla abierta: mientras dura, la
/// comprobación en segundo plano no hace lo mismo a la vez (el doble de peticiones a los
/// cines, y las dos guardando la cartelera). Caduca sola por si la app se cierra a mitad.
abstract final class ReadingMark {
  static const _expires = Duration(minutes: 6);
  static Future<File> _file() async => File('${(await getApplicationSupportDirectory()).path}/leyendo');

  static Future<void> set() async {
    try {
      await (await _file()).writeAsString(DateTime.now().toIso8601String());
    } catch (_) {}
  }

  static Future<void> clear() async {
    try {
      await (await _file()).delete();
    } catch (_) {}
  }

  static Future<bool> active() async {
    try {
      final at = DateTime.parse(await (await _file()).readAsString());
      final age = DateTime.now().difference(at);
      return !age.isNegative && age < _expires;
    } catch (_) {
      return false;
    }
  }
}

Future<Snapshot?> _readSaved() async {
  try {
    final f = await snapshotFile();
    if (!await f.exists()) return null;
    return Snapshot.fromJson(jsonDecode(await f.readAsString()) as Map<String, dynamic>);
  } catch (_) {
    return null; // dañado: como si fuera la primera lectura
  }
}

/// Una comprobación completa en segundo plano: lee lo necesario, avisa de lo nuevo y
/// guarda la cartelera mezclada para que la app abra ya al día. Devuelve un resumen.
///
/// Android corta la tarea a los 10 minutos: la lectura tiene un tope menor, para que siempre
/// dé tiempo a comparar, guardar y avisar con lo que haya llegado.
Future<String> runAlertCheck() async {
  final p = await SharedPreferences.getInstance();
  await p.reload();
  final prefs = AlertPrefs.read(p);
  if (prefs.isEmpty) return 'Nada que vigilar';
  final disabled = {...?p.getStringList('sources.disabled.v1')};
  final list = prefs.sourcesToRead(disabled);
  if (list.isEmpty) return 'Ninguna fuente activa que leer';
  if (await ReadingMark.active()) return 'La app ya se estaba actualizando';

  final fresh = await refreshAll(
    previous: await _readSaved(),
    sources: list,
    onProgress: (_) {},
    budget: const Duration(minutes: 6),
    posterBudget: const Duration(seconds: 45),
  );
  final ok = fresh.sources.where((s) => s.ok).length;
  if (nothingRead(fresh)) return 'Ninguna web ha respondido: se volverá a intentar';

  // La cartelera guardada se vuelve a leer justo ahora: en estos minutos la app ha podido
  // actualizarla por su lado, y con la de antes se perdería.
  final prev = await _readSaved();
  Set<String>? watchlist;
  if (prefs.watchlist) {
    try {
      watchlist = await _watchlistOf(prev, fresh).timeout(const Duration(seconds: 75));
    } catch (_) {
      // Sin poder cruzar la watchlist, el resto de avisos sale igual.
    }
  }
  final merged = prev == null ? fresh : mergePartialSnapshot(prev, fresh);
  await writeSafely(await snapshotFile(), jsonEncode(merged.toJson()));
  final found = await checkAlerts(prev, fresh, prefs, inWatchlist: watchlist?.contains);
  return '${found.length} ${found.length == 1 ? 'pase nuevo' : 'pases nuevos'} · $ok de ${list.length} webs leídas';
}

/// Películas (por `filmKey`) de [fresh] que están en la watchlist de Letterboxd. Las que
/// acaban de llegar a la cartelera aún no tienen ficha: se buscan ahora en TMDB (y su slug
/// en Letterboxd) para poder cruzarlas, con un tope para no alargar la tarea.
Future<Set<String>> _watchlistOf(Snapshot? prev, Snapshot fresh) async {
  final meta = MetaStore();
  await meta.load();
  if (!meta.letterboxd.connected) return const {};
  // Al día con lo que se haya añadido a la watchlist sin abrir la app (cada 12 h como mucho).
  // El puente con la app de Letterboxd solo responde con la pantalla abierta: con él, se usa
  // lo último leído.
  if (!meta.letterboxd.viaApp) await meta.syncLetterboxd();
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
  // Los pases de hace más de un día no se arrastran de una lectura a otra.
  final old = fresh.generatedAt.subtract(const Duration(days: 1));
  final sessions = [
    for (final s in prev.sessions)
      if (!ids.contains(s.source) && s.start.isAfter(old)) s,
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

/// Ninguna web ha contestado: no es una cartelera nueva, es que no hay red.
bool nothingRead(Snapshot s) => s.sources.isNotEmpty && s.sources.every((f) => !f.ok) && s.sessions.every((x) => x.stale);
