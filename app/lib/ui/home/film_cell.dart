import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../filters/catalog.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/glyphs.dart';
import '../widgets/poster.dart';

/// Rótulo pequeño de arriba de la tarjeta: lo más especial del pase (coloquio, 35 mm…)
/// o, si no hay nada especial, la versión.
String filmTag(Film f) {
  if (f.specialTags.isNotEmpty) return f.specialTags.first;
  if (f.cycles.isNotEmpty) return 'ciclo';
  for (final v in f.versions) {
    final l = versionLabel(v);
    if (l != null) return l;
  }
  return '';
}

/// ¿El rótulo de [filmTag] es de pase especial (ciclo, presentación, festival…) y no la
/// simple versión? Entonces va en amarillo y con estrella, como las horas de la agenda.
bool filmTagIsSpecial(Film f) => f.specialTags.isNotEmpty || f.cycles.isNotEmpty;

/// Rótulo de la tarjeta: en gris si es la versión; en amarillo y con una estrellita
/// delante si el pase es especial.
class FilmTagLabel extends StatelessWidget {
  const FilmTagLabel(this.film, {super.key});
  final Film film;

  @override
  Widget build(BuildContext context) {
    final tag = filmTag(film);
    if (!filmTagIsSpecial(film)) return MonoText(tag);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SpecialStar(),
        const SizedBox(width: 5),
        Flexible(child: MonoText(tag, color: AppColors.amber)),
      ],
    );
  }
}

/// «Director · año» (lo que se sepa).
String directorYear(Film f) => [
      if (f.director != null && f.director!.trim().isNotEmpty) f.director!.trim(),
      if (f.year != null) '${f.year}',
    ].join(' · ');

/// «+3 pases» (los que hay además del próximo).
String morePasses(Film f) {
  final n = f.sessions.length - 1;
  return n <= 0 ? '' : n == 1 ? '+1 pase' : '+$n pases';
}

/// Cartel que se apaga mientras vuela a la ficha.
class FlyingPoster extends StatelessWidget {
  const FlyingPoster({
    super.key,
    required this.film,
    required this.hidden,
    required this.slotKey,
    this.size = PosterSize.grid,
  });

  final Film film;
  final ValueListenable<String?> hidden;
  final GlobalKey slotKey;
  final ({int tmdb, int cache}) size;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String?>(
      valueListenable: hidden,
      builder: (context, h, child) => Opacity(opacity: h == film.key ? 0 : 1, child: child),
      child: ColoredBox(
        key: slotKey,
        color: AppColors.surfaceHigh,
        child: Poster(url: film.poster, fallbackUrl: film.posterAlt, title: film.title, cacheWidth: size.cache, tmdbWidth: size.tmdb),
      ),
    );
  }
}

/// Celda de la rejilla de Películas: rótulo, cartel, título, director y año, el próximo
/// pase en grande, el cine y cuántos pases más hay.
class FilmCell extends StatelessWidget {
  const FilmCell({
    super.key,
    required this.film,
    required this.now,
    required this.onTap,
    required this.onLongPress,
    required this.hidden,
    required this.posterKey,
    this.favorite = false,
  });

  final Film film;
  final DateTime now;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final ValueListenable<String?> hidden;
  final GlobalKey posterKey;
  final bool favorite;

  @override
  Widget build(BuildContext context) {
    final f = film;
    final next = f.next;
    final dy = directorYear(f);
    final more = morePasses(f);
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15);
    return Semantics(
      button: true,
      label: '${f.title}${favorite ? ', favorita' : ''}${f.inWatchlist ? ', en tu watchlist' : ''}. ${fmtWhen(next.start, now)}. ${next.cinema}',
      onTap: onTap,
      onLongPress: onLongPress,
      onLongPressHint: favorite ? 'Quitar de favoritas' : 'Guardar en favoritas',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        splashFactory: NoSplash.splashFactory,
        highlightColor: const Color(0x14FFFFFF),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 16,
                child: Row(
                  children: [
                    Expanded(child: Align(alignment: Alignment.centerLeft, child: FilmTagLabel(f))),
                    if (f.inWatchlist) ...[
                      const LetterboxdMark(),
                      if (favorite) const SizedBox(width: 6),
                    ],
                    if (favorite)
                      Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(color: AppColors.amber, shape: BoxShape.circle),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 9),
              AspectRatio(
                aspectRatio: 0.7,
                child: FlyingPoster(film: f, hidden: hidden, slotKey: posterKey),
              ),
              const SizedBox(height: 11),
              Text(
                f.title.toUpperCase(),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                textScaler: scaler,
                style: AppType.tight(17, weight: 600, tracking: -0.015),
              ),
              if (dy.isNotEmpty) ...[
                const SizedBox(height: 6),
                MonoText(dy),
              ],
              const SizedBox(height: 13),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Flexible(child: MonoText(fmtDayShort(next.start, now), color: AppColors.amber)),
                  const SizedBox(width: 7),
                  Flexible(
                    flex: 3,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.bottomLeft,
                      child: Text(
                        fmtTime(next.start),
                        textScaler: scaler,
                        style: AppType.tight(31, weight: 600, tracking: -0.035, height: 0.85),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              MonoText(next.cinema),
              if (more.isNotEmpty) ...[
                const SizedBox(height: 3),
                MonoText(more, color: AppColors.dim),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
