import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../app_model.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/glyphs.dart';
import '../widgets/poster.dart' show PosterSize;
import 'catalog_list.dart' show OpenFilmFrom;
import 'film_cell.dart';

/// Carrete: los carteles a sangre, uno tras otro, con los datos en los márgenes.
class Reel extends StatelessWidget {
  const Reel({
    super.key,
    required this.model,
    required this.controller,
    required this.progress,
    required this.onOpenFilm,
    required this.onBack,
    required this.hidden,
    required this.posterKey,
  });

  final AppModel model;
  final ScrollController controller;

  /// 0 en reposo → 1 con el carrete abierto (la cabecera de inicio entra con él).
  final ValueListenable<double> progress;
  final OpenFilmFrom onOpenFilm;
  final VoidCallback onBack;
  final ValueListenable<String?> hidden;
  final GlobalKey Function(String surface, String filmKey) posterKey;

  @override
  Widget build(BuildContext context) {
    final films = model.films;
    final now = model.now;
    final pad = MediaQuery.paddingOf(context);
    final cinemas = {for (final s in model.visible) s.cinema}.length;
    return LayoutBuilder(
      builder: (context, c) {
        final posterW = (c.maxWidth - 74).clamp(160.0, 480.0);
        return CustomScrollView(
          controller: controller,
          slivers: [
            SliverToBoxAdapter(
              child: ValueListenableBuilder<double>(
                valueListenable: progress,
                builder: (context, p, child) {
                  final o = (2 * p - 1).clamp(0.0, 1.0);
                  return Opacity(
                    opacity: o,
                    child: Transform.translate(offset: Offset(0, -28 * (1 - p)), child: child),
                  );
                },
                // Igual que el final del carrete: dos líneas centradas.
                child: Padding(
                  padding: EdgeInsets.fromLTRB(20, 64 + pad.top, 20, 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const MonoText('Inicio del carrete', color: AppColors.cream),
                      const SizedBox(height: 2),
                      MonoText(
                        '${plural(films.length, 'película', 'películas')} · '
                        '${plural(cinemas, 'cine', 'cines')} ↓',
                        color: AppColors.cream,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            SliverList.separated(
              itemCount: films.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, i) {
                final f = films[i];
                final next = f.next;
                final left = [
                  f.title,
                  if (f.director != null && f.director!.trim().isNotEmpty) f.director!.trim().split(' ').last,
                  if (f.year != null) '${f.year}',
                  if (f.durationMin != null) '${f.durationMin} min',
                ];
                final right = [
                  '${fmtDayShort(next.start, now)} ${fmtTime(next.start)}',
                  next.cinema,
                  ?versionLabel(next.version),
                  ?fmtPrice(next.priceEur),
                ];
                return Semantics(
                  button: true,
                  onTap: () => onOpenFilm(f, surface: 'reel'),
                  label: '${f.title}. ${fmtWhen(next.start, now)}. ${next.cinema}',
                  excludeSemantics: true,
                  child: GestureDetector(
                    onTap: () => onOpenFilm(f, surface: 'reel'),
                    child: SizedBox(
                      height: posterW / 0.7,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          VerticalText(left, upwards: true),
                          const SizedBox(width: 9),
                          // Alto fijo: si no, un cartel apaisado se encoge a su formato.
                          SizedBox(
                            width: posterW,
                            height: posterW / 0.7,
                            child: FlyingPoster(film: f, hidden: hidden, slotKey: posterKey('reel', f.key), size: PosterSize.hero),
                          ),
                          const SizedBox(width: 9),
                          VerticalText(right),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.only(top: 12, bottom: 120 + pad.bottom),
                child: Center(
                  child: InkWell(
                    onTap: onBack,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 64),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 20),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            MonoText('Fin del carrete', color: AppColors.cream),
                            SizedBox(height: 2),
                            MonoText('Vuelve a la cartelera ↑', color: AppColors.cream),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
