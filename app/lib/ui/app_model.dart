import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/alerts.dart';
import '../data/engine.dart' show allSources;
import '../data/meta/film_meta.dart' show LetterboxdState;
import '../data/meta/meta_store.dart';
import '../data/model.dart';
import '../data/repository.dart';
import '../data/sources/source.dart';
import '../data/ticket_reminder.dart';
import '../data/tickets.dart';
import 'filters/catalog.dart';
import 'filters/filter_state.dart';

export 'filters/catalog.dart' show Film;

/// Estado de la interfaz: une el repositorio con los filtros y guarda ya
/// calculado lo que pintan las pantallas (pases visibles, películas, días).
class AppModel extends ChangeNotifier {
  AppModel(this.repo, {MetaStore? meta, TicketStore? tickets})
      : meta = meta ?? MetaStore(),
        tickets = tickets ?? TicketStore();

  /// Entradas compradas, guardadas en el móvil.
  final TicketStore tickets;

  /// Fichas de TMDB, notas y watchlist de Letterboxd (opcionales).
  final MetaStore meta;

  static const _kFilters = 'ui.filters.v1';
  static const _kTab = 'ui.tab';
  static const _kFavorites = 'favorites.v1';
  static const _kMissing = 'films.missing.v1';
  static const _kDisabledSources = 'sources.disabled.v1';
  static const _kWatchlistSeen = 'watchlist.seen.v1';
  static const _kTicketCalendar = 'tickets.calendar.v1';

  /// Pestañas: 0 Películas · 1 Agenda · 2 Favoritas.
  static const tabCount = 3;

  final CarteleraRepository repo;

  FilterState _filters = const FilterState();
  FilterState get filters => _filters;

  int _tab = 0;
  int get tab => _tab;

  bool ready = false;

  /// Pases aún por empezar, sin filtrar.
  List<Session> upcoming = const [];

  /// Pases que cumplen los filtros, por hora.
  List<Session> visible = const [];
  List<Film> films = const [];
  List<DayGroup> days = const [];

  /// Cines con algún pase por delante.
  List<String> cinemas = const [];
  List<ActiveFilter> active = const [];

  /// Pases que vienen de una lectura anterior porque su fuente ha fallado.
  int staleCount = 0;

  /// Películas guardadas (por `filmKey`). Solo se guardan las claves: cuando una
  /// película deja de salir en la cartelera (ver [missingGrace]), su clave se borra
  /// y, si no queda ninguna, también la entrada de preferencias.
  Set<String> favorites = {};

  /// Las favoritas con pases por delante (sin aplicar filtros), por próximo pase.
  List<Film> favoriteFilms = const [];

  bool isFavorite(String filmKey) => favorites.contains(filmKey);

  void toggleFavorite(String filmKey) => setFavorite(filmKey, !isFavorite(filmKey));

  /// Deja la película guardada o sin guardar, esté como esté (para «Deshacer»).
  void setFavorite(String filmKey, bool on) {
    if (on == isFavorite(filmKey)) return;
    favorites = {...favorites};
    on ? favorites.add(filmKey) : favorites.remove(filmKey);
    _saveFavorites();
    _recompute();
  }

  void _saveFavorites() {
    if (favorites.isEmpty) {
      _prefs?.remove(_kFavorites); // sin residuos
    } else {
      _prefs?.setStringList(_kFavorites, favorites.toList()..sort());
    }
  }

  /// Fuentes que el usuario ha desactivado (por `Source.id`): no se leen al actualizar y
  /// sus pases no se enseñan.
  Set<String> disabledSources = {};

  bool isSourceEnabled(String id) => !disabledSources.contains(id);

  List<Source> get enabledSources => [for (final s in allSources) if (!disabledSources.contains(s.id)) s];

  /// Fuentes activadas mientras había otra actualización en marcha: se leen al acabar.
  final Set<String> _pendingEnable = {};

  /// Actualiza todas las fuentes activadas.
  Future<void> refresh() => repo.refresh(sources: enabledSources);

  /// Vuelve a leer solo una fuente (la que ha fallado, por ejemplo) y la mezcla con el resto.
  Future<void> refreshSource(String id) async {
    final src = [for (final s in allSources) if (s.id == id) s];
    if (src.isEmpty || !isSourceEnabled(id)) return;
    await repo.refresh(sources: src, partial: true);
  }

  /// Activa o desactiva una fuente. Al desactivarla, sus pases desaparecen ya; al activarla,
  /// se lee solo esa web y se añade a lo que había. No deja desactivar la última.
  void setSourceEnabled(String id, bool enabled) {
    if (enabled == isSourceEnabled(id)) return;
    if (!enabled && enabledSources.length <= 1) return;
    disabledSources = {...disabledSources};
    if (enabled) {
      disabledSources.remove(id);
    } else {
      disabledSources.add(id);
      _pendingEnable.remove(id);
    }
    if (disabledSources.isEmpty) {
      _prefs?.remove(_kDisabledSources);
    } else {
      _prefs?.setStringList(_kDisabledSources, disabledSources.toList()..sort());
    }
    _recompute();
    if (enabled) {
      _pendingEnable.add(id);
      _readPendingSources();
    } else {
      unawaited(repo.dropSources({id}));
    }
  }

  void _readPendingSources() {
    if (repo.refreshing || _pendingEnable.isEmpty) return;
    final list = [for (final s in allSources) if (_pendingEnable.contains(s.id)) s];
    _pendingEnable.clear();
    if (list.isNotEmpty) unawaited(repo.refresh(sources: list, partial: true));
  }

  // ── Avisos de pases nuevos (solo Android) ──────────────────────────────────────────

  /// Los avisos dependen de WorkManager y de las notificaciones de Android.
  void _onTickets() {
    _syncReminders();
    notifyListeners();
  }

  /// Al guardar una entrada, abrir el calendario con el pase (interruptor de «Revisa la
  /// entrada»; se recuerda la última elección).
  bool ticketCalendar = false;

  void setTicketCalendar(bool on) {
    ticketCalendar = on;
    _prefs?.setBool(_kTicketCalendar, on);
  }

  void _syncReminders() {
    _activeTickets = _countActiveTickets();
    unawaited(TicketReminders.sync(tickets.all, now));
  }

  /// Entradas cuyo pase aún no ha acabado. Cuando una acaba (lo mira el reloj de cada
  /// minuto), se vuelven a mandar los avisos a Android, que quita el fijo.
  int _activeTickets = 0;
  int _countActiveTickets() {
    final n = now;
    return tickets.all.where((t) => !t.isPast(n)).length;
  }

  /// Apunta en cada entrada próxima lo que dura su película: la duración del pase en la
  /// cartelera o, si no, la de TMDB. Así sabe cuándo acaba aunque el pase desaparezca.
  void _fillTicketRuntimes(List<Session> sessions) {
    final found = <String, int>{};
    final n = now;
    for (final t in tickets.all) {
      if (t.isPast(n)) continue;
      int? m;
      for (final s in sessions) {
        if (t.matches(s) && s.durationMin != null) m = s.durationMin;
      }
      if (m == null && t.runtime != null) continue;
      m ??= meta.of(t.filmKey)?.runtime;
      if (m == null && t.tmdbId != null) {
        final key = meta.filmKeyOfTmdb(t.tmdbId!);
        if (key != null) m = meta.of(key)?.runtime;
      }
      if (m != null && m != t.runtime) found[t.id] = m;
    }
    if (found.isNotEmpty) unawaited(tickets.setRuntimes(found));
  }

  /// Pide el permiso de notificaciones para el aviso de una entrada (Android 13+).
  Future<void> askTicketReminders() async {
    if (alertsSupported) await AlertNotifier.requestPermission();
  }

  static final bool alertsSupported = !kIsWeb && Platform.isAndroid;

  AlertPrefs alerts = AlertPrefs();

  bool isFilmWatched(String filmKey) => alerts.films.containsKey(filmKey);
  bool isSourceWatched(String id) => alerts.sources.contains(id);

  /// Activa o quita el aviso de una película. Al activar el primero pide el permiso de
  /// notificaciones; devuelve false si se ha denegado (el aviso se guarda igualmente).
  Future<bool> toggleFilmAlert(String filmKey, String title) async {
    final films = {...alerts.films};
    final adding = !films.containsKey(filmKey);
    if (adding) {
      films[filmKey] = title;
    } else {
      films.remove(filmKey);
    }
    final filmSources = {...alerts.filmSources}..remove(filmKey);
    return _setAlerts(alerts.copyWith(films: films, filmSources: filmSources), asking: adding);
  }

  /// Cines en los que avisa una película vigilada (vacío = cualquier cine).
  Future<void> setFilmAlertSources(String filmKey, Set<String> ids) {
    final filmSources = {...alerts.filmSources};
    if (ids.isEmpty) {
      filmSources.remove(filmKey);
    } else {
      filmSources[filmKey] = {...ids};
    }
    return _setAlerts(alerts.copyWith(filmSources: filmSources));
  }

  Future<bool> toggleSourceAlert(String id) async {
    final sources = {...alerts.sources};
    final adding = sources.add(id);
    if (!adding) sources.remove(id);
    return _setAlerts(alerts.copyWith(sources: sources), asking: adding);
  }

  /// Vuelve a dejar los avisos como estaban (para «Deshacer»), con los cines elegidos.
  Future<void> restoreAlerts(AlertPrefs before) => _setAlerts(before);

  /// ¿Deja Android que la app enseñe notificaciones? Con los avisos puestos y las
  /// notificaciones quitadas en los ajustes del móvil no llega nada, y hay que decirlo.
  bool notificationsAllowed = true;

  Future<void> checkNotifications() async {
    if (!alertsSupported) return;
    final on = await AlertNotifier.enabled();
    if (on == notificationsAllowed) return;
    notificationsAllowed = on;
    notifyListeners();
  }

  Future<void> setAlertInterval(Duration d) => _setAlerts(alerts.copyWith(interval: d));

  /// Avisos de las películas de la watchlist de Letterboxd que lleguen a la cartelera.
  Future<bool> setWatchlistAlert(bool on) => _setAlerts(alerts.copyWith(watchlist: on), asking: on);

  // ── «Watchlist · ya hay sesión» ────────────────────────────────────────────────────

  /// Películas de la watchlist ya vistas en el aviso de la cartelera (o descartadas). Una
  /// clave se borra cuando la película deja de aparecer en una lectura nueva: si vuelve,
  /// vuelve a avisar.
  Set<String> watchlistSeen = {};

  /// Películas de la watchlist con pases por delante que aún no se han enseñado en el aviso,
  /// por próximo pase.
  List<Film> watchlistNew = const [];

  /// Abre una película desde el aviso: deja de salir en él.
  void markWatchlistSeen(String filmKey) {
    if (!watchlistSeen.add(filmKey)) return;
    _saveWatchlistSeen();
    _recompute();
  }

  /// «No ahora»: el aviso no vuelve hasta que llegue otra película de la watchlist.
  void dismissWatchlistNew() {
    watchlistSeen = {...watchlistSeen, for (final f in watchlistNew) f.key};
    _saveWatchlistSeen();
    _recompute();
  }

  void _saveWatchlistSeen() {
    if (watchlistSeen.isEmpty) {
      _prefs?.remove(_kWatchlistSeen);
    } else {
      _prefs?.setStringList(_kWatchlistSeen, watchlistSeen.toList()..sort());
    }
  }

  Future<bool> _setAlerts(AlertPrefs a, {bool asking = false}) async {
    alerts = a;
    repo.alerts = a;
    notifyListeners();
    final p = _prefs;
    if (p != null) await a.write(p);
    if (!alertsSupported) return true;
    final granted = asking ? await AlertNotifier.requestPermission() : true;
    if (asking) unawaited(checkNotifications());
    await AlertScheduler.sync(a);
    return granted;
  }

  /// Última comprobación en segundo plano: cuándo y qué encontró.
  Future<({DateTime? at, String? result})> lastAlertRun() async {
    final p = _prefs;
    if (p == null) return (at: null, result: null);
    await p.reload();
    return (at: DateTime.tryParse(p.getString(AlertPrefs.kLastRun) ?? ''), result: p.getString(AlertPrefs.kLastResult));
  }

  AppLifecycleListener? _lifecycle;

  SharedPreferences? _prefs;
  Timer? _minute;
  Timer? _saveDebounce;
  Snapshot? _lastSnapshot;
  bool _wasRefreshing = false;

  DateTime get now => DateTime.now();

  Future<void> init() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      _filters = FilterState.decode(_prefs!.getString(_kFilters));
      _tab = (_prefs!.getInt(_kTab) ?? 0).clamp(0, tabCount - 1);
      favorites = {...?_prefs!.getStringList(_kFavorites)};
      watchlistSeen = {...?_prefs!.getStringList(_kWatchlistSeen)};
      _missing = {
        for (final m in _prefs!.getStringList(_kMissing) ?? const <String>[])
          if (m.contains(' ')) m.substring(m.indexOf(' ') + 1): DateTime.tryParse(m.substring(0, m.indexOf(' '))) ?? now,
      };
      ticketCalendar = _prefs!.getBool(_kTicketCalendar) ?? false;
      final known = {for (final s in allSources) s.id};
      disabledSources = {...?_prefs!.getStringList(_kDisabledSources)}.intersection(known);
      alerts = AlertPrefs.read(_prefs!);
      repo.alerts = alerts;
    } catch (_) {
      // Sin preferencias se arranca con los filtros por defecto.
    }
    repo.addListener(_onRepo);
    await repo.load();
    await meta.load();
    meta.addListener(_onMeta);
    await tickets.load();
    tickets.addListener(_onTickets);
    _syncReminders();
    repo.inWatchlist = meta.inWatchlist;
    ready = true;
    _recompute();
    _completeMeta();
    unawaited(_syncLetterboxd());
    // Los pases que van empezando desaparecen solos.
    _minute = Timer.periodic(const Duration(minutes: 1), (_) => _recompute());
    if (repo.isStale) unawaited(refresh());
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(_onResume()), onHide: _saveFiltersNow);
    if (alertsSupported) {
      unawaited(checkNotifications());
      // Reprograma la tarea (p. ej., tras instalar una versión nueva).
      if (!alerts.isEmpty) unawaited(AlertScheduler.sync(alerts));
    }
  }

  /// Al volver a la app, que puede llevar horas o días abierta por detrás: lo que haya guardado
  /// la comprobación en segundo plano, fuera los pases que ya han empezado y, si la cartelera
  /// está vieja, se actualiza igual que al abrirla.
  Future<void> _onResume() async {
    await repo.reloadIfChanged();
    _recompute();
    unawaited(checkNotifications());
    unawaited(meta.syncLetterboxd());
    if (repo.isStale && !repo.refreshing) unawaited(refresh());
  }

  void _onRepo() {
    // Lo cargado del disco al abrir se calcula una sola vez, en [init], al estar todo listo.
    if (!ready) return;
    final snap = repo.snapshot;
    if (!identical(snap, _lastSnapshot)) {
      // Cartelera nueva salida de una actualización (no la cargada del disco al abrir).
      if (_wasRefreshing && snap != null) {
        _pruneAfterRefresh(snap);
      }
      _wasRefreshing = repo.refreshing;
      _recompute();
      if (!repo.refreshing) {
        _afterRefresh();
        _completeMeta();
      }
    } else {
      final finishedNow = _wasRefreshing && !repo.refreshing;
      _wasRefreshing = repo.refreshing;
      notifyListeners(); // progreso de la actualización
      if (finishedNow) _afterRefresh();
    }
  }

  /// Al acabar una actualización: lo que se activó mientras tanto se lee ahora, y lo que se
  /// desactivó mientras tanto (y la lectura ya traía) se quita de la cartelera guardada.
  void _afterRefresh() {
    final drop = {
      for (final s in repo.snapshot?.sources ?? const <SourceStatus>[])
        if (disabledSources.contains(s.id)) s.id,
    };
    if (drop.isNotEmpty) unawaited(repo.dropSources(drop));
    _readPendingSources();
  }

  /// Lo que se usó de [meta] en el último recálculo: si no ha cambiado, un aviso de [meta]
  /// (empieza o acaba de buscar) no rehace la cartelera entera, solo avisa a la pantalla.
  int _metaRevision = -1;
  LetterboxdState? _metaLetterboxd;

  void _onMeta() {
    if (!ready) return;
    if (meta.revision != _metaRevision || !identical(meta.letterboxd, _metaLetterboxd)) {
      _recompute();
    } else {
      notifyListeners();
    }
  }

  /// Busca en TMDB y Letterboxd lo que falte de las películas en cartelera.
  void _completeMeta() {
    final films = groupFilms(upcoming);
    if (films.isEmpty) return;
    meta.prune({for (final f in films) f.key});
    unawaited(meta.enrich(metaRequests(upcoming)));
  }

  /// Watchlist y vistas de Letterboxd: la app parcheada si está; si no, el usuario público.
  Future<void> _syncLetterboxd() async {
    await meta.detectBridge();
    final lb = meta.letterboxd;
    if (meta.bridge && !lb.connected) {
      // Con la app parcheada y sesión iniciada, se conecta sola: no hay nada que escribir.
      await meta.connectApp();
    } else {
      await meta.syncLetterboxd();
    }
  }

  /// Vuelve a leer la watchlist (desde la pantalla de Fuentes).
  Future<String?> resyncLetterboxd() => meta.syncLetterboxd(force: true);

  /// Pone a una película su ficha y si está en la watchlist o vista. El póster de TMDB
  /// sustituye al del cine solo si el emparejamiento es seguro (o si el cine no da ninguno).
  Film decorate(Film f) {
    final m = meta.of(f.key);
    f.meta = m;
    f.inWatchlist = meta.inWatchlist(f.key);
    f.watched = meta.watched(f.key);
    if (m != null && m.found) {
      // Con la ficha segura, el póster de TMDB (limpio y a buena resolución), salvo en
      // programas y eventos, cuya imagen del cine lleva la información del pase. Con la
      // ficha dudosa, solo la del cine. La otra queda de reserva por si no carga.
      final tmdb = m.confident ? m.posterUrl : null;
      if (tmdb != null && !f.isEvent) {
        f.posterAlt = f.poster;
        f.poster = tmdb;
      } else if (tmdb != null) {
        if (f.poster == null) {
          f.poster = tmdb;
        } else {
          f.posterAlt = tmdb;
        }
      }
      f.year ??= m.year;
      f.durationMin ??= m.runtime;
      if (f.director == null && m.directors.isNotEmpty) f.director = m.directors.join(', ');
    }
    return f;
  }

  void setFilters(FilterState f) {
    _filters = f;
    _recompute();
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 400), _saveFiltersNow);
  }

  void _saveFiltersNow() {
    _saveDebounce?.cancel();
    _prefs?.setString(_kFilters, _filters.encode());
  }

  /// Enseña la cartelera buscando un cine (al tocar un aviso suyo), sin tocar los filtros
  /// guardados: si alguno lo tapa, se ve puesto y se puede quitar.
  void showCinema(String cinema) {
    setTab(0);
    setFilters(_filters.copyWith(query: cinema));
  }

  void setTab(int t) {
    if (t == _tab) return;
    _tab = t;
    _prefs?.setInt(_kTab, t);
    notifyListeners();
  }

  void _recompute() {
    final snap = repo.snapshot;
    _lastSnapshot = snap;
    _metaRevision = meta.revision;
    _metaLetterboxd = meta.letterboxd;
    final n = now;
    upcoming = upcomingSessions(
      [for (final s in snap?.sessions ?? const <Session>[]) if (!disabledSources.contains(s.source)) s],
      n,
    );
    visible = applyFilters(upcoming, _filters, n, inWatchlist: meta.inWatchlist, watched: meta.watched);
    films = [for (final f in groupFilms(visible, _filters.sort, meta.ratingOf)) decorate(f)];
    days = groupByDay(visible);
    cinemas = {for (final s in upcoming) s.cinema}.toList();
    active = activeFilters(_filters, allCinemas: cinemas);
    staleCount = upcoming.where((s) => s.stale).length;
    favoriteFilms = [
      for (final f in groupFilms(
        upcoming.where((s) => favorites.contains(s.filmKey) && (_filters.showAcademics || !s.academicsOnly)),
        CatalogSort.nextSession,
      ))
        decorate(f),
    ];
    watchlistNew = !meta.letterboxd.connected
        ? const []
        : [
            for (final f in groupFilms(
              upcoming.where((s) =>
                  !watchlistSeen.contains(s.filmKey) &&
                  meta.inWatchlist(s.filmKey) &&
                  (_filters.showAcademics || !s.academicsOnly)),
              CatalogSort.nextSession,
            ))
              decorate(f),
          ];
    _fillTicketRuntimes(snap?.sessions ?? const []);
    if (_countActiveTickets() != _activeTickets) _syncReminders();
    notifyListeners();
  }

  /// Películas guardadas (favoritas o ya vistas en el aviso de la watchlist) que no salen en
  /// las últimas lecturas, y desde cuándo.
  Map<String, DateTime> _missing = {};

  /// Días que se espera a una película que ha dejado de salir antes de olvidarla. Hay cines que
  /// solo publican los pases de hoy: una actualización de noche ya no los trae, y al día
  /// siguiente vuelven. Mientras tanto no se ve en Favoritas, porque no tiene pases.
  static const missingGrace = Duration(days: 3);

  /// Tras cada actualización: una favorita sigue guardada mientras la película aparezca
  /// en lo que se acaba de leer (cualquier cine, cualquier día). Si las lecturas dejan de
  /// encontrarla [missingGrace] días seguidos, se borra su clave. Ni el paso de las horas, ni
  /// la búsqueda, ni los filtros borran nunca una favorita: solo las lecturas de las webs. Lo
  /// mismo con lo ya visto del aviso de la watchlist.
  void _pruneAfterRefresh(Snapshot fresh) {
    final present = {for (final s in fresh.sessions) s.filmKey};
    final n = now;
    final missing = <String, DateTime>{
      for (final k in {...favorites, ...watchlistSeen})
        if (!present.contains(k)) k: _missing[k] ?? n,
    };
    final gone = {for (final e in missing.entries) if (n.difference(e.value) >= missingGrace) e.key};
    if (gone.isNotEmpty) {
      missing.removeWhere((k, _) => gone.contains(k));
      if (favorites.any(gone.contains)) {
        favorites = favorites.difference(gone);
        _saveFavorites();
      }
      if (watchlistSeen.any(gone.contains)) {
        watchlistSeen = watchlistSeen.difference(gone);
        _saveWatchlistSeen();
      }
    }
    if (mapEquals(missing, _missing)) return;
    _missing = missing;
    if (missing.isEmpty) {
      _prefs?.remove(_kMissing); // sin residuos
    } else {
      _prefs?.setStringList(_kMissing, [for (final e in missing.entries) '${e.value.toIso8601String()} ${e.key}']);
    }
  }

  /// Todos los pases por delante de una película, cumplan o no los filtros.
  List<Session> sessionsOfFilm(String filmKey) => [
        for (final s in upcoming)
          if (s.filmKey == filmKey && (_filters.showAcademics || !s.academicsOnly)) s,
      ];

  /// Cuántos pases quedarían con otros filtros (para el botón de la hoja de filtros).
  int countFor(FilterState f) =>
      applyFilters(upcoming, f, now, inWatchlist: meta.inWatchlist, watched: meta.watched).length;

  /// Películas (con pases por delante) en la watchlist / ya vistas, para los contadores.
  int get watchlistFilmCount => {for (final s in upcoming) if (meta.inWatchlist(s.filmKey)) s.filmKey}.length;
  int get watchedFilmCount => {for (final s in upcoming) if (meta.watched(s.filmKey)) s.filmKey}.length;

  @override
  void dispose() {
    _minute?.cancel();
    _saveDebounce?.cancel();
    _lifecycle?.dispose();
    repo.removeListener(_onRepo);
    meta.removeListener(_onMeta);
    tickets.removeListener(_onTickets);
    super.dispose();
  }
}
