// Datos de una película que no vienen de los cines: TMDB (ficha) y Letterboxd (nota).
// Se guardan aparte de la cartelera (film_meta.json), por `filmKey`.

/// Versión de las reglas de emparejamiento con TMDB. Al endurecerlas se sube: las fichas
/// guardadas con reglas anteriores se vuelven a comprobar en la siguiente tanda.
const kMatcherVersion = 2;

/// Lo que se sabe de una película fuera de la cartelera.
class FilmMeta {
  FilmMeta({
    required this.checkedAt,
    this.tmdbId,
    this.imdbId,
    this.title,
    this.originalTitle,
    this.year,
    this.runtime,
    this.overview,
    this.genres = const [],
    this.countries = const [],
    this.directors = const [],
    this.cast = const [],
    this.posterPath,
    this.trailerKey,
    this.tmdbRating,
    this.tmdbVotes,
    this.confident = false,
    this.lbSlug,
    this.lbRating,
    this.lbCheckedAt,
    this.matcher = kMatcherVersion,
  });

  /// Con qué reglas de emparejamiento se buscó ([kMatcherVersion]).
  final int matcher;

  /// Cuándo se buscó en TMDB (también si no se encontró: así no se repite a cada rato).
  final DateTime checkedAt;
  final int? tmdbId;
  final String? imdbId;
  final String? title;
  final String? originalTitle;
  final int? year;
  final int? runtime;
  final String? overview;
  final List<String> genres;
  final List<String> countries;
  final List<String> directors;
  final List<String> cast;
  final String? posterPath;

  /// Vídeo de YouTube del tráiler.
  final String? trailerKey;
  final double? tmdbRating;
  final int? tmdbVotes;

  /// El emparejamiento con TMDB está confirmado por IMDb, director o año exacto: su
  /// póster puede sustituir al del cine.
  final bool confident;

  /// Letterboxd: slug de la película («the-matrix») y nota media (0–5).
  final String? lbSlug;
  final double? lbRating;
  final DateTime? lbCheckedAt;

  bool get found => tmdbId != null;

  String? get posterUrl => posterPath == null ? null : 'https://image.tmdb.org/t/p/w780$posterPath';

  String? get letterboxdUrl => lbSlug == null ? null : 'https://letterboxd.com/film/$lbSlug/';

  FilmMeta withLetterboxd({String? slug, double? rating, required DateTime at}) => FilmMeta(
        checkedAt: checkedAt,
        tmdbId: tmdbId,
        imdbId: imdbId,
        title: title,
        originalTitle: originalTitle,
        year: year,
        runtime: runtime,
        overview: overview,
        genres: genres,
        countries: countries,
        directors: directors,
        cast: cast,
        posterPath: posterPath,
        trailerKey: trailerKey,
        tmdbRating: tmdbRating,
        tmdbVotes: tmdbVotes,
        confident: confident,
        lbSlug: slug ?? lbSlug,
        lbRating: rating ?? lbRating,
        lbCheckedAt: at,
        matcher: matcher,
      );

  Map<String, dynamic> toJson() => {
        'at': checkedAt.toIso8601String(),
        if (tmdbId != null) 'tmdb': tmdbId,
        if (imdbId != null) 'imdb': imdbId,
        if (title != null) 'title': title,
        if (originalTitle != null) 'orig': originalTitle,
        if (year != null) 'year': year,
        if (runtime != null) 'runtime': runtime,
        if (overview != null) 'overview': overview,
        if (genres.isNotEmpty) 'genres': genres,
        if (countries.isNotEmpty) 'countries': countries,
        if (directors.isNotEmpty) 'directors': directors,
        if (cast.isNotEmpty) 'cast': cast,
        if (posterPath != null) 'poster': posterPath,
        if (trailerKey != null) 'trailer': trailerKey,
        if (tmdbRating != null) 'rating': tmdbRating,
        if (tmdbVotes != null) 'votes': tmdbVotes,
        if (confident) 'sure': true,
        if (lbSlug != null) 'lb': lbSlug,
        if (lbRating != null) 'lbr': lbRating,
        if (lbCheckedAt != null) 'lbat': lbCheckedAt!.toIso8601String(),
        'm': matcher,
      };

  static List<String> _strings(Object? v) => (v as List? ?? const []).whereType<String>().toList();

  factory FilmMeta.fromJson(Map<String, dynamic> j) => FilmMeta(
        checkedAt: DateTime.tryParse(j['at'] as String? ?? '') ?? DateTime(2000),
        tmdbId: (j['tmdb'] as num?)?.toInt(),
        imdbId: j['imdb'] as String?,
        title: j['title'] as String?,
        originalTitle: j['orig'] as String?,
        year: (j['year'] as num?)?.toInt(),
        runtime: (j['runtime'] as num?)?.toInt(),
        overview: j['overview'] as String?,
        genres: _strings(j['genres']),
        countries: _strings(j['countries']),
        directors: _strings(j['directors']),
        cast: _strings(j['cast']),
        posterPath: j['poster'] as String?,
        trailerKey: j['trailer'] as String?,
        tmdbRating: (j['rating'] as num?)?.toDouble(),
        tmdbVotes: (j['votes'] as num?)?.toInt(),
        confident: j['sure'] == true,
        lbSlug: j['lb'] as String?,
        lbRating: (j['lbr'] as num?)?.toDouble(),
        lbCheckedAt: DateTime.tryParse(j['lbat'] as String? ?? ''),
        matcher: (j['m'] as num?)?.toInt() ?? 1,
      );
}

/// Lo que se sabe de la cuenta de Letterboxd del usuario.
class LetterboxdState {
  const LetterboxdState({
    this.username,
    this.viaApp = false,
    this.watchlistSlugs = const {},
    this.watchlistTmdb = const {},
    this.watchedSlugs = const {},
    this.watchedTmdb = const {},
    this.syncedAt,
    this.error,
  });

  /// Usuario público («@usuario»); null si no hay cuenta conectada.
  final String? username;

  /// Leído desde la app de Letterboxd del móvil (parcheada) en vez de la web.
  final bool viaApp;

  /// Por la web se conocen slugs; por la app, ids de TMDB.
  final Set<String> watchlistSlugs;
  final Set<int> watchlistTmdb;
  final Set<String> watchedSlugs;
  final Set<int> watchedTmdb;
  final DateTime? syncedAt;
  final String? error;

  bool get connected => username != null || viaApp;
  int get watchlistCount => viaApp ? watchlistTmdb.length : watchlistSlugs.length;

  bool inWatchlist(FilmMeta? m) =>
      m != null &&
      ((m.tmdbId != null && watchlistTmdb.contains(m.tmdbId)) || (m.lbSlug != null && watchlistSlugs.contains(m.lbSlug)));

  bool watched(FilmMeta? m) =>
      m != null &&
      ((m.tmdbId != null && watchedTmdb.contains(m.tmdbId)) || (m.lbSlug != null && watchedSlugs.contains(m.lbSlug)));

  LetterboxdState copyWith({
    Object? username = _keep,
    bool? viaApp,
    Set<String>? watchlistSlugs,
    Set<int>? watchlistTmdb,
    Set<String>? watchedSlugs,
    Set<int>? watchedTmdb,
    Object? syncedAt = _keep,
    Object? error = _keep,
  }) =>
      LetterboxdState(
        username: identical(username, _keep) ? this.username : username as String?,
        viaApp: viaApp ?? this.viaApp,
        watchlistSlugs: watchlistSlugs ?? this.watchlistSlugs,
        watchlistTmdb: watchlistTmdb ?? this.watchlistTmdb,
        watchedSlugs: watchedSlugs ?? this.watchedSlugs,
        watchedTmdb: watchedTmdb ?? this.watchedTmdb,
        syncedAt: identical(syncedAt, _keep) ? this.syncedAt : syncedAt as DateTime?,
        error: identical(error, _keep) ? this.error : error as String?,
      );

  Map<String, dynamic> toJson() => {
        'user': username,
        'app': viaApp,
        'wl': watchlistSlugs.toList(),
        'wlt': watchlistTmdb.toList(),
        'seen': watchedSlugs.toList(),
        'seent': watchedTmdb.toList(),
        'at': syncedAt?.toIso8601String(),
      };

  factory LetterboxdState.fromJson(Map<String, dynamic> j) => LetterboxdState(
        username: j['user'] as String?,
        viaApp: j['app'] == true,
        watchlistSlugs: {...(j['wl'] as List? ?? const []).whereType<String>()},
        watchlistTmdb: {...(j['wlt'] as List? ?? const []).whereType<num>().map((e) => e.toInt())},
        watchedSlugs: {...(j['seen'] as List? ?? const []).whereType<String>()},
        watchedTmdb: {...(j['seent'] as List? ?? const []).whereType<num>().map((e) => e.toInt())},
        syncedAt: DateTime.tryParse(j['at'] as String? ?? ''),
      );
}

const _keep = Object();
