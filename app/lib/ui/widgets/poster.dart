import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../theme.dart';

/// Mismo póster de TMDB a otro tamaño (`w185`, `w342`, `w500`, `w780`…). Los de los cines
/// se quedan como están.
String? sizedPoster(String? url, int? tmdbWidth) {
  if (url == null || tmdbWidth == null) return url;
  return url.replaceFirst(RegExp(r'image\.tmdb\.org/t/p/(w\d+|original)/'), 'image.tmdb.org/t/p/w$tmdbWidth/');
}

/// Tamaños de póster de cada sitio. La rejilla pide a TMDB uno de 500 px (no el de 780 que
/// usa la ficha): pesa la mitad y se decodifica antes.
abstract final class PosterSize {
  static const grid = (tmdb: 500, cache: 500);
  static const hero = (tmdb: 780, cache: 900);
  static const thumb = (tmdb: 342, cache: 260);
}

/// Póster que llena a su padre. Sin imagen (o si falla) pinta un cartel digno
/// con el título.
class Poster extends StatelessWidget {
  const Poster({
    super.key,
    required this.url,
    required this.title,
    this.cacheWidth = 400,
    this.tmdbWidth,
    this.preview,
    this.compact = false,
    this.fallbackUrl,
  });

  final String? url;
  final String title;

  /// Ancho en píxeles al que se decodifica (ahorra memoria en las cuadrículas).
  final int cacheWidth;

  /// Tamaño que se pide a TMDB (si el póster es suyo).
  final int? tmdbWidth;

  /// Versión pequeña ya decodificada (la de la rejilla) que se enseña mientras llega esta:
  /// así la ficha abre con el póster entero, sin hueco gris ni fundido.
  final ({int tmdb, int cache})? preview;

  /// Otra imagen que probar si [url] no carga (enlace caído en la web del cine).
  final String? fallbackUrl;

  /// Miniatura: el cartel de reserva no cabe con título, solo el icono.
  final bool compact;

  /// El proveedor que usa [Poster] para [url] a ese tamaño (misma clave de caché).
  static ImageProvider provider(String url, {required int cacheWidth, int? tmdbWidth}) =>
      ResizeImage(CachedNetworkImageProvider(sizedPoster(url, tmdbWidth)!), width: cacheWidth);

  /// Empieza a bajar y decodificar el póster de la ficha antes de abrirla.
  static void precache(BuildContext context, String? url, ({int tmdb, int cache}) size) {
    if (url == null || !url.startsWith('http')) return;
    precacheImage(provider(url, cacheWidth: size.cache, tmdbWidth: size.tmdb), context, onError: (_, _) {});
  }

  @override
  Widget build(BuildContext context) {
    final u = sizedPoster(url, tmdbWidth);
    final fallback = _Placeholder(title: title, compact: compact);
    if (u == null || u.isEmpty || !u.startsWith('http')) return fallback;
    final p = preview;
    return CachedNetworkImage(
      imageUrl: u,
      fit: BoxFit.cover,
      alignment: Alignment.topCenter,
      memCacheWidth: cacheWidth,
      fadeInDuration: p == null ? const Duration(milliseconds: 180) : Duration.zero,
      fadeOutDuration: Duration.zero,
      placeholder: (_, _) => p == null
          ? const ColoredBox(color: AppColors.surfaceHigh)
          : Poster(
              url: url, title: title, cacheWidth: p.cache, tmdbWidth: p.tmdb, compact: compact, fallbackUrl: fallbackUrl),
      errorWidget: (_, _, _) => fallbackUrl != null && fallbackUrl != url
          ? Poster(url: fallbackUrl, title: title, cacheWidth: cacheWidth, tmdbWidth: tmdbWidth, compact: compact)
          : fallback,
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.title, required this.compact});
  final String title;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF2E2924), Color(0xFF171513)],
        ),
      ),
      child: compact
          ? const Center(child: Icon(Icons.movie_outlined, color: AppColors.muted, size: 20))
          : Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.local_movies_outlined, color: AppColors.amber, size: 18),
                  const Spacer(),
                  // Flexible: durante el vuelo del póster (Hero) el tamaño cambia y el
                  // título se recorta en lugar de desbordar.
                  Flexible(
                    flex: 100,
                    child: Text(
                      title,
                      maxLines: 5,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        height: 1.15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.cream,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
