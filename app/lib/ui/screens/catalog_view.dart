import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../app_model.dart';
import '../format.dart';
import '../home/film_cell.dart';
import '../motion.dart';
import '../../data/tickets.dart';
import '../slide_route.dart';
import '../theme.dart';
import '../tickets/ticket_add.dart';
import '../tickets/ticket_screen.dart';
import '../widgets/glyphs.dart';
import '../widgets/poster.dart';

/// Margen de un aviso que sale por encima de la barra de pestañas ([lift] = su alto), para no
/// taparla. null = abajo del todo, como siempre.
EdgeInsets? snackMargin(double lift) => lift <= 0 ? null : EdgeInsets.fromLTRB(12, 0, 12, lift + 8);

/// Marca o desmarca una favorita y lo confirma con un aviso que permite deshacer.
void toggleFavoriteWithFeedback(BuildContext context, AppModel model, String key, String title, {double lift = 0}) {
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
      margin: snackMargin(lift),
      duration: const Duration(seconds: 3),
      // Con «Deshacer», Flutter la deja fija salvo persist: false.
      persist: false,
      action: SnackBarAction(label: 'Deshacer', onPressed: () => model.setFavorite(key, wasFav)),
    ),
  );
}

/// Fondo amarillo y texto negro en las entradas próximas (prueba de diseño).
const bool amberTickets = true;

/// Quita una entrada al deslizarla y deja un aviso con «Deshacer»; el archivo solo se
/// borra cuando el aviso se va sin deshacer.
Future<void> removeTicketWithUndo(BuildContext context, AppModel model, Ticket t, {double lift = 0}) async {
  final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
  final taken = model.tickets.byId(t.id);
  if (taken == null) return;
  // La fila desaparece ya; el guardado en disco sigue mientras se enseña el aviso.
  final saved = model.tickets.take(t.id);
  var undone = false;
  final bar = messenger.showSnackBar(
    SnackBar(
      content: Text('Entrada borrada: ${t.title}', maxLines: 2, overflow: TextOverflow.ellipsis),
      behavior: SnackBarBehavior.floating,
      margin: snackMargin(lift),
      duration: const Duration(seconds: 4),
      persist: false,
      action: SnackBarAction(
        label: 'Deshacer',
        onPressed: () {
          undone = true;
          model.tickets.restore(taken);
        },
      ),
    ),
  );
  await saved;
  await bar.closed;
  if (!undone) await model.tickets.forget(taken);
}

/// Favoritas: las películas guardadas que siguen en cartel, por próximo pase, sin filtros.
class FavoritesView extends StatelessWidget {
  const FavoritesView({
    super.key,
    required this.model,
    required this.onOpenFilm,
    required this.bottomPadding,
    this.controller,
    this.onRefresh,
  });

  final AppModel model;

  /// Tirar hacia abajo en lo alto vuelve a leer la cartelera.
  final Future<void> Function()? onRefresh;

  /// Para subir arriba del todo al volver a tocar la pestaña.
  final ScrollController? controller;
  final ValueChanged<String> onOpenFilm;
  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    final films = model.favoriteFilms;
    final now = model.now;
    final tickets = [for (final t in model.tickets.all) if (!t.isPast(now)) t];
    final past = [for (final t in model.tickets.all.reversed) if (t.isPast(now)) t];
    void openTicket(Ticket t) => Navigator.of(context).push(
          SlidePageRoute<void>(builder: (_) => TicketScreen(model: model, ticketId: t.id)),
        );
    return PullToRefresh(
      onRefresh: onRefresh,
      child: CustomScrollView(
        key: const PageStorageKey('favorites'),
        controller: controller,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          // Mis entradas: «+ Añadir» lee un PDF y busca su pase; también se añaden desde la ficha.
          SliverToBoxAdapter(
            child: _SectionBar(
              'Mis entradas',
              tickets.isEmpty ? '' : '${tickets.length}',
              action: '+ Añadir',
              onAction: () => pickAndAddTicket(context, model, gallery: false),
              amber: amberTickets && tickets.isNotEmpty,
            ),
          ),
          if (tickets.isNotEmpty) ...[
            SliverList.builder(
              itemCount: tickets.length,
              itemBuilder: (context, i) => _SwipeToDelete(
                ticket: tickets[i],
                onDelete: () => removeTicketWithUndo(context, model, tickets[i], lift: bottomPadding - 24),
                child: TicketRow(ticket: tickets[i], now: now, amber: amberTickets, onTap: () => openTicket(tickets[i])),
              ),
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
              onLongPress: () => toggleFavoriteWithFeedback(context, model, films[i].key, films[i].title, lift: bottomPadding - 24),
            ),
          ),
          if (past.isNotEmpty) ...[
            SliverToBoxAdapter(child: _SectionBar('Entradas pasadas', '${past.length}')),
            SliverList.builder(
              itemCount: past.length,
              itemBuilder: (context, i) => _SwipeToDelete(
                ticket: past[i],
                onDelete: () => removeTicketWithUndo(context, model, past[i], lift: bottomPadding - 24),
                child: TicketRow(ticket: past[i], now: now, past: true, onTap: () => openTicket(past[i])),
              ),
            ),
          ],
          SliverToBoxAdapter(child: SizedBox(height: bottomPadding)),
        ],
      ),
    );
  }
}

/// Rótulo de sección de la pestaña: nombre a la izquierda y cuántas hay a la derecha.
class _SectionBar extends StatelessWidget {
  const _SectionBar(this.label, this.count, {this.action, this.onAction, this.amber = false});
  final String label;
  final String count;

  /// En amarillo con texto negro, como las entradas que lleva debajo.
  final bool amber;

  /// Botón de texto a la derecha («+ Añadir»).
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: action == null ? 40 : 48, // con botón, sitio para el dedo
      padding: EdgeInsets.only(left: 16, right: action == null ? 16 : 0),
      decoration: BoxDecoration(
        color: amber ? AppColors.amber : null,
        border: Border(bottom: amber ? _amberHairline : hairline),
      ),
      child: Row(
        children: [
          Expanded(
            child: MonoText(
              count.isEmpty || action == null ? label : '$label · $count',
              color: amber ? AppColors.onAmber : AppColors.cream,
            ),
          ),
          if (action == null)
            MonoText(count)
          else
            Pressable(
              key: const ValueKey('ticket-add-file'),
              label: 'Añadir una entrada desde un archivo',
              onTap: onAction,
              child: SizedBox(
                height: 48,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Center(child: MonoText(action!, color: amber ? AppColors.onAmber : AppColors.amber)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Filete entre entradas sobre el fondo amarillo.
const _amberHairline = BorderSide(color: Color(0x33000000));

/// Deslizar una entrada a cualquier lado la borra (con «Deshacer» en el aviso).
class _SwipeToDelete extends StatefulWidget {
  const _SwipeToDelete({required this.ticket, required this.onDelete, required this.child});
  final Ticket ticket;
  final VoidCallback onDelete;
  final Widget child;

  @override
  State<_SwipeToDelete> createState() => _SwipeToDeleteState();
}

class _SwipeToDeleteState extends State<_SwipeToDelete> {
  /// Ya se ha pasado el punto en el que, al soltar, se borra: el rótulo se enciende y vibra.
  final _armed = ValueNotifier<bool>(false);

  @override
  void dispose() {
    _armed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget side(Alignment a) => ValueListenableBuilder<bool>(
          valueListenable: _armed,
          builder: (context, armed, _) => ColoredBox(
            color: armed ? AppColors.error : AppColors.bg,
            child: Align(
              alignment: a,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: MonoText(armed ? 'Suelta para borrar' : 'Borrar', color: armed ? AppColors.bg : AppColors.error),
              ),
            ),
          ),
        );
    return Dismissible(
      key: ValueKey('ticket-swipe-${widget.ticket.id}'),
      background: side(Alignment.centerLeft),
      secondaryBackground: side(Alignment.centerRight),
      onUpdate: (d) {
        if (d.reached == _armed.value) return;
        _armed.value = d.reached;
        HapticFeedback.selectionClick();
      },
      onDismissed: (_) => widget.onDelete(),
      child: Semantics(
        customSemanticsActions: {const CustomSemanticsAction(label: 'Borrar entrada'): widget.onDelete},
        child: widget.child,
      ),
    );
  }
}

/// Fila de una entrada: día y hora a la izquierda, película, cine y sala, las butacas y,
/// a la derecha, una miniatura del código si la entrada lo tiene.
class TicketRow extends StatelessWidget {
  const TicketRow({
    super.key,
    required this.ticket,
    required this.now,
    required this.onTap,
    this.past = false,
    this.amber = false,
  });
  final Ticket ticket;
  final DateTime now;
  final VoidCallback onTap;

  /// Sesión ya pasada: apagada y con la fecha completa.
  final bool past;

  /// Sobre fondo amarillo con texto negro (las próximas).
  final bool amber;

  @override
  Widget build(BuildContext context) {
    final t = ticket;
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15);
    final place = [if (t.cinema.isNotEmpty) t.cinema, ?t.room].join(' · ');
    final seats = [?t.seats, plural(t.count, 'entrada', 'entradas')].join(' · ');
    final day = past ? fmtDate(t.start) : fmtDayShort(t.start, now);
    final onAmber = amber && !past;
    final ink = onAmber ? AppColors.onAmber : (past ? AppColors.muted : AppColors.cream);
    final soft = onAmber ? const Color(0xB3000000) : AppColors.muted;
    final accent = onAmber ? AppColors.onAmber : (past ? AppColors.muted : AppColors.amber);
    final code = past ? null : _previewCode(t);
    return Semantics(
      button: true,
      onTap: onTap,
      label: 'Entrada. ${t.title}. $day ${fmtTime(t.start)}. $place. $seats',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        splashFactory: NoSplash.splashFactory,
        highlightColor: onAmber ? const Color(0x1F000000) : const Color(0x14FFFFFF),
        child: Container(
          constraints: const BoxConstraints(minHeight: 72),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: onAmber ? AppColors.amber : AppColors.bg,
            border: Border(bottom: onAmber ? _amberHairline : hairline),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 84,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MonoText(day, color: accent),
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
                    MonoText(place, color: soft, maxLines: 2),
                    const SizedBox(height: 3),
                    MonoText(seats, color: ink, maxLines: 2),
                  ],
                ),
              ),
              if (code != null) ...[
                const SizedBox(width: 14),
                _CodePreview(code: code, color: ink),
              ] else if (past) ...[
                const SizedBox(width: 10),
                MonoText('→', color: accent),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// El primer código que se puede volver a pintar.
TicketCode? _previewCode(Ticket t) {
  for (final c in t.codes ?? const <TicketCode>[]) {
    if (c.drawable) return c;
  }
  return null;
}

/// Miniatura del código, sin marco y del color del texto (invertida sobre negro): solo
/// es una vista previa. El código de verdad se enseña en la entrada, negro sobre blanco.
class _CodePreview extends StatelessWidget {
  const _CodePreview({required this.code, required this.color});
  final TicketCode code;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final square = code.format == 'qr' || code.format == 'aztec' || code.format == 'datamatrix';
    return ExcludeSemantics(
      child: SizedBox(
        width: square ? 52 : 64,
        height: square ? 52 : 30,
        child: BarcodeWidget(
          barcode: barcodeOf(code.format),
          data: code.value,
          drawText: false,
          color: color,
          backgroundColor: Colors.transparent,
          errorBuilder: (_, _) => const SizedBox.shrink(),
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
      onTap: onTap,
      onLongPress: onLongPress,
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
                      FilmTagLabel(f),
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
