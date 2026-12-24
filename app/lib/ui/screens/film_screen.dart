import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/model.dart';
import '../app_model.dart';
import '../flight.dart';
import '../format.dart';
import '../slide_route.dart';
import '../theme.dart';
import '../tickets/ticket_drawer.dart';
import '../tickets/ticket_screen.dart';
import '../widgets/glyphs.dart';
import '../widgets/open_url.dart';
import '../widgets/poster.dart';
import 'alerts_screen.dart' show showPermissionDenied;
import 'catalog_view.dart' show toggleFavoriteWithFeedback;

/// Ficha de una película: cartel grande con los datos en los márgenes, el título debajo,
/// año · duración · tráiler, la ficha técnica y todas sus sesiones por cine.
class FilmScreen extends StatefulWidget {
  const FilmScreen({
    super.key,
    required this.model,
    required this.filmKey,
    required this.animation,
    this.from,
    this.locate,
    this.hidden,
    this.session,
    this.poster,
  });

  final AppModel model;
  final String filmKey;

  /// Animación de la ruta: 920 ms al abrir, 460 al cerrar.
  final Animation<double> animation;

  /// Cartel de la tarjeta de la que sale (null: entra desde abajo, sin vuelo).
  final FlightInfo? from;

  /// Dónde está ahora esa tarjeta, para volver a ella al cerrar.
  final FlightLocator? locate;

  /// Película cuyo cartel se apaga en la lista mientras vuela.
  final ValueNotifier<String?>? hidden;

  /// Pase que se trae ya elegido (al abrir la ficha desde la Agenda).
  final Session? session;

  /// La imagen de la tarjeta de la que sale. La tarjeta agrupa solo los pases que dejan
  /// ver los filtros y la ficha todos: el primero puede ser de otro cine con otra imagen
  /// (y otro formato), y el cartel cambiaría en pleno vuelo.
  final ({String? url, String? alt})? poster;

  static const openMs = 920.0;
  static const closeMs = 460.0;

  static Route<void> route({
    required AppModel model,
    required String filmKey,
    FlightInfo? from,
    FlightLocator? locate,
    ValueNotifier<String?>? hidden,
    Session? session,
    ({String? url, String? alt})? poster,
  }) {
    final reduce = WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations;
    return PageRouteBuilder<void>(
      settings: RouteSettings(name: 'film:$filmKey'), // para no apilar dos veces la misma
      opaque: false,
      transitionDuration: Duration(milliseconds: reduce ? 1 : openMs.round()),
      reverseTransitionDuration: Duration(milliseconds: reduce ? 1 : closeMs.round()),
      pageBuilder: (context, animation, _) =>
          FilmScreen(
            model: model,
            filmKey: filmKey,
            animation: animation,
            from: from,
            locate: locate,
            hidden: hidden,
            session: session,
            poster: poster,
          ),
    );
  }

  @override
  State<FilmScreen> createState() => _FilmScreenState();
}

/// Plan del vuelo de vuelta (se decide al empezar a cerrar).
class _ClosePlan {
  _ClosePlan(this.from, this.to, this.clipTop, this.clipBottom, this.far, this.fallback);
  final Rect from;
  final Rect to;
  final double clipTop;
  final double clipBottom;
  final bool far;

  /// Sin tarjeta a la que volver: el cartel se apaga encogiendo un poco.
  final bool fallback;
}

class _FilmScreenState extends State<FilmScreen> with TickerProviderStateMixin {
  final _scroll = ScrollController();
  final _slotKey = GlobalKey();
  final _sessionsKey = GlobalKey();
  final _drawerKey = GlobalKey<TicketDrawerState>();

  Film? _film;
  int? _sel;
  bool _closing = false;
  _ClosePlan? _close;
  ({Rect rect, double clipTop, double clipBottom, bool far})? _open;

  // Arrastre hacia abajo para cerrar.
  final _pull = ValueNotifier<double>(0);
  DateTime? _pullStart;
  late final _pullBack = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));
  double _pullFrom = 0;

  Animation<double> get _a => widget.animation;

  @override
  void initState() {
    super.initState();
    _a.addStatusListener(_onStatus);
    _pullBack.addListener(() => _pull.value = _pullFrom * (1 - Curves2.spring.transform(_pullBack.value)));
  }

  @override
  void dispose() {
    _a.removeStatusListener(_onStatus);
    _scroll.dispose();
    _pull.dispose();
    _pullBack.dispose();
    super.dispose();
  }

  void _onStatus(AnimationStatus s) {
    switch (s) {
      case AnimationStatus.completed:
        if (widget.hidden?.value == widget.filmKey) widget.hidden!.value = null;
        if (mounted) setState(() {});
      case AnimationStatus.reverse:
        if (!_closing) _beginClose();
      case AnimationStatus.dismissed:
        if (widget.hidden?.value == widget.filmKey) widget.hidden!.value = null;
      case AnimationStatus.forward:
        break;
    }
  }

  Rect? _slotRect() {
    final box = _slotKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & Size(box.size.width * _pullScale, box.size.height * _pullScale);
  }

  double get _pullK {
    final d = _pull.value;
    return d / (1 + d / 900);
  }

  double get _pullScale => 1 - _pullK / 2600;

  void _beginClose() {
    final from = _slotRect();
    final dest = widget.locate?.call();
    setState(() {
      _closing = true;
      if (from == null) {
        _close = null;
      } else if (dest == null) {
        _close = _ClosePlan(from, from, 0, 0, false, true);
      } else {
        final p = planFlight(dest, from);
        _close = _ClosePlan(from, p.rect, p.clipTop, p.clipBottom, p.far, false);
        if (!p.far) widget.hidden?.value = widget.filmKey;
      }
    });
  }

  // ── Arrastre para cerrar ─────────────────────────────────────────────────────────

  void _pullBy(double dy) {
    if (_closing) return;
    _pullBack.stop();
    if (_pull.value == 0 && dy > 0) _pullStart = DateTime.now();
    _pull.value = math.max(0, _pull.value + dy);
  }

  void _pullEnd() {
    final d = _pull.value;
    if (d <= 0 || _closing) return;
    final ms = DateTime.now().difference(_pullStart ?? DateTime.now()).inMilliseconds;
    if (d > 110 || (d > 30 && ms < 260)) {
      Navigator.of(context).maybePop();
      return;
    }
    _pullFrom = d;
    _pullBack.forward(from: 0);
  }

  bool _onScrollNote(ScrollNotification n) {
    if (n.depth != 0) return false;
    if (n is OverscrollNotification && n.dragDetails != null && n.overscroll < 0) {
      _pullBy(-n.overscroll);
    } else if (n is ScrollUpdateNotification && n.dragDetails != null && _pull.value > 0 && (n.scrollDelta ?? 0) > 0) {
      _pullBy(-(n.scrollDelta ?? 0));
    } else if (n is ScrollEndNotification) {
      _pullEnd();
    }
    return false;
  }

  // ── Acciones ─────────────────────────────────────────────────────────────────────

  Future<void> _toggleAlert(Film film) async {
    final model = widget.model;
    HapticFeedback.lightImpact();
    final watching = model.isFilmWatched(widget.filmKey);
    final granted = await model.toggleFilmAlert(widget.filmKey, film.title);
    if (!mounted) return;
    if (!granted) return showPermissionDenied(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            watching
                ? 'Ya no te avisaremos de ${film.title}'
                : 'Te avisaremos cuando ${film.title} llegue a un cine',
          ),
          persist: false,
          action: SnackBarAction(label: 'Deshacer', onPressed: () => model.toggleFilmAlert(widget.filmKey, film.title)),
        ),
      );
  }

  void _tickets(Film film) {
    final i = _sel;
    if (i == null || i >= film.sessions.length) return _scrollToSessions();
    final s = film.sessions[i];
    final url = [s.ticketUrl, s.infoUrl].firstWhere((u) => u != null && u.trim().isNotEmpty, orElse: () => null);
    if (url == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Este pase no tiene venta ni ficha en la web del cine')));
      return;
    }
    openUrl(context, url);
  }

  void _scrollToSessions() {
    final box = _sessionsKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !_scroll.hasClients) return;
    final top = MediaQuery.paddingOf(context).top + 56;
    final y = box.localToGlobal(Offset.zero).dy;
    final target = (_scroll.offset + y - top - 6).clamp(0.0, _scroll.position.maxScrollExtent);
    if ((target - _scroll.offset).abs() < 8) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(target);
    } else {
      _scroll.animateTo(target, duration: const Duration(milliseconds: 560), curve: Curves.easeOutCubic);
    }
  }

  // ── Tiempos ──────────────────────────────────────────────────────────────────────

  double get _openMs => _a.value * FilmScreen.openMs;
  double get _closeMs => (1 - _a.value) * FilmScreen.closeMs;

  /// Opacidad de lo que no es el cartel al cerrar: se va en 160 ms.
  double get _closeFade => 1 - Curves.easeIn.transform(phase(_closeMs, 0, 160));

  double _rise(int i) => Curves2.spring.transform(phase(_openMs, 90 + math.min(i, 7) * 38, 560));

  // ── Pintado ──────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.model,
      builder: (context, _) {
        final all = widget.model.sessionsOfFilm(widget.filmKey);
        if (all.isNotEmpty) _film = widget.model.decorate(Film(widget.filmKey, all));
        final film = _film;
        if (film == null) return _gone(context);
        _pickInitial(film);
        return LayoutBuilder(builder: (context, c) => _page(context, c.biggest, film));
      },
    );
  }

  ({String? url, String? alt}) _posterOf(Film film) {
    final p = widget.poster;
    return p != null && p.url != null ? p : (url: film.poster, alt: film.posterAlt);
  }

  bool _picked = false;

  /// La primera vez, elige el pase con el que se ha abierto la ficha (si sigue ahí).
  void _pickInitial(Film film) {
    if (_picked) return;
    _picked = true;
    final want = widget.session;
    if (want == null) return;
    final i = film.sessions.indexWhere((s) => s.cinema == want.cinema && s.start == want.start && s.room == want.room);
    if (i >= 0) _sel = i;
  }

  Widget _gone(BuildContext context) => Scaffold(
    backgroundColor: AppColors.bg,
    body: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _BackButton(onTap: () => Navigator.of(context).maybePop()),
          const Padding(
            padding: EdgeInsets.all(16),
            child: MonoText('Ya no quedan pases de esta película.', maxLines: 3),
          ),
        ],
      ),
    ),
  );

  Widget _page(BuildContext context, Size size, Film film) {
    final pad = MediaQuery.paddingOf(context);
    final model = widget.model;
    final now = model.now;
    final posterW = math.min(size.width - 84, 420.0);
    final posterH = posterW / 0.7;
    final heroRect = Rect.fromLTWH((size.width - posterW) / 2, pad.top + 56 + 6, posterW, posterH);
    if (widget.from != null && _open == null) {
      // Al abrir, el cartel sale siempre de su tarjeta, esté a la distancia que esté: si
      // se acortaba el viaje, la tarjeta se apagaba y aparecía otro cartel más arriba (el
      // salto). Solo si la tarjeta está casi entera tapada sale de debajo con un fundido,
      // y entonces la tarjeta no se apaga.
      final o = planFlight(widget.from!, heroRect, maxTravel: double.infinity);
      _open = o;
      if (o.far) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (widget.hidden?.value == widget.filmKey) widget.hidden!.value = null;
        });
      }
    }
    final ctaH = 12 + 64 + 16 + pad.bottom + TicketDrawer.handleH;
    final fav = model.isFavorite(widget.filmKey);
    // El pase elegido; sin elegir, la píldora lleva a las sesiones en lugar de proponer uno.
    final picked = _sel != null && _sel! < film.sessions.length ? film.sessions[_sel!] : null;
    // Si el pase elegido ya tiene entrada guardada, la píldora la enseña en vez de vender.
    final pickedTicket = picked == null ? null : model.tickets.forSession(picked);

    final blocks = <Widget>[
      Text(
        film.title.toUpperCase(),
        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15),
        style: AppType.tight(45, weight: 600, tracking: -0.04, height: 0.88),
      ),
      if (film.inWatchlist || film.watched)
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: _Marks(film: film),
        ),
      Padding(
        padding: const EdgeInsets.only(top: 18),
        child: _FactCells(film: film),
      ),
      ?_RatingCells.maybe(film),
      ?_synopsis(film),
      ?_tech(film),
      _sessionsHeader(film),
      for (final g in _groups(film))
        _CinemaGroup(
          name: g.$1,
          sessions: g.$2,
          film: film,
          now: now,
          selected: _sel,
          hasTicket: (s) => model.tickets.forSession(s) != null,
          onSelect: (i) => setState(() => _sel = _sel == i ? null : i),
        ),
    ];

    final vLeft = [
      if (film.director != null && film.director!.trim().isNotEmpty) film.director!.trim(),
      if (film.year != null) '${film.year}',
      if (film.durationMin != null) '${film.durationMin} min',
    ];
    final versions = film.versions.map(versionLabel).whereType<String>();
    final vRight = [
      if (versions.isNotEmpty) versions.join(' · '),
      plural(film.cinemas.length, 'cine', 'cines'),
      plural(film.sessions.length, 'pase', 'pases'),
    ];

    final content = SingleChildScrollView(
      controller: _scroll,
      physics: const ClampingScrollPhysics(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: pad.top + 56 + 6),
          SizedBox(
            height: posterH,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _Fade(listenable: _a, value: _chromeOpacity, child: VerticalText(vLeft, upwards: true)),
                const SizedBox(width: 10),
                // Alto fijo: dentro de la fila el alto llega suelto y un cartel que no es
                // vertical (un fotograma apaisado, uno cuadrado) se encogía a su formato y
                // aparecía centrado más abajo al terminar el vuelo (el salto). Así ocupa
                // exactamente el hueco al que vuela, recortado como en la tarjeta.
                SizedBox(
                  width: posterW,
                  height: posterH,
                  child: AnimatedBuilder(
                    animation: _a,
                    builder: (context, child) => Opacity(opacity: _flying ? 0 : 1, child: child),
                    child: ColoredBox(
                      key: _slotKey,
                      color: AppColors.surfaceHigh,
                      child: Poster(
                        url: _posterOf(film).url,
                        fallbackUrl: _posterOf(film).alt,
                        title: film.title,
                        cacheWidth: PosterSize.hero.cache,
                        tmdbWidth: PosterSize.hero.tmdb,
                        preview: PosterSize.grid,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                _Fade(listenable: _a, value: _chromeOpacity, child: VerticalText(vRight)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 22, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < blocks.length; i++)
                  AnimatedBuilder(
                    animation: _a,
                    builder: (context, child) {
                      if (_closing) return Opacity(opacity: _closeFade, child: child);
                      final c = _rise(i);
                      return Opacity(
                        opacity: c.clamp(0.0, 1.0),
                        child: Transform.translate(offset: Offset(0, 46 * (1 - c)), child: child),
                      );
                    },
                    child: blocks[i],
                  ),
              ],
            ),
          ),
          SizedBox(height: ctaH + 22),
        ],
      ),
    );

    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          // Fondo.
          Positioned.fill(
            child: AnimatedBuilder(
              animation: Listenable.merge([_a, _pull]),
              builder: (context, _) {
                final base = _closing
                    ? 1 - Curves.easeIn.transform(phase(_closeMs, 60, FilmScreen.closeMs * 0.8))
                    : Curves.easeOut.transform(phase(_openMs, 0, 260));
                final pull = math.max(0.25, 1 - _pullK / 420);
                return ColoredBox(color: AppColors.bg.withValues(alpha: (base * pull).clamp(0.0, 1.0)));
              },
            ),
          ),
          // Contenido (sigue al dedo al arrastrar para cerrar).
          Positioned.fill(
            child: NotificationListener<ScrollNotification>(
              onNotification: _onScrollNote,
              child: ValueListenableBuilder<double>(
                valueListenable: _pull,
                builder: (context, _, child) => Transform(
                  alignment: Alignment.topCenter,
                  transform: Matrix4.translationValues(0, _pullK, 0)..scaleByDouble(_pullScale, _pullScale, 1, 1),
                  child: child,
                ),
                child: content,
              ),
            ),
          ),
          // Cartel en vuelo.
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(animation: _a, builder: (context, _) => _flight(film, heroRect)),
            ),
          ),
          // Barra de arriba.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: pad.top + 56,
            child: _Fade(
              listenable: _a,
              value: _chromeOpacity,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragUpdate: (d) => _pullBy(d.delta.dy),
                onVerticalDragEnd: (_) => _pullEnd(),
                child: Container(
                  // Filete bajo la barra, como el de la cabecera de la cartelera.
                  decoration: const BoxDecoration(
                    color: AppColors.bg,
                    border: Border(bottom: hairline),
                  ),
                  padding: EdgeInsets.only(top: pad.top, left: 6, right: 4),
                  child: Row(
                    children: [
                      _BackButton(onTap: () => Navigator.of(context).maybePop()),
                      const Spacer(),
                      Semantics(
                        button: true,
                        label: 'Añadir mi entrada de esta película',
                        excludeSemantics: true,
                        child: GestureDetector(
                          key: const ValueKey('ticket-add'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _drawerKey.currentState?.toggle(),
                          child: const SizedBox(
                            width: 48,
                            height: 48,
                            child: Center(child: GlyphIcon(Glyph.plus, size: 22)),
                          ),
                        ),
                      ),
                      Semantics(
                        button: true,
                        selected: fav,
                        label: fav ? 'Quitar de favoritas' : 'Guardar en favoritas',
                        excludeSemantics: true,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            HapticFeedback.lightImpact();
                            toggleFavoriteWithFeedback(context, model, widget.filmKey, film.title);
                          },
                          child: SizedBox(
                            width: 48,
                            height: 48,
                            child: Center(
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 180),
                                transitionBuilder: (child, a) => ScaleTransition(
                                  scale: Tween(begin: 0.6, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves2.pop)),
                                  child: FadeTransition(opacity: a, child: child),
                                ),
                                child: GlyphIcon(
                                  fav ? Glyph.heartFilled : Glyph.heart,
                                  key: ValueKey(fav),
                                  size: 22,
                                  color: fav ? AppColors.amber : AppColors.cream,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // Pie: Entradas y Avísame.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: AnimatedBuilder(
              animation: Listenable.merge([_a, _pull]),
              builder: (context, child) {
                if (_closing) {
                  return Opacity(
                    opacity: _closeFade,
                    child: Transform.translate(offset: Offset(0, _pullK * 0.6), child: child),
                  );
                }
                // Sin pasarse hacia arriba: el muelle rebota un poco y, al subir de más,
                // asomaba una línea del contenido por debajo del pie.
                final c = math.min(1.0, Curves2.spring.transform(phase(_openMs, 220, 600)));
                return Transform.translate(offset: Offset(0, 110 * (1 - c) + _pullK * 0.6), child: child);
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TicketDrawer(
                    key: _drawerKey,
                    model: model,
                    film: film,
                    preselected: picked,
                    maxHeight: size.height * 0.5,
                  ),
                  Container(
                decoration: const BoxDecoration(
                  color: AppColors.bg,
                  border: Border(top: hairline),
                ),
                padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + pad.bottom),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        button: true,
                        label: picked == null
                            ? 'Elegir pase: ir a las sesiones'
                            : pickedTicket != null
                            ? 'Ver mi entrada: ${fmtDayShort(picked.start, now)} ${fmtTime(picked.start)}, ${picked.cinema}'
                            : 'Comprar entradas: ${fmtDayShort(picked.start, now)} ${fmtTime(picked.start)}, ${picked.cinema}',
                        excludeSemantics: true,
                        child: GestureDetector(
                          onTap: pickedTicket == null
                              ? () => _tickets(film)
                              : () => Navigator.of(context).push(
                                  SlidePageRoute<void>(
                                    builder: (_) => TicketScreen(model: model, ticketId: pickedTicket.id, linkToFilm: false),
                                  ),
                                ),
                          child: Container(
                            height: 64,
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            decoration: const ShapeDecoration(color: AppColors.amber, shape: StadiumBorder()),
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 220),
                              switchInCurve: Curves.easeOutCubic,
                              switchOutCurve: Curves.easeInCubic,
                              transitionBuilder: (child, a) => FadeTransition(
                                opacity: a,
                                child: SlideTransition(
                                  position: Tween(begin: const Offset(0, 0.25), end: Offset.zero).animate(a),
                                  child: child,
                                ),
                              ),
                              layoutBuilder: (current, previous) =>
                                  Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
                              child: Column(
                                // Cambia de contenido con el pase elegido (o al quitarlo).
                                key: ValueKey(picked == null ? -1 : (pickedTicket != null ? -2 - _sel! : _sel)),
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // En móviles estrechos (360) encoge antes que cortarse.
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      picked == null
                                          ? 'ELIGE UN PASE ↓'
                                          : pickedTicket != null
                                          ? 'VER MI ENTRADA →'
                                          : 'COMPRAR ENTRADAS →',
                                      textScaler: TextScaler.noScaling,
                                      maxLines: 1,
                                      style: AppType.tight(19, weight: 700, tracking: -0.02, color: AppColors.onAmber),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  MonoText(
                                    picked == null
                                        ? '${plural(film.sessions.length, 'pase', 'pases')} · '
                                              '${plural(film.cinemas.length, 'cine', 'cines')}'
                                        : [
                                            '${fmtDayShort(picked.start, now)} ${fmtTime(picked.start)}',
                                            picked.cinema,
                                            ?fmtPrice(picked.priceEur),
                                          ].join(' · '),
                                    color: AppColors.onAmber,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (AppModel.alertsSupported) ...[
                      const SizedBox(width: 10),
                      _Bell(on: model.isFilmWatched(widget.filmKey), onTap: () => _toggleAlert(film)),
                    ],
                  ],
                ),
              ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  bool get _flying {
    if (_closing) return true;
    return _openMs < 620 && _a.status != AnimationStatus.completed;
  }

  double _chromeOpacity() {
    if (_closing) return _closeFade;
    return Curves.easeOut.transform(phase(_openMs, 120, 320));
  }

  /// El cartel que vuela entre la tarjeta y la ficha.
  Widget _flight(Film film, Rect hero) {
    if (!_flying) return const SizedBox.shrink();
    Rect rect;
    double ct = 0, cb = 0, opacity = 1, scale = 1;
    if (_closing) {
      final p = _close;
      if (p == null) return const SizedBox.shrink();
      if (p.fallback) {
        final t = phase(_closeMs, 0, 240);
        rect = p.from;
        opacity = 1 - Curves.easeIn.transform(t);
        scale = 1 - 0.08 * Curves.easeIn.transform(t);
      } else if (p.far) {
        final t = phase(_closeMs, 0, 340);
        rect = Rect.lerp(p.from, p.to, Curves2.back.transform(t))!;
        opacity = t < 0.45 ? 1 : 1 - (t - 0.45) / 0.55;
      } else {
        final t = Curves2.back.transform(phase(_closeMs, 0, FilmScreen.closeMs));
        rect = Rect.lerp(p.from, p.to, t)!;
        ct = lerpDouble(0, p.clipTop, t)!;
        cb = lerpDouble(0, p.clipBottom, t)!;
      }
    } else {
      final f = Curves2.spring.transform(phase(_openMs, 0, 620));
      final o = _open;
      if (o == null) {
        // Sin tarjeta de origen: sube 60 px y crece desde el 90 %.
        rect = hero.shift(Offset(0, 60 * (1 - f)));
        scale = 0.9 + 0.1 * f;
        opacity = phase(_openMs, 0, 300);
      } else {
        rect = Rect.lerp(o.rect, hero, f)!;
        ct = lerpDouble(o.clipTop, 0, f)!;
        cb = lerpDouble(o.clipBottom, 0, f)!;
        if (o.far) opacity = Curves.easeOut.transform(phase(_openMs, 0, 200));
      }
    }
    return Stack(
      children: [
        Positioned.fromRect(
          rect: rect,
          child: Opacity(
            opacity: opacity.clamp(0.0, 1.0),
            child: Transform.scale(
              scale: scale,
              child: ClipRect(
                clipper: _InsetClipper(ct, cb),
                child: ColoredBox(
                  color: AppColors.surfaceHigh,
                  child: Poster(
                    url: _posterOf(film).url,
                    fallbackUrl: _posterOf(film).alt,
                    title: film.title,
                    cacheWidth: PosterSize.hero.cache,
                    tmdbWidth: PosterSize.hero.tmdb,
                    preview: PosterSize.grid,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Ficha técnica: lo que se sabe (programa, etiquetas, versiones, nota común).
  Widget? _synopsis(Film film) {
    final text = film.meta?.overview;
    if (text == null || text.isEmpty) return null;
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Text(text, style: AppType.body(16, height: 1.36, color: AppColors.prose)),
    );
  }

  Widget? _tech(Film film) {
    final notes = <String>{
      for (final s in film.sessions)
        if (s.note != null && s.note!.trim().isNotEmpty) s.note!.trim(),
    };
    final common = notes.length == 1 && film.sessions.every((s) => s.note?.trim() == notes.first) ? notes.first : null;
    final m = film.meta;
    final original = m?.originalTitle;
    final rows = <(String, String)>[
      if (original != null && normTitle(original) != normTitle(film.title)) ('Original', original),
      if (m != null && m.cast.isNotEmpty) ('Reparto', m.cast.take(4).join(', ')),
      if (m != null && m.genres.isNotEmpty) ('Género', m.genres.take(3).join(', ')),
      if (m != null && m.countries.isNotEmpty) ('País', m.countries.take(3).join(', ')),
      if (film.cycles.isNotEmpty) ('Programa', film.cycles.join(' · ')),
      if (film.specialTags.isNotEmpty) ('Pase', film.specialTags.map(capitalize).join(' · ')),
      if (film.versions.isNotEmpty) ('Versión', film.versions.map(versionLabel).whereType<String>().join(' · ')),
      ?(common == null ? null : ('Nota', common)),
    ];
    if (rows.isEmpty) return null;
    return Padding(
      padding: const EdgeInsets.only(top: 22, bottom: 22),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : 9),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  SizedBox(width: 84, child: MonoText(rows[i].$1)),
                  Expanded(child: Text(rows[i].$2, style: AppType.body(14, height: 1.3))),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _sessionsHeader(Film film) => Container(
    key: _sessionsKey,
    margin: const EdgeInsets.only(top: 22),
    padding: const EdgeInsets.only(top: 14, bottom: 11),
    decoration: const BoxDecoration(border: Border(top: hairline)),
    child: Row(
      children: [
        const Expanded(child: MonoText('Sesiones', color: AppColors.cream)),
        MonoText('${plural(film.sessions.length, 'pase', 'pases')} · ${plural(film.cinemas.length, 'cine', 'cines')}'),
      ],
    ),
  );

  /// Sesiones por cine, en el orden de su primer pase. Cada una con su índice en la película.
  List<(String, List<int>)> _groups(Film film) {
    final map = <String, List<int>>{};
    for (var i = 0; i < film.sessions.length; i++) {
      (map[film.sessions[i].cinema] ??= []).add(i);
    }
    return [for (final e in map.entries) (e.key, e.value)];
  }
}

/// Opacidad que depende de la animación de la ruta.
class _Fade extends StatelessWidget {
  const _Fade({required this.listenable, required this.value, required this.child});
  final Listenable listenable;
  final double Function() value;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: listenable,
    builder: (context, child) => Opacity(opacity: value().clamp(0.0, 1.0), child: child),
    child: child,
  );
}

class _InsetClipper extends CustomClipper<Rect> {
  _InsetClipper(this.top, this.bottom);
  final double top;
  final double bottom;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(0, size.height * top, size.width, size.height * (1 - bottom));

  @override
  bool shouldReclip(_InsetClipper old) => old.top != top || old.bottom != bottom;
}

class _BackButton extends StatelessWidget {
  const _BackButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Volver a la cartelera',
      excludeSemantics: true,
      child: Tooltip(
        message: 'Atrás',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            height: 44,
            child: Padding(
              padding: const EdgeInsets.only(left: 6, right: 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const GlyphIcon(Glyph.chevronLeft, size: 18, stroke: 1.9),
                  const SizedBox(width: 6),
                  Text(
                    'CARTELERA',
                    textScaler: TextScaler.noScaling,
                    style: AppType.tight(15, weight: 600, tracking: -0.01),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Año · Duración · Tráiler, en celdas con filetes.
class _FactCells extends StatelessWidget {
  const _FactCells({required this.film});
  final Film film;

  @override
  Widget build(BuildContext context) {
    final f = film;
    final q = Uri.encodeQueryComponent('${f.title} ${f.year ?? ''} tráiler'.trim());
    final key = f.meta?.trailerKey;
    final trailer = key != null
        ? 'https://www.youtube.com/watch?v=$key'
        : 'https://www.youtube.com/results?search_query=$q';
    return Container(
      decoration: const BoxDecoration(
        border: Border(top: hairline, bottom: hairline),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _cell('Año', Text(f.year == null ? '—' : '${f.year}', style: _value), first: true),
            _cell('Duración', Text(f.durationMin == null ? '—' : '${f.durationMin} min', style: _value)),
            _cell(
              'Tráiler',
              Row(
                children: [
                  const GlyphIcon(Glyph.play, size: 13),
                  const SizedBox(width: 6),
                  Text('Ver', style: _value),
                ],
              ),
              onTap: () => openUrl(context, trailer),
            ),
          ],
        ),
      ),
    );
  }

  static final _value = AppType.tight(21, weight: 600, tracking: -0.03);

  Widget _cell(String label, Widget value, {bool first = false, VoidCallback? onTap}) {
    final body = Container(
      padding: EdgeInsets.fromLTRB(first ? 0 : 10, 11, 4, 12),
      decoration: BoxDecoration(border: Border(left: first ? BorderSide.none : hairline)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MonoText(label),
          const SizedBox(height: 7),
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: value),
        ],
      ),
    );
    return Expanded(
      child: onTap == null
          ? body
          : Semantics(
              button: true,
              label: 'Buscar el tráiler',
              excludeSemantics: true,
              child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: body),
            ),
    );
  }
}

/// «En tu watchlist» (con los tres puntos de Letterboxd) y «Vista».
class _Marks extends StatelessWidget {
  const _Marks({required this.film});
  final Film film;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 16,
      runSpacing: 6,
      children: [
        if (film.inWatchlist)
          const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              LetterboxdMark(),
              SizedBox(width: 8),
              MonoText('En tu watchlist', color: AppColors.cream),
            ],
          ),
        if (film.watched)
          const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              GlyphIcon(Glyph.check, size: 12, color: AppColors.cream),
              SizedBox(width: 6),
              MonoText('Vista', color: AppColors.cream),
            ],
          ),
      ],
    );
  }
}

/// Notas de TMDB (sobre 10) y Letterboxd (sobre 5), en celdas como las de arriba. Cada una
/// abre su ficha. Sin notas, no se pinta.
class _RatingCells extends StatelessWidget {
  const _RatingCells._(this.cells);
  final List<({String label, double value, int scale, String url})> cells;

  static Widget? maybe(Film film) {
    final m = film.meta;
    if (m == null) return null;
    final cells = [
      if (m.lbRating != null && m.letterboxdUrl != null)
        (label: 'Letterboxd', value: m.lbRating!, scale: 5, url: m.letterboxdUrl!),
      if (m.tmdbRating != null)
        (label: 'TMDB', value: m.tmdbRating!, scale: 10, url: 'https://www.themoviedb.org/movie/${m.tmdbId}'),
    ];
    return cells.isEmpty ? null : _RatingCells._(cells);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(border: Border(bottom: hairline)),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < cells.length; i++)
              Expanded(
                child: Semantics(
                  button: true,
                  label: 'Nota en ${cells[i].label}: ${fmtRating(cells[i].value)} sobre ${cells[i].scale}',
                  excludeSemantics: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => openUrl(context, cells[i].url),
                    child: Container(
                      padding: EdgeInsets.fromLTRB(i == 0 ? 0 : 10, 11, 4, 12),
                      decoration: BoxDecoration(border: Border(left: i == 0 ? BorderSide.none : hairline)),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              if (cells[i].label == 'Letterboxd') ...[
                                const LetterboxdMark(size: 7),
                                const SizedBox(width: 6),
                              ],
                              Flexible(child: MonoText(cells[i].label)),
                            ],
                          ),
                          const SizedBox(height: 7),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                Text(fmtRating(cells[i].value), style: AppType.tight(21, weight: 600, tracking: -0.03)),
                                const SizedBox(width: 3),
                                MonoText('/${cells[i].scale}'),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            // Con una sola nota, la celda no se estira a todo el ancho.
            if (cells.length == 1) const Expanded(child: SizedBox()),
          ],
        ),
      ),
    );
  }
}

/// Un cine con sus pases en tres columnas; el elegido, en amarillo.
class _CinemaGroup extends StatelessWidget {
  const _CinemaGroup({
    required this.name,
    required this.sessions,
    required this.film,
    required this.now,
    required this.selected,
    required this.onSelect,
    required this.hasTicket,
  });

  /// ¿Hay entrada guardada para este pase?
  final bool Function(Session) hasTicket;
  final String name;
  final List<int> sessions;
  final Film film;
  final DateTime now;
  final int? selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final list = [for (final i in sessions) film.sessions[i]];
    final prices = [for (final s in list) ?s.priceEur]..sort();
    final price = prices.isEmpty
        ? 'Precio sin publicar'
        : prices.first == prices.last
        ? fmtPrice(prices.first)!
        : 'De ${fmtPrice(prices.first)} a ${fmtPrice(prices.last)}';
    final sel = selected != null && sessions.contains(selected) ? film.sessions[selected!] : null;
    final selNote = [
      if (sel?.note != null && sel!.note!.trim().isNotEmpty) sel.note!.trim(),
      if (sel?.priceNote != null && sel!.priceNote!.trim().isNotEmpty) sel.priceNote!.trim(),
      if (sel?.cycle != null && sel!.cycle!.trim().isNotEmpty) sel.cycle!.trim(),
    ].join(' · ');
    const cols = 3;
    final rows = (sessions.length / cols).ceil();
    return Container(
      decoration: const BoxDecoration(border: Border(top: hairline)),
      padding: const EdgeInsets.only(top: 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 11),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Text(
                    name.toUpperCase(),
                    textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
                    style: AppType.tight(18, weight: 600, tracking: -0.02),
                  ),
                ),
                const SizedBox(width: 10),
                MonoText(price),
              ],
            ),
          ),
          for (var r = 0; r < rows; r++)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var c = 0; c < cols; c++)
                    Expanded(
                      child: r * cols + c < sessions.length
                          ? _SessionTile(
                              session: film.sessions[sessions[r * cols + c]],
                              now: now,
                              on: selected == sessions[r * cols + c],
                              last: c == cols - 1,
                              ticket: hasTicket(film.sessions[sessions[r * cols + c]]),
                              onTap: () => onSelect(sessions[r * cols + c]),
                            )
                          : DecoratedBox(
                              decoration: BoxDecoration(
                                border: Border(top: hairline, right: c == cols - 1 ? BorderSide.none : hairline),
                              ),
                            ),
                    ),
                ],
              ),
            ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            alignment: Alignment.topCenter,
            child: selNote.isEmpty
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 10, bottom: 4),
                    child: Text(selNote, style: AppType.body(14, height: 1.3, color: AppColors.prose)),
                  ),
          ),
          const SizedBox(height: 14),
        ],
      ),
    );
  }
}

class _SessionTile extends StatelessWidget {
  const _SessionTile({
    required this.session,
    required this.now,
    required this.on,
    required this.last,
    required this.onTap,
    this.ticket = false,
  });

  /// Pase con entrada guardada: lleva una línea «Tienes entrada».
  final bool ticket;
  final Session session;
  final DateTime now;
  final bool on;
  final bool last;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = session;
    final sub = [?versionLabel(s.version), if (s.room != null && s.room!.trim().isNotEmpty) s.room!.trim()].join(' · ');
    final tag =
        s.tags.where(Session.specialTags.contains).firstOrNull ?? (s.cycle?.trim().isNotEmpty ?? false ? 'ciclo' : '');
    final ink = on ? AppColors.onAmber : AppColors.muted;
    return Semantics(
      button: true,
      selected: on,
      label: '${fmtDayShort(s.start, now)} ${fmtTime(s.start)}. ${sub.isEmpty ? '' : '$sub. '}$tag${ticket ? '. Tienes entrada' : ''}',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          constraints: const BoxConstraints(minHeight: 92),
          padding: const EdgeInsets.fromLTRB(8, 9, 8, 10),
          decoration: BoxDecoration(
            color: on ? AppColors.amber : AppColors.bg,
            border: Border(top: hairline, right: last ? BorderSide.none : hairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MonoText(fmtDayShort(s.start, now), color: ink),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  fmtTime(s.start),
                  textScaler: TextScaler.noScaling,
                  style: AppType.tight(
                    29,
                    weight: 600,
                    tracking: -0.035,
                    color: on ? AppColors.onAmber : AppColors.cream,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              MonoText(sub.isEmpty ? 'Sala sin indicar' : sub, color: ink, maxLines: 2),
              if (tag.isNotEmpty) ...[
                const SizedBox(height: 4),
                MonoText(tag, color: on ? AppColors.onAmber : AppColors.amber),
              ],
              if (ticket) ...[
                const SizedBox(height: 4),
                MonoText('Tienes entrada', color: on ? AppColors.onAmber : AppColors.amber, maxLines: 2),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Bell extends StatelessWidget {
  const _Bell({required this.on, required this.onTap});
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = on ? AppColors.onAmber : AppColors.cream;
    return Semantics(
      button: true,
      selected: on,
      label: on ? 'Dejar de avisarme' : 'Avisarme de pases nuevos',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: 86,
          height: 64,
          decoration: ShapeDecoration(
            color: on ? AppColors.cream : const Color(0x21FFFFFF),
            shape: const StadiumBorder(),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              GlyphIcon(Glyph.bell, color: ink),
              const SizedBox(height: 4),
              MonoText(on ? 'Avisando' : 'Avísame', color: ink, size: 9),
            ],
          ),
        ),
      ),
    );
  }
}
