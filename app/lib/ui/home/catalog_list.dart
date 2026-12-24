import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../app_model.dart';
import '../filters/filter_state.dart';
import '../format.dart';
import '../motion.dart';
import '../theme.dart';
import '../widgets/glyphs.dart';
import '../widgets/status_strip.dart';
import 'film_cell.dart';

/// Abre la ficha de una película desde una tarjeta (con su cartel para el vuelo).
typedef OpenFilmFrom = void Function(Film film, {String? surface});

/// Resumen en una línea de los filtros activos.
String filtersSummary(AppModel model) {
  final labels = [for (final a in model.active) a.label];
  if (labels.isEmpty) {
    return model.filters.showAcademics ? 'Todos los pases' : 'Todos los pases, todos los cines';
  }
  final text = [labels.first, for (final l in labels.skip(1)) _lowerFirst(l)].join(', ');
  return capitalize(text);
}

String _lowerFirst(String s) {
  if (s.isEmpty || s.startsWith('«')) return s;
  // «VOSE», «V.O. castellano» y nombres de cine se quedan como están.
  final second = s.length > 1 ? s[1] : '';
  if (second.toUpperCase() == second && second.toLowerCase() != second) return s;
  return s[0].toLowerCase() + s.substring(1);
}

/// La lista de Películas: estado de la lectura, fila de filtros, contador con el orden y
/// la rejilla de dos columnas con filetes.
class CatalogList extends StatelessWidget {
  const CatalogList({
    super.key,
    required this.model,
    required this.controller,
    required this.onOpenFilm,
    required this.onLongPress,
    required this.onOpenFilters,
    required this.onOpenSort,
    required this.onOpenSources,
    required this.hidden,
    required this.posterKey,
    required this.bottomPadding,
    this.topPadding = 0,
    this.onRefresh,
  });

  final AppModel model;
  final ScrollController controller;

  /// Volver a leer la cartelera (con la lista vacía hay un botón para ello).
  final Future<void> Function()? onRefresh;

  /// Hueco de arriba para la cabecera, que se esconde al bajar y deja la lista debajo.
  final double topPadding;
  final OpenFilmFrom onOpenFilm;
  final void Function(Film film) onLongPress;
  final VoidCallback onOpenFilters;
  final VoidCallback onOpenSort;
  final VoidCallback onOpenSources;
  final ValueListenable<String?> hidden;
  final GlobalKey Function(String surface, String filmKey) posterKey;
  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    final films = model.films;
    final now = model.now;
    return LayoutBuilder(
      builder: (context, c) {
        final cols = (c.maxWidth / 195).floor().clamp(2, 6);
        final rows = (films.length / cols).ceil();
        return CustomScrollView(
          key: const PageStorageKey('catalog'),
          controller: controller,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (topPadding > 0) SliverToBoxAdapter(child: SizedBox(height: topPadding)),
            SliverToBoxAdapter(
              child: StatusStrip(model: model, onOpenSources: onOpenSources),
            ),
            SliverToBoxAdapter(
              child: FiltersRow(model: model, onTap: onOpenFilters),
            ),
            SliverToBoxAdapter(
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: const BoxDecoration(border: Border(bottom: hairline)),
                child: Row(
                  children: [
                    Expanded(
                      child: MonoText(
                        '${plural(films.length, 'película', 'películas')} · '
                        '${plural(model.visible.length, 'pase', 'pases')}',
                      ),
                    ),
                    Semantics(
                      button: true,
                      onTap: onOpenSort,
                      label: 'Orden: ${sortLabel(model.filters.sort)}',
                      excludeSemantics: true,
                      child: InkWell(
                        onTap: onOpenSort,
                        child: SizedBox(
                          height: 44,
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.only(left: 12),
                              child: MonoText(sortLabel(model.filters.sort)),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (model.watchlistNew.isNotEmpty)
              SliverToBoxAdapter(
                child: WatchlistBanner(
                  films: model.watchlistNew,
                  now: now,
                  onOpen: (f) {
                    model.markWatchlistSeen(f.key);
                    onOpenFilm(f);
                  },
                  onDismiss: model.dismissWatchlistNew,
                ),
              ),
            if (films.isEmpty)
              SliverToBoxAdapter(child: EmptyResults(model: model, onRefresh: onRefresh))
            else
              SliverList.builder(
                itemCount: rows,
                itemBuilder: (context, r) => IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < cols; i++)
                        Expanded(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              border: Border(
                                bottom: r * cols + i < films.length ? hairline : BorderSide.none,
                                right: i < cols - 1 ? hairline : BorderSide.none,
                              ),
                            ),
                            child: r * cols + i < films.length
                                ? _cell(films[r * cols + i], now)
                                : const SizedBox.shrink(),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            SliverToBoxAdapter(child: SizedBox(height: bottomPadding)),
          ],
        );
      },
    );
  }

  Widget _cell(Film f, DateTime now) => FilmCell(
    key: ValueKey(f.key),
    film: f,
    now: now,
    favorite: model.isFavorite(f.key),
    hidden: hidden,
    posterKey: posterKey('list', f.key),
    onTap: () => onOpenFilm(f, surface: 'list'),
    onLongPress: () => onLongPress(f),
  );
}

/// «FILTROS · resumen · ↑»: abre la hoja de filtros entera.
class FiltersRow extends StatelessWidget {
  const FiltersRow({super.key, required this.model, required this.onTap});
  final AppModel model;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final n = model.active.length;
    return Semantics(
      button: true,
      onTap: onTap,
      label: n == 0 ? 'Filtros' : 'Filtros, $n activos',
      hint: filtersSummary(model),
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          height: 50,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: const BoxDecoration(border: Border(bottom: hairline)),
          child: Row(
            children: [
              MonoText(n == 0 ? 'Filtros' : 'Filtros · $n', color: n == 0 ? AppColors.cream : AppColors.amber),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  filtersSummary(model),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
                  style: AppType.tight(15, weight: 500, tracking: -0.005, color: AppColors.muted, height: 1.2),
                ),
              ),
              const SizedBox(width: 12),
              const MonoText('↑', color: AppColors.cream),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lista vacía: con filtros, el botón para quitarlos; sin ellos, el de actualizar.
class EmptyResults extends StatelessWidget {
  const EmptyResults({super.key, required this.model, this.onRefresh});
  final AppModel model;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final filtered = model.active.isNotEmpty;
    final refreshing = model.repo.refreshing;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 60, 16, 60),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            (filtered ? 'Nada con estos filtros' : 'No quedan pases por delante').toUpperCase(),
            style: AppType.tight(28, weight: 600, tracking: -0.03, height: 0.95),
          ),
          const SizedBox(height: 14),
          MonoText(
            filtered
                ? 'Ningún pase cumple todo a la vez.'
                : refreshing
                ? 'Leyendo las webs de los cines…'
                : 'Puede que haga falta volver a leer las webs de los cines.',
            maxLines: 3,
          ),
          if (filtered || (onRefresh != null && !refreshing)) ...[
            const SizedBox(height: 14),
            Pressable(
              onTap: filtered ? () => model.setFilters(model.filters.cleared()) : onRefresh,
              child: SizedBox(
                height: 48,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: MonoText(filtered ? 'Quitar los filtros' : 'Actualizar la cartelera', color: AppColors.amber),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// «Watchlist · ya hay sesión»: la primera película de la watchlist de Letterboxd que ha
/// llegado a la cartelera, con su próximo pase. Tocarla abre la ficha; ✕ las da por vistas.
class WatchlistBanner extends StatelessWidget {
  const WatchlistBanner({
    super.key,
    required this.films,
    required this.now,
    required this.onOpen,
    required this.onDismiss,
  });

  final List<Film> films;
  final DateTime now;
  final ValueChanged<Film> onOpen;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final f = films.first;
    final next = f.next;
    final version = versionLabel(next.version);
    final line = [
      '${capitalize(fmtDayShort(next.start, now))} · ${fmtTime(next.start)}',
      next.cinema,
      ?version,
    ].join(' · ');
    final more = films.length > 1 ? ' · 1 de ${films.length}' : '';
    return Container(
      decoration: const BoxDecoration(border: Border(bottom: hairline)),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              onTap: () => onOpen(f),
              label: 'De tu watchlist de Letterboxd, ya hay sesión: ${f.title}. $line',
              excludeSemantics: true,
              child: InkWell(
                onTap: () => onOpen(f),
                splashFactory: NoSplash.splashFactory,
                highlightColor: const Color(0x14FFFFFF),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 64),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 4, 10),
                    child: Row(
                      children: [
                        const LetterboxdMark(size: 10),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              MonoText('Watchlist · ya hay sesión$more', color: AppColors.amber),
                              const SizedBox(height: 4),
                              Text(
                                f.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
                                style: AppType.tight(
                                  15,
                                  weight: 600,
                                  tracking: -0.01,
                                  color: AppColors.cream,
                                  height: 1.2,
                                ),
                              ),
                              const SizedBox(height: 4),
                              MonoText(line),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        const MonoText('→', color: AppColors.cream),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: films.length > 1 ? 'Descartar estos avisos' : 'Descartar el aviso',
            icon: const Icon(Icons.close, size: 18, color: AppColors.muted),
            onPressed: onDismiss,
          ),
        ],
      ),
    );
  }
}
