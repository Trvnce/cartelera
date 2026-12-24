import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../../data/model.dart' show Session;
import '../app_model.dart';
import '../flight.dart';
import '../format.dart';
import '../home/bottom_bar.dart';
import '../home/catalog_list.dart';
import '../home/filter_sheet.dart';
import '../home/reel.dart';
import '../slide_route.dart';
import '../theme.dart';
import '../update_prompt.dart';
import '../widgets/glyphs.dart';
import '../widgets/poster.dart';
import '../widgets/status_scrim.dart';
import 'agenda_view.dart';
import 'alerts_screen.dart';
import 'catalog_view.dart';
import 'film_screen.dart';
import 'sources_screen.dart';

export '../home/catalog_list.dart' show EmptyResults;

/// Dónde está el asa: en reposo, con la hoja de filtros abierta o con el carrete.
enum StageMode { rest, up, down }

class _Stop {
  const _Stop(this.v, this.level);
  final double v;

  /// Nivel de la hoja de filtros (0 = cerrada, 5 = entera).
  final int level;
}

/// Geometría de la pantalla de Películas. Todo se cuelga de un único valor: la posición del
/// borde inferior de la lista (la parte de abajo del asa).
class _Geo {
  _Geo(this.size, this.pad);

  final Size size;
  final EdgeInsets pad;

  static const headerH = 58.0;
  static const handleH = 44.0;

  /// Zona táctil del asa por debajo de la raya (sobre la barra o la hoja): así es fácil de
  /// coger sin apuntar.
  static const handleBelow = 22.0;

  double get height => size.height;
  double get headerBottom => pad.top + headerH;
  double get navH => 72 + pad.bottom;
  double get rest => height - navH;
  double get top => pad.top + 60;

  late final List<_Stop> stops = () {
    var cum = 0.0;
    final ups = <_Stop>[];
    for (var i = 0; i < kSheetSections.length; i++) {
      cum += kSheetSections[i];
      ups.add(_Stop(rest - cum - kSheetPeek, i + 1));
    }
    return [_Stop(top, 5), ...ups.reversed.where((s) => s.v > top + 40), _Stop(rest, 0), _Stop(height, 0)];
  }();

  int levelAt(double v) {
    var best = stops.first;
    for (final s in stops) {
      if ((s.v - v).abs() < (best.v - v).abs()) best = s;
    }
    return best.level;
  }

  double stopFor(int level) => stops.firstWhere((s) => s.level == level, orElse: () => stops.first).v;

  bool same(_Geo o) => o.size == size && o.pad == pad;
}

/// Pantalla principal: Películas (rejilla, filtros por el asa y carrete), Agenda y Favoritas.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.model});
  final AppModel model;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with TickerProviderStateMixin {
  AppModel get model => widget.model;

  // Búsqueda.
  bool _searching = false;
  late final _search = TextEditingController(text: model.filters.query);
  final _searchFocus = FocusNode();

  // El asa: un solo valor (borde inferior de la lista) que mueve todo lo demás.
  late final _vb = AnimationController.unbounded(vsync: this);
  _Geo? _geo;
  StageMode _mode = StageMode.rest;

  /// Nivel en el que se posó la hoja (lo que reconstruye la pantalla, solo al pararse).
  int _level = 0;

  /// Nivel bajo el asa mientras se mueve: solo lo escucha su rótulo. Antes cada cambio de
  /// nivel en pleno movimiento reconstruía la pantalla entera (lista, hoja y barra), y eso
  /// daba los tirones al abrir y cerrar los filtros.
  final _liveLevel = ValueNotifier<int>(0);
  double _dragFrom = 0;
  bool _dragging = false;
  static const _spring = SpringDescription(mass: 1, stiffness: 250, damping: 27);

  // Barra que se esconde al bajar (0 = visible, 1 = escondida).
  late final _nav = AnimationController(vsync: this, duration: const Duration(milliseconds: 340));
  late final _navT = CurvedAnimation(parent: _nav, curve: Curves2.glide, reverseCurve: Curves2.glide.flipped);
  double _lastY = 0;

  // Cabecera que se esconde al bajar por la lista (0 = visible, 1 = escondida).
  late final _head = AnimationController(vsync: this, duration: const Duration(milliseconds: 280));
  late final _headT = CurvedAnimation(parent: _head, curve: Curves2.glide, reverseCurve: Curves2.glide.flipped);

  // Tirón en lo alto de la lista: lo que se ha estirado (px) hacia el carrete.
  double _pull = 0;
  bool _pulling = false;

  // Entrada de Agenda y Favoritas.
  late final _tabIn = AnimationController(vsync: this, duration: const Duration(milliseconds: 360), value: 1);

  /// Hacia dónde llegó la pestaña al deslizar (1 desde la derecha, −1 desde la izquierda, 0 con
  /// un toque) y lo que lleva recorrido el dedo de lado.
  int _swipeDir = 0;
  double _swipeDx = 0;

  final _listScroll = ScrollController();
  final _agendaScroll = ScrollController();
  final _favScroll = ScrollController();
  final _reelScroll = ScrollController();
  final _sheetScroll = ScrollController();

  /// Cartel que está volando a la ficha (se apaga en la lista mientras tanto).
  final _flying = ValueNotifier<String?>(null);
  final _posterKeys = <String, GlobalKey>{};

  /// Lo que se ha destapado de la hoja (para su vista previa por escalones) y el avance
  /// hacia el carrete (0–1).
  final _revealed = ValueNotifier<double>(0);
  final _reelProgress = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    _vb.addListener(_onStage);
    model.addListener(_syncSearch);
    // Versión nueva en GitHub (Android): se mira con calma, cuando ya se ve la app.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(const Duration(seconds: 2), () {
        if (mounted) checkForUpdateOnLaunch(context);
      });
    });
  }

  @override
  void dispose() {
    model.removeListener(_syncSearch);
    _vb.dispose();
    _navT.dispose();
    _nav.dispose();
    _headT.dispose();
    _head.dispose();
    _tabIn.dispose();
    _search.dispose();
    _searchFocus.dispose();
    _listScroll.dispose();
    _agendaScroll.dispose();
    _favScroll.dispose();
    _reelScroll.dispose();
    _sheetScroll.dispose();
    _flying.dispose();
    _revealed.dispose();
    _reelProgress.dispose();
    _liveLevel.dispose();
    super.dispose();
  }

  bool get _reduce => MediaQuery.disableAnimationsOf(context);

  void _onStage() {
    final g = _geo;
    if (g == null) return;
    final v = _vb.value;
    _revealed.value = g.rest - v;
    _reelProgress.value = ((v - g.rest) / g.navH).clamp(0.0, 1.0);
    _liveLevel.value = g.levelAt(v);
  }

  GlobalKey _posterKey(String surface, String filmKey) => _posterKeys.putIfAbsent('$surface/$filmKey', GlobalKey.new);

  // ── Asa ──────────────────────────────────────────────────────────────────────────

  void _showNav() {
    if (_nav.value > 0 && _nav.status != AnimationStatus.reverse) _nav.reverse();
  }

  void _showHead() {
    if (_head.value > 0 && _head.status != AnimationStatus.reverse) _head.reverse();
  }

  void _hideHead() {
    if (_head.value < 1 && _head.status != AnimationStatus.forward) _head.forward();
  }

  void _springTo(double target, [double velocity = 0]) {
    if (_geo == null) return;
    if (_reduce) {
      _vb.value = target;
      _settle(target);
      return;
    }
    final sim = SpringSimulation(
      _spring,
      _vb.value,
      target,
      velocity.clamp(-3200.0, 3200.0),
      tolerance: const Tolerance(distance: 0.5, velocity: 10),
    );
    _vb.animateWith(sim).then((_) => _settle(target));
  }

  void _settle(double target) {
    final g = _geo;
    if (g == null || !mounted) return;
    _vb.value = target;
    final mode = target < g.rest - 1
        ? StageMode.up
        : target > g.rest + 1
        ? StageMode.down
        : StageMode.rest;
    if (mode == StageMode.down && _mode != StageMode.down && _reelScroll.hasClients) _reelScroll.jumpTo(0);
    if (g.levelAt(target) < 5 && _sheetScroll.hasClients) _sheetScroll.jumpTo(0);
    final level = g.levelAt(target);
    _liveLevel.value = level;
    if (mode != _mode || level != _level) {
      setState(() {
        _mode = mode;
        _level = level;
      });
    }
  }

  void _go(double v) {
    _showNav();
    _showHead();
    _springTo(v);
  }

  void _goRest() {
    final g = _geo;
    if (g != null) _go(g.rest);
  }

  void _dragStart(DragStartDetails d) {
    _vb.stop();
    _showNav();
    _dragging = true;
    _dragFrom = _vb.value;
  }

  void _dragUpdate(DragUpdateDetails d) {
    final g = _geo!;
    final cur = _vb.value;
    var dy = d.delta.dy;
    // Fuera de las paradas extremas, resistencia: el exceso cuenta un cuarto.
    // Desde la lista, el asa solo sube (filtros): el carrete se abre tirando de la lista.
    final fromReel = _dragFrom > g.rest + 1;
    if ((cur < g.top && dy < 0) || (fromReel && cur > g.height && dy > 0)) dy *= 0.25;
    var v = cur + dy;
    // Hacia abajo el asa ya no lleva a nada: se queda quieta, sin asomar el carrete.
    if (!fromReel && v > g.rest) v = g.rest;
    _vb.value = v;
  }

  void _dragEnd(DragEndDetails d) {
    _dragging = false;
    final g = _geo!;
    final vel = d.velocity.pixelsPerSecond.dy;
    final cur = _vb.value;
    final stops = [
      for (final s in g.stops)
        if (_dragFrom > g.rest + 1 || s.v <= g.rest + 1) s.v,
    ];
    double target;
    if (vel < -450) {
      target = stops.lastWhere((q) => q < cur - 4, orElse: () => stops.first);
    } else if (vel > 450) {
      target = stops.firstWhere((q) => q > cur + 4, orElse: () => stops.last);
    } else {
      target = stops.reduce((a, b) => (a - cur).abs() <= (b - cur).abs() ? a : b);
      // Si vuelve a donde empezó pero el dedo se movió algo, avanza una parada.
      if ((target - _dragFrom).abs() < 1 && (cur - _dragFrom).abs() > 26) {
        final i = stops.indexOf(target) + (cur < _dragFrom ? -1 : 1);
        if (i >= 0 && i < stops.length) target = stops[i];
      }
    }
    if ((target - _dragFrom).abs() > 1) HapticFeedback.selectionClick();
    _springTo(target, vel);
  }

  void _handleTap() {
    final g = _geo!;
    if (_mode != StageMode.rest) return _go(g.rest);
    // En reposo, un toque hace rebotar el asa: así se descubre que se arrastra.
    _showNav();
    _springTo(g.rest, -900);
  }

  // ── Scroll: la cabecera se esconde al bajar; el tirón de arriba abre el carrete ─────────

  /// Cuánto hay que tirar (px de dedo) para que el carrete se abra al soltar.
  static const _pullOpen = 90.0;

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical || model.tab != 0 || _dragging) return false;
    final g = _geo;
    if (g == null || (_mode != StageMode.rest && !_pulling)) return false;
    // Android: la lista ya está arriba y el dedo sigue bajando.
    if (n is OverscrollNotification && n.dragDetails != null && n.overscroll < 0) {
      _pullBy(g, -n.overscroll);
      return false;
    }
    if (n is ScrollUpdateNotification) {
      final y = n.metrics.pixels;
      if (_pulling && n.dragDetails == null) {
        _releasePull(g); // soltó (iOS: empieza el rebote)
      } else if (n.dragDetails != null && y < 0) {
        _pullTo(g, -y); // iOS: el rebote es el tirón
        return false;
      } else if (_pulling && n.dragDetails != null && (n.scrollDelta ?? 0) > 0) {
        _pullBy(g, -n.scrollDelta!); // vuelve a subir sin soltar
      }
      if (y < 30) {
        _showHead();
        _lastY = y;
      } else if (y - _lastY > 6) {
        _hideHead();
        _lastY = y;
      } else if (_lastY - y > 6) {
        _showHead();
        _lastY = y;
      }
    } else if (n is ScrollEndNotification && _pulling) {
      _releasePull(g);
    }
    return false;
  }

  void _pullBy(_Geo g, double d) => _pullTo(g, _pull + d);

  void _pullTo(_Geo g, double p) {
    final was = _pull;
    _pull = p < 0 ? 0.0 : p;
    if (_pull > 0 && !_pulling) {
      _pulling = true;
      _vb.stop();
    }
    if ((was < _pullOpen) != (_pull < _pullOpen)) HapticFeedback.selectionClick();
    // El carrete asoma siguiendo al dedo, con resistencia.
    _vb.value = g.rest + _pull * 0.5;
    if (_pull == 0) _pulling = false;
  }

  void _releasePull(_Geo g) {
    if (!_pulling) return;
    final open = _pull >= _pullOpen;
    _pulling = false;
    _pull = 0;
    _springTo(open ? g.height : g.rest);
  }

  // ── Navegación ───────────────────────────────────────────────────────────────────

  void _setTab(int t, {int dir = 0}) {
    _showNav();
    _showHead();
    if (t == model.tab) {
      // Volver a tocar la pestaña en la que ya se está sube arriba del todo.
      if (_mode != StageMode.rest) return _goRest();
      return _scrollToTop(t);
    }
    if (_mode != StageMode.rest) _goRest();
    _lastY = 0;
    _swipeDir = dir;
    model.setTab(t);
    if ((t != 0 || dir != 0) && !_reduce) _tabIn.forward(from: 0);
  }

  void _scrollToTop(int t) {
    final c = switch (t) {
      0 => _listScroll,
      1 => _agendaScroll,
      _ => _favScroll,
    };
    if (!c.hasClients || c.offset <= 0) return;
    if (_reduce) return c.jumpTo(0);
    // Desde muy abajo no recorre todo: salta cerca y llega deslizándose.
    final near = c.position.viewportDimension * 1.5;
    if (c.offset > near) c.jumpTo(near);
    c.animateTo(0, duration: const Duration(milliseconds: 420), curve: Curves2.glide);
  }

  // ── Deslizar de lado: cambia de pestaña ──────────────────────────────────────────
  // Los gestos de dentro (borrar una entrada deslizándola, filas que se mueven de lado)
  // ganan siempre: están más cerca del dedo y se quedan el gesto antes.

  bool get _canSwipe => !_searching && _mode == StageMode.rest && !_dragging;

  void _swipeStart(DragStartDetails d) => _swipeDx = 0;

  void _swipeUpdate(DragUpdateDetails d) => _swipeDx += d.delta.dx;

  void _swipeEnd(DragEndDetails d) {
    final vx = d.velocity.pixelsPerSecond.dx;
    final dx = _swipeDx;
    _swipeDx = 0;
    if (!_canSwipe) return;
    // Hace falta un gesto claro: recorrido largo, o rápido y hacia el mismo lado.
    final go = dx.abs() > 80 || (vx.abs() > 450 && dx.abs() > 24 && vx.sign == dx.sign);
    if (!go) return;
    final t = model.tab + (dx < 0 ? 1 : -1);
    if (t < 0 || t > 2) return;
    HapticFeedback.selectionClick();
    _setTab(t, dir: dx < 0 ? 1 : -1);
  }

  /// La búsqueda también puede cambiar desde fuera (un aviso que abre un cine, «Quitar los
  /// filtros»): el campo abierto enseña siempre la que manda.
  void _syncSearch() {
    if (_searching && _search.text != model.filters.query) _search.text = model.filters.query;
  }

  void _openSearch() {
    setState(() => _searching = true);
    _search.text = model.filters.query;
    _searchFocus.requestFocus();
  }

  void _closeSearch({bool clear = false}) {
    if (clear) {
      _search.clear();
      model.setFilters(model.filters.copyWith(query: ''));
    }
    _searchFocus.unfocus();
    setState(() => _searching = false);
  }

  /// Dónde está ahora el cartel de una película en la lista (o el carrete) y cuánto lo
  /// tapan la cabecera y la barra.
  FlightInfo? _locate(String surface, String filmKey) {
    final g = _geo;
    if (g == null || model.tab != 0 || !mounted) return null;
    final box = _posterKeys['$surface/$filmKey']?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final r = box.localToGlobal(Offset.zero) & box.size;
    final down = _mode == StageMode.down;
    final top = down ? 0.0 : math.max(g.pad.top, g.headerBottom * (1 - _head.value));
    final bottom = down ? g.height : g.rest;
    return clipAgainst(r, top, bottom);
  }

  Future<void> _openFilm(Film film, {String? surface}) async {
    final s = surface ?? (_mode == StageMode.down ? 'reel' : 'list');
    final from = _locate(s, film.key);
    if (from != null) _flying.value = film.key;
    // El póster grande de la ficha empieza a llegar ya, mientras vuela el pequeño.
    Poster.precache(context, film.poster, PosterSize.hero);
    await Navigator.of(context).push(
      FilmScreen.route(
        model: model,
        filmKey: film.key,
        from: from,
        locate: () => _locate(s, film.key),
        hidden: _flying,
        poster: (url: film.poster, alt: film.posterAlt),
      ),
    );
    _backFromFilm();
  }

  Future<void> _openFilmKey(String filmKey, {Session? session}) async {
    await Navigator.of(context).push(FilmScreen.route(model: model, filmKey: filmKey, session: session));
    _backFromFilm();
  }

  /// Al volver de la ficha la barra reaparece (aunque se escondiera con el scroll) y el aviso
  /// que dejó la ficha («Guardada», «Te avisaremos») se retira para no taparla.
  void _backFromFilm() {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    _showNav();
  }

  void _openSources() =>
      Navigator.of(context).push(SlidePageRoute<void>(builder: (_) => SourcesScreen(model: model)));

  void _openAlerts() => Navigator.of(context).push(
    SlidePageRoute<void>(
      builder: (_) => AlertsScreen(model: model, onOpenFilm: _openFilmKey),
    ),
  );

  /// Actualizar a mano: al terminar dice cómo ha ido (leer todas las webs tarda y el dedo ya
  /// está en otra cosa).
  Future<void> _refresh() async {
    if (model.repo.refreshing) return;
    await model.refresh();
    if (!mounted || model.repo.refreshing || model.repo.snapshot == null) return;
    final error = model.repo.lastError;
    final failed = model.repo.snapshot!.sources.where((s) => !s.ok && model.isSourceEnabled(s.id)).length;
    HapticFeedback.selectionClick();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            error ??
                (failed == 0
                    ? 'Cartelera al día: ${plural(model.upcoming.length, 'pase', 'pases')} por delante'
                    : 'Cartelera actualizada, pero ${plural(failed, 'web no ha respondido', 'webs no han respondido')} bien'),
          ),
          behavior: SnackBarBehavior.floating,
          margin: snackMargin(_geo?.navH ?? 0),
          duration: const Duration(seconds: 4),
          persist: false,
          action: error == null && failed == 0 ? null : SnackBarAction(label: 'Ver', onPressed: _openSources),
        ),
      );
  }

  // ── Pintado ──────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) => PopScope(
        canPop: !_searching && _mode == StageMode.rest,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (_searching) {
            _closeSearch();
          } else if (_mode != StageMode.rest) {
            _goRest();
          }
        },
        child: Scaffold(
          backgroundColor: AppColors.bg,
          resizeToAvoidBottomInset: false,
          body: LayoutBuilder(builder: _stage),
        ),
      ),
    );
  }

  Widget _stage(BuildContext context, BoxConstraints c) {
    final g = _Geo(c.biggest, MediaQuery.paddingOf(context));
    final old = _geo;
    // Franja de la barra de estado bajo la cabecera (se crea una vez por construcción y
    // no se reconstruye en cada fotograma de la animación).
    final scrim = Positioned(top: 0, left: 0, right: 0, child: StatusBarScrim(statusHeight: g.pad.top));
    if (old == null || !old.same(g)) {
      _geo = g;
      if (!_vb.isAnimating && !_dragging) {
        _vb.value = switch (_mode) {
          StageMode.rest => g.rest,
          StageMode.down => g.height,
          StageMode.up => g.stopFor(_level),
        };
      }
      _revealed.value = g.rest - _vb.value;
      _reelProgress.value = ((_vb.value - g.rest) / g.navH).clamp(0.0, 1.0);
    }
    final tab = model.tab;
    final snap = model.repo.snapshot;
    final hasData = model.ready && snap != null;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;

    final swipe = _canSwipe;
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: swipe ? _swipeStart : null,
        onHorizontalDragUpdate: swipe ? _swipeUpdate : null,
        onHorizontalDragEnd: swipe ? _swipeEnd : null,
        child: Stack(
        children: [
          // ── Películas: lista y carrete, recortados por el borde de la hoja ──
          if (hasData)
            Positioned.fill(
              child: Offstage(
                offstage: tab != 0,
                child: TickerMode(
                  enabled: tab == 0,
                  child: _tabIntro(ClipRect(
                    clipper: _VisorClipper(_vb, g),
                    child: Stack(
                      children: [
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: AnimatedBuilder(
                            animation: _vb,
                            builder: (context, child) {
                              final hf = ((_vb.value - g.top - 10) / 60).clamp(0.0, 1.0);
                              return Opacity(
                                opacity: (hf - _reelProgress.value * 1.6).clamp(0.0, 1.0),
                                // Con la hoja de filtros abierta la lista sigue respondiendo al
                                // dedo: se recorren los pases que van quedando.
                                child: IgnorePointer(ignoring: _mode == StageMode.down || hf < 0.5, child: child),
                              );
                            },
                            // Sin brillo ni estiramiento al tirar arriba: ese tirón es el carrete.
                            child: ScrollConfiguration(
                              behavior: ScrollConfiguration.of(context).copyWith(overscroll: false),
                              child: CatalogList(
                                model: model,
                                topPadding: g.headerBottom,
                                controller: _listScroll,
                                onOpenFilm: _openFilm,
                                onLongPress: (f) => toggleFavoriteWithFeedback(context, model, f.key, f.title, lift: g.navH),
                                onOpenFilters: () => _go(g.top),
                                onOpenSort: () => _go(g.stopFor(1)),
                                onOpenSources: _openSources,
                                onRefresh: _refresh,
                                hidden: _flying,
                                posterKey: _posterKey,
                                // Con la hoja abierta, sitio para subir lo que tapa.
                                bottomPadding:
                                    150 +
                                    g.pad.bottom +
                                    keyboard +
                                    (_mode == StageMode.up ? g.rest - g.stopFor(_level) : 0),
                              ),
                            ),
                          ),
                        ),
                        Positioned.fill(
                          child: ValueListenableBuilder<double>(
                            valueListenable: _reelProgress,
                            builder: (context, p, child) {
                              final o = (1.7 * p - 0.7).clamp(0.0, 1.0);
                              return Visibility(
                                visible: o > 0,
                                maintainState: true,
                                child: Opacity(
                                  opacity: o,
                                  child: IgnorePointer(ignoring: _mode != StageMode.down, child: child),
                                ),
                              );
                            },
                            child: Reel(
                              model: model,
                              controller: _reelScroll,
                              progress: _reelProgress,
                              onOpenFilm: _openFilm,
                              onBack: _goRest,
                              hidden: _flying,
                              posterKey: _posterKey,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )),
                ),
              ),
            ),

          // ── Agenda y Favoritas ──
          if (hasData) ...[
            _tabView(
              g,
              1,
              AgendaView(
                model: model,
                controller: _agendaScroll,
                onRefresh: _refresh,
                onOpenFilm: (s) => _openFilmKey(s.filmKey, session: s),
                bottomPadding: g.navH + 24,
                onOpenFilters: () {
                  _setTab(0);
                  WidgetsBinding.instance.addPostFrameCallback((_) => _go(g.top));
                },
              ),
            ),
            _tabView(g, 2, FavoritesView(
                model: model,
                controller: _favScroll,
                onRefresh: _refresh,
                onOpenFilm: _openFilmKey,
                bottomPadding: g.navH + 24,
              )),
          ] else
            Positioned(
              top: g.headerBottom,
              left: 0,
              right: 0,
              bottom: g.navH,
              child: !model.ready
                  ? const Center(child: SizedBox(width: 120, child: LinearProgressIndicator(minHeight: 2)))
                  : _NoData(error: model.repo.lastError, refreshing: model.repo.refreshing, onRefresh: _refresh),
            ),

          // ── Cabecera ──
          // Al bajar por la lista, la cabecera entera (con su franja de la barra de estado)
          // sale por arriba del todo y deja ver debajo la franja que oscurece la barra de
          // estado (degradado en Android, material desenfocado en iOS). Al volver entra por
          // arriba tapándola: no hay corte entre la cabecera y la franja.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: g.headerBottom,
            child: AnimatedBuilder(
              animation: Listenable.merge([_vb, _headT]),
              builder: (context, child) {
                final hf = tab != 0 ? 1.0 : ((_vb.value - g.top - 10) / 60).clamp(0.0, 1.0);
                final o = (hf - (tab == 0 ? _reelProgress.value * 2.4 : 0)).clamp(0.0, 1.0);
                final hidden = tab == 0 ? _headT.value : 0.0;
                return Opacity(
                  opacity: o,
                  child: IgnorePointer(
                    ignoring: o < 0.5 || hidden > 0.5,
                    child: Stack(
                      children: [
                        // Debajo de la cabecera: solo hace falta cuando empieza a irse.
                        if (hidden > 0) scrim,
                        Positioned.fill(
                          child: Transform.translate(offset: Offset(0, -g.headerBottom * hidden), child: child),
                        ),
                      ],
                    ),
                  ),
                );
              },
              // Se pinta una vez y solo se desplaza: sin repintarla en cada fotograma.
              child: RepaintBoundary(child: _header(g)),
            ),
          ),

          // ── Hoja de filtros ──
          // Tamaño fijo (el de la hoja entera): se desliza y se recorta, sin volver a
          // maquetarse ni a pintarse en cada fotograma.
          if (hasData && tab == 0)
            Positioned(
              top: g.top,
              left: 0,
              right: 0,
              height: g.rest - g.top,
              child: IgnorePointer(
                ignoring: _mode != StageMode.up,
                child: ClipRect(
                  clipper: _SheetClipper(_vb, g),
                  child: AnimatedBuilder(
                    animation: _vb,
                    builder: (context, child) {
                      final dy = (_vb.value - g.top).clamp(-g.height, g.height);
                      // Solo al estirarla por encima del tope crece (como antes), para llegar
                      // igualmente hasta la barra.
                      final h = g.rest - g.top - math.min(0.0, dy);
                      return Transform.translate(
                        offset: Offset(0, dy),
                        child: OverflowBox(alignment: Alignment.topCenter, minHeight: h, maxHeight: h, child: child),
                      );
                    },
                    child: RepaintBoundary(
                      child: FilterSheet(
                        model: model,
                        revealed: _revealed,
                        maxReveal: g.rest - g.top,
                        controller: _sheetScroll,
                        full: _level == 5 && _mode == StageMode.up,
                      ),
                    ),
                  ),
                ),
              ),
            ),

          // Con la hoja abierta, tocar la lista la cierra.
          if (hasData && tab == 0 && _mode == StageMode.up)
            AnimatedBuilder(
              animation: _vb,
              builder: (context, child) => Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: (_vb.value - _Geo.handleH).clamp(0.0, g.height),
                child: child!,
              ),
              child: Semantics(
                button: true,
                label: 'Volver a la lista',
                // Translúcido: un toque cierra la hoja, pero el arrastre llega a la lista.
                child: GestureDetector(behavior: HitTestBehavior.translucent, onTap: _goRest),
              ),
            ),

          // ── Barra inferior ──
          AnimatedBuilder(
            animation: Listenable.merge([_vb, _navT]),
            builder: (context, child) {
              // La barra ya no se esconde al bajar; solo se aparta para el carrete.
              final hide = tab == 0 ? _reelProgress.value : 0.0;
              return Positioned(
                top: g.rest,
                left: 0,
                right: 0,
                height: g.navH,
                child: Transform.translate(offset: Offset(0, hide.clamp(0.0, 1.0) * (g.navH + 2)), child: child),
              );
            },
            child: BottomBar(
              index: tab,
              onTap: _setTab,
              bottomInset: g.pad.bottom,
              tabs: [
                BarTab('Películas', '${model.films.length} en cartel'),
                BarTab('Agenda', plural(model.visible.length, 'pase', 'pases')),
                BarTab('Favoritas', plural(model.favoriteFilms.length, 'guardada', 'guardadas')),
              ],
            ),
          ),

          // ── Asa ──
          if (hasData && tab == 0)
            AnimatedBuilder(
              animation: Listenable.merge([_vb, _navT]),
              builder: (context, child) =>
                  Positioned(
                    top: _vb.value - _Geo.handleH,
                    left: 0,
                    right: 0,
                    height: _Geo.handleH + _handleBelow,
                    child: child!,
                  ),
              child: _handle(),
            ),
        ],
        ),
      ),
    );
  }

  /// Entrada de una pestaña: sube un poco al tocarla; al deslizar, llega por su lado.
  Widget _tabIntro(Widget child) => AnimatedBuilder(
    animation: _tabIn,
    builder: (context, child) {
      final t = Curves2.glide.transform(_tabIn.value);
      final off = _swipeDir == 0 ? Offset(0, 16 * (1 - t)) : Offset(36.0 * _swipeDir * (1 - t), 0);
      return Opacity(
        opacity: t,
        child: Transform.translate(offset: off, child: child),
      );
    },
    child: child,
  );

  Widget _tabView(_Geo g, int index, Widget child) {
    final on = model.tab == index;
    return Positioned(
      top: g.headerBottom,
      left: 0,
      right: 0,
      bottom: 0,
      child: Offstage(
        offstage: !on,
        child: TickerMode(
          enabled: on,
          child: _tabIntro(child),
        ),
      ),
    );
  }

  /// Solo en reposo crece hacia abajo (sobre la barra); con la hoja abierta, no tapa su
  /// primera fila.
  double get _handleBelow => _mode == StageMode.rest ? _Geo.handleBelow : 0;

  Widget _handle() {
    return Semantics(
      button: true,
      label: 'Asa. Arrastra hacia arriba para los filtros. El carrete de pósters se abre tirando de la lista hacia abajo desde arriba',
      excludeSemantics: true,
      onTap: () => _mode == StageMode.rest ? _go(_geo!.stopFor(1)) : _goRest(),
      child: GestureDetector(
        key: const ValueKey('stage-handle'),
        behavior: HitTestBehavior.opaque,
        onVerticalDragStart: _dragStart,
        onVerticalDragUpdate: _dragUpdate,
        onVerticalDragEnd: _dragEnd,
        onTap: _handleTap,
        // La raya y sus rótulos se quedan donde estaban; lo de debajo es solo zona táctil.
        child: Padding(
          padding: EdgeInsets.only(bottom: _handleBelow),
          child: Stack(
          children: [
            // El degradado solo hace falta con la hoja de filtros asomando.
            Positioned.fill(
              child: ValueListenableBuilder<double>(
                valueListenable: _revealed,
                builder: (context, rev, child) {
                  final o = (rev / 60).clamp(0.0, 1.0);
                  return o == 0 ? const SizedBox.shrink() : Opacity(opacity: o, child: child);
                },
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x00000000), Color(0xE6000000)],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 9,
              child: Center(
                child: Container(
                  width: 80,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(2),
                    boxShadow: const [BoxShadow(color: Color(0x40000000), spreadRadius: 1)],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 16,
              bottom: 6,
              child: ValueListenableBuilder<double>(
                valueListenable: _revealed,
                builder: (context, rev, _) => Opacity(
                  opacity: (rev / 190 * 4).clamp(0.0, 1.0),
                  child: const MonoText('Filtros', color: Colors.white),
                ),
              ),
            ),
            Positioned(
              right: 16,
              bottom: 6,
              child: ValueListenableBuilder<int>(
                valueListenable: _liveLevel,
                builder: (context, level, _) => AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  child: MonoText(kSheetLevels[level], key: ValueKey(level), color: Colors.white),
                ),
              ),
            ),
            Positioned(
              right: 16,
              bottom: 6,
              child: ValueListenableBuilder<double>(
                valueListenable: _reelProgress,
                builder: (context, p, _) => Opacity(
                  opacity: (p * 4).clamp(0.0, 1.0),
                  child: const MonoText('Carrete', color: Colors.white),
                ),
              ),
            ),
          ],
          ),
        ),
      ),
    );
  }

  Widget _header(_Geo g) {
    final repo = model.repo;
    final snap = repo.snapshot;
    return Container(
      padding: EdgeInsets.only(top: g.pad.top, left: 16, right: 4),
      decoration: const BoxDecoration(
        color: AppColors.bg,
        border: Border(bottom: hairline),
      ),
      child: _searching
          ? Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _search,
                    focusNode: _searchFocus,
                    textInputAction: TextInputAction.search,
                    cursorColor: AppColors.amber,
                    style: AppType.tight(17, weight: 600, tracking: -0.01, height: 1.2),
                    decoration: InputDecoration(
                      hintText: 'Título, director, ciclo o cine',
                      hintStyle: AppType.tight(17, weight: 500, tracking: -0.01, color: AppColors.dim, height: 1.2),
                      border: InputBorder.none,
                      isDense: true,
                    ),
                    onChanged: (v) => model.setFilters(model.filters.copyWith(query: v)),
                    onSubmitted: (_) => _closeSearch(),
                  ),
                ),
                _IconButton(
                  glyph: Glyph.close,
                  label: 'Cerrar la búsqueda',
                  onTap: () => _search.text.isEmpty ? _closeSearch() : _closeSearch(clear: true),
                ),
              ],
            )
          : Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        label: 'Cartelera',
                        excludeSemantics: true,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'CARTELERA',
                                textScaler: TextScaler.noScaling,
                                style: AppType.tight(23, weight: 700, tracking: -0.045),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'MAD',
                                textScaler: TextScaler.noScaling,
                                style: AppType.label(10, color: AppColors.amber),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 5),
                      MonoText(
                        repo.refreshing
                            ? 'Actualizando…'
                            : snap == null
                            ? 'Sin leer todavía'
                            : 'Act. ${fmtUpdatedShort(snap.generatedAt, model.now)}',
                      ),
                    ],
                  ),
                ),
                _IconButton(glyph: Glyph.search, label: 'Buscar', onTap: _openSearch),
                _IconButton(
                  glyph: Glyph.refresh,
                  label: 'Actualizar la cartelera',
                  spinning: repo.refreshing,
                  onTap: repo.refreshing ? null : _refresh,
                ),
                if (AppModel.alertsSupported) _IconButton(glyph: Glyph.bell, label: 'Avisos', onTap: _openAlerts),
                _IconButton(glyph: Glyph.settings, label: 'Ajustes', onTap: _openSources),
              ],
            ),
    );
  }
}

/// Recorta la lista y el carrete por el borde de la hoja (más la barra, en reposo).
class _VisorClipper extends CustomClipper<Rect> {
  _VisorClipper(this.vb, this.g) : super(reclip: vb);
  final Animation<double> vb;
  final _Geo g;

  @override
  Rect getClip(Size size) {
    final v = vb.value;
    final atRest = (v - g.rest).abs() < 0.01;
    return Rect.fromLTWH(0, 0, size.width, (v + (atRest ? g.navH : 0)).clamp(0.0, size.height));
  }

  @override
  bool shouldReclip(_VisorClipper old) => old.vb != vb || !old.g.same(g);
}

/// Lo que se ve de la hoja de filtros: del asa hacia abajo, hasta la barra.
class _SheetClipper extends CustomClipper<Rect> {
  _SheetClipper(this.vb, this.g) : super(reclip: vb);
  final Animation<double> vb;
  final _Geo g;

  @override
  Rect getClip(Size size) {
    // Puede empezar por encima de la caja: al estirar más allá del tope, la hoja sube.
    final top = (vb.value - g.top).clamp(-size.height, size.height);
    return Rect.fromLTRB(0, top, size.width, size.height);
  }

  @override
  bool shouldReclip(_SheetClipper old) => old.vb != vb || !old.g.same(g);
}

/// Botón de icono de la cabecera (48 × 48).
class _IconButton extends StatefulWidget {
  const _IconButton({required this.glyph, required this.label, required this.onTap, this.spinning = false});
  final Glyph glyph;
  final String label;
  final VoidCallback? onTap;
  final bool spinning;

  @override
  State<_IconButton> createState() => _IconButtonState();
}

class _IconButtonState extends State<_IconButton> with SingleTickerProviderStateMixin {
  late final _spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  bool _down = false;

  @override
  void initState() {
    super.initState();
    if (widget.spinning) _spin.repeat();
  }

  @override
  void didUpdateWidget(_IconButton old) {
    super.didUpdateWidget(old);
    if (widget.spinning && !_spin.isAnimating) {
      _spin.repeat();
    } else if (!widget.spinning && old.spinning) {
      // Termina la vuelta en curso en lugar de pararse a medias.
      _spin.animateTo(1).then((_) => _spin.value = 0);
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.label,
      child: Semantics(
        button: true,
        enabled: widget.onTap != null,
        label: widget.label,
        excludeSemantics: true,
        onTap: widget.onTap,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  widget.onTap!();
                },
          onTapDown: (_) => setState(() => _down = true),
          onTapUp: (_) => setState(() => _down = false),
          onTapCancel: () => setState(() => _down = false),
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: RotationTransition(
                turns: _spin,
                child: GlyphIcon(widget.glyph, color: _down ? AppColors.amber : AppColors.cream),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NoData extends StatelessWidget {
  const _NoData({required this.error, required this.refreshing, required this.onRefresh});
  final String? error;
  final bool refreshing;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 60, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            (refreshing ? 'Leyendo la cartelera por primera vez' : 'Todavía no hay cartelera').toUpperCase(),
            style: AppType.tight(28, weight: 600, tracking: -0.03, height: 0.95),
          ),
          if (error != null) ...[const SizedBox(height: 14), MonoText(error!, maxLines: 4)],
          const SizedBox(height: 14),
          if (refreshing)
            const SizedBox(width: 120, child: LinearProgressIndicator(minHeight: 2))
          else
            InkWell(
              onTap: onRefresh,
              child: const SizedBox(
                height: 44,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: MonoText('Actualizar', color: AppColors.amber),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
