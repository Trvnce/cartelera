import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../app_model.dart';
import '../filters/filter_state.dart';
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
                child: Padding(
                  padding: EdgeInsets.fromLTRB(16, 64 + pad.top, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.only(bottom: 12),
                        decoration: const BoxDecoration(border: Border(bottom: hairline)),
                        child: Row(
                          children: [
                            const Expanded(child: MonoText('Inicio del carrete', color: AppColors.cream)),
                            MonoText('${capitalize(fmtDate(now))} ${now.year}'),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        plural(films.length, 'película', 'películas').toUpperCase(),
                        style: AppType.tight(45, weight: 600, tracking: -0.04, height: 0.88),
                      ),
                      Container(
                        margin: const EdgeInsets.only(top: 14),
                        padding: const EdgeInsets.only(bottom: 14),
                        decoration: const BoxDecoration(border: Border(bottom: hairline)),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  MonoText(
                                    '${plural(model.visible.length, 'pase', 'pases')} · ${plural(cinemas, 'cine', 'cines')}',
                                  ),
                                  const SizedBox(height: 5),
                                  MonoText(sortLabel(model.filters.sort)),
                                ],
                              ),
                            ),
                            const MonoText('↓', color: AppColors.cream),
                          ],
                        ),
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
                ].join(' · ');
                final right = [
                  '${fmtDayShort(next.start, now)} ${fmtTime(next.start)}',
                  next.cinema,
                  ?versionLabel(next.version),
                  ?fmtPrice(next.priceEur),
                ].join(' · ');
                return Semantics(
                  button: true,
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
                          SizedBox(
                            width: posterW,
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
