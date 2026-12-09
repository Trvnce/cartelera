import 'package:flutter/material.dart';

import '../app_model.dart';
import '../format.dart';
import '../home/film_cell.dart';
import '../../data/tickets.dart';
import '../theme.dart';
import '../tickets/ticket_add.dart';
import '../tickets/ticket_screen.dart';
import '../widgets/glyphs.dart';
import '../widgets/poster.dart';

/// Marca o desmarca una favorita y lo confirma con un aviso que permite deshacer.
void toggleFavoriteWithFeedback(BuildContext context, AppModel model, String key, String title) {
  final wasFav = model.isFavorite(key);
  model.toggleFavorite(key);
  final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        wasFav ? 'Quitada de favoritas: $title' : 'Guardada en favoritas: $title',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 3),
      // Con «Deshacer», Flutter la deja fija salvo persist: false.
      persist: false,
      action: SnackBarAction(label: 'Deshacer', onPressed: () => model.toggleFavorite(key)),
    ),
  );
}

/// Favoritas: las películas guardadas que siguen en cartel, por próximo pase, sin filtros.
class FavoritesView extends StatelessWidget {
  const FavoritesView({super.key, required this.model, required this.onOpenFilm, required this.bottomPadding});

  final AppModel model;
  final ValueChanged<String> onOpenFilm;
  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    final films = model.favoriteFilms;
    final now = model.now;
    final tickets = [for (final t in model.tickets.all) if (!t.isPast(now)) t];
    final past = [for (final t in model.tickets.all.reversed) if (t.isPast(now)) t];
    void openTicket(Ticket t) => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => TicketScreen(model: model, ticketId: t.id)),
        );
    return CustomScrollView(
      key: const PageStorageKey('favorites'),
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        // Mis entradas: «+ Añadir» lee un PDF y busca su pase; también se añaden desde la ficha.
        SliverToBoxAdapter(
          child: _SectionBar(
            'Mis entradas',
            tickets.isEmpty ? '' : '${tickets.length}',
            action: '+ Añadir',
            onAction: () => pickAndAddTicket(context, model, gallery: false),
          ),
        ),
        if (tickets.isNotEmpty) ...[
          SliverList.builder(
            itemCount: tickets.length,
            itemBuilder: (context, i) => TicketRow(ticket: tickets[i], now: now, onTap: () => openTicket(tickets[i])),
          ),
        ],
        SliverToBoxAdapter(child: _SectionBar('Favoritas · por próximo pase', '${films.length}')),
        if (films.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 60, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'AÚN NO HAS GUARDADO NINGUNA',
                    style: AppType.tight(28, weight: 600, tracking: -0.03, height: 0.95),
                  ),
                  const SizedBox(height: 14),
                  const MonoText(
                    'Guárdala desde su ficha o mantén pulsado su cartel en Películas. '
                    'Cuando deja de estar en cartel, desaparece de aquí sola.',
                    maxLines: 5,
                  ),
                ],
              ),
            ),
          ),
        SliverList.builder(
          itemCount: films.length,
          itemBuilder: (context, i) => _FavoriteRow(
            film: films[i],
            now: now,
            onTap: () => onOpenFilm(films[i].key),
            onLongPress: () => toggleFavoriteWithFeedback(context, model, films[i].key, films[i].title),
          ),
        ),
        if (past.isNotEmpty) ...[
          SliverToBoxAdapter(child: _SectionBar('Entradas pasadas', '${past.length}')),
          SliverList.builder(
            itemCount: past.length,
            itemBuilder: (context, i) => TicketRow(ticket: past[i], now: now, past: true, onTap: () => openTicket(past[i])),
          ),
        ],
        SliverToBoxAdapter(child: SizedBox(height: bottomPadding)),
      ],
    );
  }
}

/// Rótulo de sección de la pestaña: nombre a la izquierda y cuántas hay a la derecha.
class _SectionBar extends StatelessWidget {
  const _SectionBar(this.label, this.count, {this.action, this.onAction});
  final String label;
  final String count;

  /// Botón de texto a la derecha («+ Añadir»).
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 40,
      padding: EdgeInsets.only(left: 16, right: action == null ? 16 : 0),
      decoration: const BoxDecoration(border: Border(bottom: hairline)),
      child: Row(
        children: [
          Expanded(child: MonoText(count.isEmpty || action == null ? label : '$label · $count', color: AppColors.cream)),
          if (action == null)
            MonoText(count)
          else
            Semantics(
              button: true,
              label: 'Añadir una entrada desde un archivo',
              excludeSemantics: true,
              child: GestureDetector(
                key: const ValueKey('ticket-add-file'),
                behavior: HitTestBehavior.opaque,
                onTap: onAction,
                child: SizedBox(
                  height: 40,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Center(child: MonoText(action!, color: AppColors.amber)),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Fila de una entrada: día y hora a la izquierda, película, cine y sala, y las butacas.
class TicketRow extends StatelessWidget {
  const TicketRow({super.key, required this.ticket, required this.now, required this.onTap, this.past = false});
  final Ticket ticket;
  final DateTime now;
  final VoidCallback onTap;

  /// Sesión ya pasada: apagada y con la fecha completa.
  final bool past;

  @override
  Widget build(BuildContext context) {
    final t = ticket;
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15);
    final place = [if (t.cinema.isNotEmpty) t.cinema, ?t.room].join(' · ');
    final seats = [?t.seats, plural(t.count, 'entrada', 'entradas')].join(' · ');
    final day = past ? fmtDate(t.start) : fmtDayShort(t.start, now);
    final ink = past ? AppColors.muted : AppColors.cream;
    return Semantics(
      button: true,
      label: 'Entrada. ${t.title}. $day ${fmtTime(t.start)}. $place. $seats',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        splashFactory: NoSplash.splashFactory,
        highlightColor: const Color(0x14FFFFFF),
        child: Container(
          constraints: const BoxConstraints(minHeight: 72),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: const BoxDecoration(border: Border(bottom: hairline)),
          child: Row(
            children: [
              SizedBox(
                width: 84,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MonoText(day, color: past ? AppColors.muted : AppColors.amber),
                    const SizedBox(height: 6),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        fmtTime(t.start),
                        textScaler: scaler,
                        style: AppType.tight(29, weight: 600, tracking: -0.035, height: 0.85, color: ink),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.title.toUpperCase(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textScaler: scaler,
                      style: AppType.tight(19, weight: 600, tracking: -0.025, height: 0.95, color: ink),
                    ),
                    const SizedBox(height: 5),
                    MonoText(place, maxLines: 2),
                    const SizedBox(height: 3),
                    MonoText(seats, color: ink, maxLines: 2),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              MonoText('→', color: past ? AppColors.muted : AppColors.amber),
            ],
          ),
        ),
      ),
    );
  }
}

class _FavoriteRow extends StatelessWidget {
  const _FavoriteRow({required this.film, required this.now, required this.onTap, required this.onLongPress});
  final Film film;
  final DateTime now;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final f = film;
    final next = f.next;
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15);
    final dy = directorYear(f);
    return Semantics(
      button: true,
      label: '${f.title}. ${fmtWhen(next.start, now)}. ${next.cinema}',
      onLongPressHint: 'Quitar de favoritas',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        splashFactory: NoSplash.splashFactory,
        highlightColor: const Color(0x14FFFFFF),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: const BoxDecoration(border: Border(bottom: hairline)),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 84,
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: AspectRatio(
                      aspectRatio: 0.7,
                      child: ColoredBox(
                        color: AppColors.surfaceHigh,
                        child: Poster(
                          url: f.poster,
                          fallbackUrl: f.posterAlt,
                          title: f.title,
                          cacheWidth: PosterSize.thumb.cache,
                          tmdbWidth: PosterSize.thumb.tmdb,
                          compact: true,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      MonoText(filmTag(f)),
                      const SizedBox(height: 5),
                      Text(
                        f.title.toUpperCase(),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        textScaler: scaler,
                        style: AppType.tight(21, weight: 600, tracking: -0.025, height: 0.95),
                      ),
                      if (dy.isNotEmpty) ...[const SizedBox(height: 5), MonoText(dy)],
                      const Spacer(),
                      const SizedBox(height: 10),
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
                      const SizedBox(height: 5),
                      MonoText(next.cinema),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
