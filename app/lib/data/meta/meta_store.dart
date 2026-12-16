import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'film_meta.dart';
import 'letterboxd.dart';
import 'tmdb.dart';

/// Una película de la cartelera que hay que completar.
class MetaRequest {
  const MetaRequest(this.filmKey, this.query);
  final String filmKey;
  final FilmQuery query;
}

/// Fichas de TMDB, notas de Letterboxd y la watchlist del usuario, guardadas en el móvil.
///
/// Todo es opcional: sin clave de TMDB no se buscan fichas, y sin cuenta de Letterboxd no
/// hay watchlist. Nada de esto toca la cartelera leída de los cines.
class MetaStore extends ChangeNotifier {
  MetaStore({
    String apiKey = tmdbApiKey,
    TmdbClient Function(String key)? tmdb,
    LetterboxdWeb Function()? web,
    Future<Directory> Function()? dir,
    Future<bool> Function()? bridgeAvailable,
    Future<Set<int>?> Function()? bridgeWatchlist,
    Future<Set<int>?> Function()? bridgeWatched,
    Future<String?> Function()? bridgeUsername,
  })  : _key = apiKey,
        _tmdbFactory = tmdb ?? TmdbClient.new,
        _webFactory = web ?? LetterboxdWeb.new,
        _dir = dir ?? getApplicationSupportDirectory,
        _bridgeAvailable = bridgeAvailable ?? LetterboxdBridge.available,
        _bridgeWatchlist = bridgeWatchlist ?? LetterboxdBridge.watchlist,
        _bridgeWatched = bridgeWatched ?? LetterboxdBridge.watched,
        _bridgeUsername = bridgeUsername ?? LetterboxdBridge.username;

  final String _key;
  final TmdbClient Function(String key) _tmdbFactory;
  final LetterboxdWeb Function() _webFactory;
  final Future<Directory> Function() _dir;
  final Future<bool> Function() _bridgeAvailable;
  final Future<Set<int>?> Function() _bridgeWatchlist;
  final Future<Set<int>?> Function() _bridgeWatched;
  final Future<String?> Function() _bridgeUsername;

  bool get tmdbEnabled => _key.isNotEmpty;

  Map<String, FilmMeta> _meta = {};

  /// Sube cada vez que cambian las fichas guardadas. Así quien escucha distingue un cambio
  /// de datos (hay que recalcular la cartelera) de un simple aviso de «ocupado».
  int get revision => _revision;
  int _revision = 0;
  LetterboxdState letterboxd = const LetterboxdState();

  /// true mientras se buscan fichas o se lee Letterboxd.
  bool busy = false;
  bool syncingLetterboxd = false;

  /// La app de Letterboxd parcheada está instalada, deja leer y tiene sesión.
  bool bridge = false;

  FilmMeta? of(String filmKey) => _meta[filmKey];

  bool inWatchlist(String filmKey) => letterboxd.inWatchlist(_meta[filmKey]);
  bool watched(String filmKey) => letterboxd.watched(_meta[filmKey]);

  /// Nota para ordenar «Mejor nota»: Letterboxd (sobre 5, pasada a 10) y, si no, TMDB.
  double? ratingOf(String filmKey) {
    final m = _meta[filmKey];
    if (m == null) return null;
    if (m.lbRating != null) return m.lbRating! * 2;
    return m.tmdbRating;
  }

  bool _loaded = false;

  Future<File?> _file(String name) async {
    try {
      return File('${(await _dir()).path}/$name');
    } catch (_) {
      return null; // sin almacenamiento (tests)
    }
  }

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final f = await _file('film_meta.json');
      if (f != null && await f.exists()) {
        _meta = await compute(_readMetaFile, f.path);
        _revision++;
      }
      final l = await _file('letterboxd.json');
      if (l != null && await l.exists()) {
        letterboxd = LetterboxdState.fromJson(jsonDecode(await l.readAsString()) as Map<String, dynamic>);
      }
    } catch (_) {}
    notifyListeners();
  }

  Timer? _saveTimer;

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), _save);
  }

  /// Guarda ya lo pendiente (la tarea en segundo plano acaba antes del guardado diferido).
  Future<void> flush() async {
    if (_saveTimer?.isActive ?? false) {
      _saveTimer!.cancel();
      await _save();
    }
  }

  Future<void> _save() async {
    try {
      final f = await _file('film_meta.json');
      await f?.writeAsString(jsonEncode({for (final e in _meta.entries) e.key: e.value.toJson()}));
      final l = await _file('letterboxd.json');
      await l?.writeAsString(jsonEncode(letterboxd.toJson()));
    } catch (_) {}
  }

  /// Cada cuánto se vuelve a mirar una película: las encontradas apenas cambian; las no
  /// encontradas se reintentan antes (TMDB añade estrenos y festivales con retraso).
  static const _foundTtl = Duration(days: 30);
  static const _missTtl = Duration(days: 3);
  static const _lbTtl = Duration(days: 7);

  bool _needsTmdb(FilmMeta? m, DateTime now) {
    if (m == null || m.matcher < kMatcherVersion) return true;
    return now.difference(m.checkedAt) > (m.found ? _foundTtl : _missTtl);
  }

  /// Busca películas en TMDB por título (para la entrada que se escribe a mano). Vacío
  /// sin clave, sin red o sin resultados.
  Future<List<TmdbHit>> searchFilms(String title) async {
    if (!tmdbEnabled || title.trim().length < 2) return const [];
    final client = _tmdbFactory(_key);
    try {
      return await client.search(title);
    } catch (_) {
      return const [];
    } finally {
      client.close();
    }
  }

  /// De varias líneas que podrían ser el título de una entrada, las películas de la primera
  /// que TMDB conoce con ese nombre exacto.
  Future<List<TmdbHit>> confirmTitle(List<String> guesses) async {
    if (!tmdbEnabled) return const [];
    for (final g in guesses.take(4)) {
      final exact = [for (final h in await searchFilms(g)) if (h.named(g)) h];
      if (exact.isNotEmpty) return exact;
    }
    return const [];
  }

  /// La película de la cartelera que es esa de TMDB, si está.
  String? filmKeyOfTmdb(int tmdbId) {
    for (final e in _meta.entries) {
      if (e.value.tmdbId == tmdbId) return e.key;
    }
    return null;
  }

  bool _enriching = false;

  /// Completa las películas de la cartelera que falten: primero TMDB (ficha) y después
  /// Letterboxd (slug y nota). Avisa a la interfaz a medida que llega.
  Future<void> enrich(List<MetaRequest> films) async {
    if (_enriching) return;
    await load();
    _enriching = true;
    busy = true;
    notifyListeners();
    final now = DateTime.now();
    try {
      if (tmdbEnabled) {
        final pending = [for (final f in films) if (_needsTmdb(_meta[f.filmKey], now)) f];
        if (pending.isNotEmpty) {
          final client = _tmdbFactory(_key);
          try {
            var i = 0;
            var changed = 0;
            Future<void> worker() async {
              while (i < pending.length) {
                final r = pending[i++];
                try {
                  final m = await client.lookup(r.query, now);
                  final old = _meta[r.filmKey];
                  // Si TMDB devuelve la misma película, se conserva lo leído de Letterboxd.
                  _meta[r.filmKey] = old != null && old.tmdbId == m.tmdbId && old.lbCheckedAt != null
                      ? m.withLetterboxd(slug: old.lbSlug, rating: old.lbRating, at: old.lbCheckedAt!)
                      : m;
                  _revision++;
                  if (++changed % 8 == 0) notifyListeners();
                } on TmdbException catch (e) {
                  // Clave mala o servicio caído: no se insiste en esta tanda.
                  if (e.message.startsWith('HTTP 401')) i = pending.length;
                } catch (_) {
                  // Error de red puntual: se reintentará en la próxima tanda.
                }
              }
            }

            await Future.wait(List.generate(4, (_) => worker()));
          } finally {
            client.close();
          }
          _scheduleSave();
          notifyListeners();
        }
      }

      // Letterboxd: slug (para cruzar la watchlist por la web) y nota media.
      // Se pregunta de una en una (Letterboxd no quiere prisas), así que el orden importa:
      // primero las que nunca se han mirado, por próximo pase; después las que toca
      // refrescar. Si no, una película nueva con el pase lejos (las del Ayuntamiento, a
      // meses vista) esperaba tras el repaso semanal de toda la cartelera.
      final fresh = <String>[], stale = <String>[];
      for (final f in films) {
        final m = _meta[f.filmKey];
        if (m?.tmdbId == null) continue;
        if (m!.lbCheckedAt == null) {
          // La misma película con otro título en otro cine ya está mirada: se copia.
          final twin = _lbTwin(m.tmdbId!);
          if (twin != null) {
            _meta[f.filmKey] = m.withLetterboxd(slug: twin.lbSlug, rating: twin.lbRating, at: twin.lbCheckedAt!);
            _revision++;
            continue;
          }
          fresh.add(f.filmKey);
        } else if (now.difference(m.lbCheckedAt!) > _lbTtl) {
          stale.add(f.filmKey);
        }
      }
      final lbPending = [...fresh, ...stale];
      if (lbPending.isNotEmpty) {
        final web = _webFactory();
        try {
          var n = 0;
          var failures = 0;
          final done = <int, FilmMeta>{};
          for (final k in lbPending) {
            final m = _meta[k]!;
            final same = done[m.tmdbId];
            if (same != null) {
              _meta[k] = m.withLetterboxd(slug: same.lbSlug, rating: same.lbRating, at: same.lbCheckedAt!);
              _revision++;
              continue;
            }
            try {
              final r = await web.film(m.tmdbId!);
              _meta[k] = m.withLetterboxd(slug: r?.slug, rating: r?.rating, at: DateTime.now());
              done[m.tmdbId!] = _meta[k]!;
              _revision++;
              failures = 0;
            } on LetterboxdException catch (e) {
              if (e.status == 403 || e.status == 429) break; // nos frenan: otra vez será
              if (++failures >= 3) break;
            } catch (_) {
              // Un corte suelto no para la tanda; tres seguidos, sí (sin red).
              if (++failures >= 3) break;
            }
            if (++n % 6 == 0) {
              notifyListeners();
              _scheduleSave();
            }
          }
        } finally {
          web.close();
        }
        _scheduleSave();
      }
    } finally {
      _enriching = false;
      busy = syncingLetterboxd;
      notifyListeners();
    }
  }

  /// Otra ficha de la misma película de TMDB ya mirada en Letterboxd, si la hay.
  FilmMeta? _lbTwin(int tmdbId) {
    for (final m in _meta.values) {
      if (m.tmdbId == tmdbId && m.lbCheckedAt != null) return m;
    }
    return null;
  }

  /// Quita las fichas de películas que ya no están en cartelera desde hace tiempo.
  void prune(Set<String> current) {
    final limit = DateTime.now().subtract(const Duration(days: 60));
    final before = _meta.length;
    _meta.removeWhere((k, m) => !current.contains(k) && m.checkedAt.isBefore(limit));
    if (_meta.length != before) _scheduleSave();
  }

  // ── Letterboxd ─────────────────────────────────────────────────────────────────

  static const _syncTtl = Duration(hours: 12);

  /// Mira si está la app de Letterboxd parcheada (con sesión) y, si está, la usa.
  Future<void> detectBridge() async {
    final had = bridge;
    bridge = await _bridgeAvailable();
    if (bridge != had) notifyListeners();
  }

  /// Conecta un usuario público de Letterboxd y lee su watchlist y sus vistas.
  Future<String?> connect(String input) async {
    final user = parseLetterboxdUser(input);
    if (user == null) return 'Escribe tu usuario de Letterboxd o la dirección de tu perfil';
    letterboxd = LetterboxdState(username: user);
    notifyListeners();
    return syncLetterboxd(force: true);
  }

  /// Conecta la cuenta de la app de Letterboxd del móvil (parcheada).
  Future<String?> connectApp() async {
    await detectBridge();
    if (!bridge) return 'No se encuentra la app de Letterboxd con el puente, o no tiene la sesión iniciada';
    final name = await _bridgeUsername();
    letterboxd = LetterboxdState(username: name, viaApp: true);
    notifyListeners();
    return syncLetterboxd(force: true);
  }

  void disconnect() {
    letterboxd = const LetterboxdState();
    _scheduleSave();
    notifyListeners();
  }

  /// Relee la watchlist y las vistas (cada 12 h como mucho, salvo [force]). Devuelve el
  /// error que enseñar, o null.
  ///
  /// Si la app de Letterboxd parcheada está en el móvil se usa siempre, aunque la cuenta se
  /// conectara antes con el usuario público: así no depende de que la web deje leer. Si la
  /// app no responde y hay usuario, se prueba con la web.
  Future<String?> syncLetterboxd({bool force = false}) async {
    await load();
    var s = letterboxd;
    if (!s.connected || syncingLetterboxd) return null;
    if (!s.viaApp) {
      final had = bridge;
      bridge = await _bridgeAvailable();
      if (bridge != had) notifyListeners();
      if (bridge) {
        // Pasa a la app: lo leído hasta ahora de la web ya no vale como referencia.
        s = s.copyWith(viaApp: true, username: s.username ?? await _bridgeUsername());
        letterboxd = s;
        force = true;
      }
    }
    if (!force && s.syncedAt != null && DateTime.now().difference(s.syncedAt!) < _syncTtl) return null;
    syncingLetterboxd = true;
    busy = true;
    notifyListeners();
    try {
      if (s.viaApp) {
        final wl = await _bridgeWatchlist();
        if (wl != null) {
          final seen = await _bridgeWatched() ?? s.watchedTmdb;
          letterboxd = s.copyWith(watchlistTmdb: wl, watchedTmdb: seen, syncedAt: DateTime.now(), error: null);
          return null;
        }
        if (s.username == null) {
          letterboxd = s.copyWith(error: 'La app de Letterboxd no respondió');
          return letterboxd.error;
        }
        // La app no contesta (desinstalada, sin sesión…): se sigue con el perfil público.
        s = s.copyWith(viaApp: false);
      }
      final web = _webFactory();
      try {
        final wl = await web.watchlist(s.username!);
        // Las vistas pesan más (pueden ser miles): si fallan, se conservan las anteriores.
        var seen = s.watchedSlugs;
        try {
          seen = await web.watched(s.username!);
        } catch (_) {}
        letterboxd = s.copyWith(watchlistSlugs: wl, watchedSlugs: seen, syncedAt: DateTime.now(), error: null);
      } on LetterboxdException catch (e) {
        letterboxd = s.copyWith(error: e.message);
        return e.message;
      } catch (_) {
        letterboxd = s.copyWith(error: 'Sin conexión con Letterboxd');
        return letterboxd.error;
      } finally {
        web.close();
      }
      return null;
    } finally {
      syncingLetterboxd = false;
      busy = _enriching;
      _scheduleSave();
      notifyListeners();
    }
  }

  /// Para los tests de la interfaz: fichas y cuenta ya cargadas, sin disco ni red.
  @visibleForTesting
  void debugSeed({Map<String, FilmMeta> meta = const {}, LetterboxdState? letterboxd}) {
    _loaded = true;
    _meta = {..._meta, ...meta};
    _revision++;
    if (letterboxd != null) this.letterboxd = letterboxd;
    notifyListeners();
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    super.dispose();
  }
}

/// «@usuario», «usuario» o la dirección del perfil → «usuario»; null si no lo parece.
String? parseLetterboxdUser(String input) {
  var s = input.trim();
  final url = RegExp(r'letterboxd\.com/([A-Za-z0-9_]+)', caseSensitive: false).firstMatch(s);
  if (url != null) s = url.group(1)!;
  s = s.replaceFirst(RegExp(r'^@'), '');
  if (!RegExp(r'^[A-Za-z0-9_]{2,30}$').hasMatch(s)) return null;
  const reserved = {'film', 'films', 'list', 'lists', 'tmdb', 'search', 'settings', 'activity'};
  return reserved.contains(s.toLowerCase()) ? null : s;
}

/// Las fichas guardadas se leen en otro hilo, para no frenar la pantalla al abrir.
Map<String, FilmMeta> _readMetaFile(String path) {
  final raw = jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
  return {for (final e in raw.entries) e.key: FilmMeta.fromJson(e.value as Map<String, dynamic>)};
}
