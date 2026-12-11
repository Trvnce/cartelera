import 'dart:ui' show clampDouble, lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'adaptive.dart';
import 'theme.dart';

/// Entrada «Desliza» de las pantallas secundarias (Ajustes, Avisos, Entrada), la misma que
/// en Bardo: la pantalla nueva llega desde la derecha con las esquinas redondeadas, y la de
/// debajo se aparta un poco a la izquierda, se encoge y se oscurece. Al volver, al revés; con
/// el gesto de atrás de Android la pantalla sigue al dedo.
///
/// En iOS se queda la transición nativa de siempre.
class SlidePageRoute<T> extends MaterialPageRoute<T> {
  SlidePageRoute({required super.builder, super.settings});

  @override
  Duration get transitionDuration => _SlideMotion.duration;

  @override
  Duration get reverseTransitionDuration => _SlideMotion.duration;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (isCupertino(context)) return super.buildTransitions(context, animation, secondaryAnimation, child);
    return _Backdrop(
      route: this,
      secondaryAnimation: secondaryAnimation,
      child: _BackGesture(
        route: this,
        builder: (context, phase) => _Slide(route: this, animation: animation, phase: phase, child: child),
      ),
    );
  }

  /// La pantalla de debajo (sea cual sea su ruta) se aparta con el mismo movimiento.
  @override
  DelegatedTransitionBuilder? get delegatedTransition => _below;

  static Widget? _below(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    bool allowSnapshotting,
    Widget? child,
  ) {
    if (isCupertino(context)) {
      final theme = Theme.of(context);
      return theme.pageTransitionsTheme
          .delegatedTransition(theme.platform)
          ?.call(context, animation, secondaryAnimation, allowSnapshotting, child);
    }
    return _Backdrop(route: ModalRoute.of(context), secondaryAnimation: secondaryAnimation, child: child);
  }
}

abstract final class _SlideMotion {
  static const duration = Duration(milliseconds: 450);
  static const curve = Curves.easeOutCubic;

  /// «Standard decelerate» de Material para el progreso del gesto de atrás.
  static const decelerate = Cubic(0.0, 0.0, 0.0, 1.0);

  /// Hasta dónde sigue la pantalla al dedo con el gesto de atrás (fracción del ancho).
  static const gestureTravel = 0.38;

  /// Lo que se aparta a la izquierda la pantalla de debajo.
  static const parallax = 0.22;
  static const belowMinScale = 0.92;
  static const scrimMaxAlpha = 0.6;
  static const belowAlignment = Alignment(0.0, -0.36);

  /// Radio de las esquinas mientras se mueve (el de la pantalla de un móvil corriente);
  /// llega a 0 al asentarse.
  static const cornerRadius = 32.0;
  static const radiusSettleTravel = gestureTravel * 0.3;

  static double gestureProgress(double linear) => decelerate.transform(clampDouble(linear, 0.0, 1.0));

  static double progress(Animation<double> a) {
    final v = clampDouble(a.value, 0.0, 1.0);
    return a.status == AnimationStatus.reverse ? 1.0 - curve.transform(1.0 - v) : curve.transform(v);
  }
}

/// Estado del gesto de atrás compartido entre la pantalla que sale y la de debajo.
abstract final class _Gesture {
  static double direction = 1.0;
  static double? committedTravel;
}

enum _Phase { idle, start, update, commit, cancel }

class _Slide extends StatefulWidget {
  const _Slide({required this.route, required this.animation, required this.phase, required this.child});
  final PageRoute<dynamic> route;
  final Animation<double> animation;
  final _Phase phase;
  final Widget child;

  @override
  State<_Slide> createState() => _SlideState();
}

class _SlideState extends State<_Slide> {
  double _lastTravel = 0.0;

  double _travel() {
    final a = clampDouble(widget.animation.value, 0.0, 1.0);
    switch (widget.phase) {
      case _Phase.start:
      case _Phase.update:
      case _Phase.cancel:
        return _lastTravel = _Gesture.direction * _SlideMotion.gestureTravel * (1.0 - a);
      case _Phase.commit:
        final c = _SlideMotion.curve.transform(1.0 - a);
        return lerpDouble(_lastTravel, _Gesture.direction, c)!;
      case _Phase.idle:
        // Ida y vuelta con botón: siempre por la derecha.
        return 1.0 - _SlideMotion.progress(widget.animation);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.animation,
      child: widget.child,
      builder: (context, child) {
        final travel = _travel();
        final radius =
            _SlideMotion.cornerRadius * clampDouble(travel.abs() / _SlideMotion.radiusSettleTravel, 0.0, 1.0);
        return FractionalTranslation(
          translation: Offset(travel, 0.0),
          child: radius == 0 ? child : ClipRRect(borderRadius: BorderRadius.circular(radius), child: child),
        );
      },
    );
  }
}

/// La pantalla de debajo: se aparta, se encoge y se oscurece mientras la otra entra.
class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.route, required this.secondaryAnimation, required this.child});
  final ModalRoute<dynamic>? route;
  final Animation<double> secondaryAnimation;
  final Widget? child;

  double _coverage() {
    final raw = clampDouble(secondaryAnimation.value, 0.0, 1.0);
    final r = route;
    if (r != null && r.popGestureInProgress) {
      final committed = _Gesture.committedTravel;
      if (committed != null) {
        final c = _SlideMotion.curve.transform(1.0 - raw);
        return (1.0 - committed) * (1.0 - c);
      }
      if (r.isCurrent) return 0.0;
      return 1.0 - _SlideMotion.gestureTravel * (1.0 - raw);
    }
    return _SlideMotion.progress(secondaryAnimation);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: secondaryAnimation,
      child: ClipRect(clipBehavior: Clip.antiAlias, child: child),
      builder: (context, child) {
        final u = _coverage();
        if (u <= 0) return child!;
        final scaleU = u < 0.06 ? 0.0 : u;
        final r = route;
        final direction = r != null && r.popGestureInProgress ? _Gesture.direction : 1.0;
        return Stack(
          fit: StackFit.passthrough,
          children: [
            ColoredBox(
              color: AppColors.bg,
              child: FractionalTranslation(
                translation: Offset(-direction * _SlideMotion.parallax * u, 0.0),
                child: Transform.scale(
                  scale: 1.0 - (1.0 - _SlideMotion.belowMinScale) * scaleU,
                  alignment: _SlideMotion.belowAlignment,
                  child: child,
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: ColoredBox(color: Colors.black.withValues(alpha: _SlideMotion.scrimMaxAlpha * u)),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Escucha el gesto de atrás predictivo de Android y lo traslada a la ruta.
class _BackGesture extends StatefulWidget {
  const _BackGesture({required this.route, required this.builder});
  final PageRoute<dynamic> route;
  final Widget Function(BuildContext context, _Phase phase) builder;

  @override
  State<_BackGesture> createState() => _BackGestureState();
}

class _BackGestureState extends State<_BackGesture> with WidgetsBindingObserver {
  bool get _enabled => widget.route.isCurrent && widget.route.popGestureEnabled;

  _Phase _phase = _Phase.idle;
  set _setPhase(_Phase p) {
    if (_phase != p && mounted) setState(() => _phase = p);
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    if (backEvent.isButtonEvent || !_enabled) return false;
    _setPhase = _Phase.start;
    _Gesture.direction = backEvent.swipeEdge == SwipeEdge.right ? -1.0 : 1.0;
    _Gesture.committedTravel = null;
    widget.route.handleStartBackGesture(progress: 1 - _SlideMotion.gestureProgress(backEvent.progress));
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) {
    _setPhase = _Phase.update;
    widget.route.handleUpdateBackGestureProgress(progress: 1 - _SlideMotion.gestureProgress(backEvent.progress));
  }

  @override
  void handleCancelBackGesture() {
    _setPhase = _Phase.cancel;
    widget.route.handleCancelBackGesture();
  }

  @override
  void handleCommitBackGesture() {
    _setPhase = _Phase.commit;
    final a = clampDouble(widget.route.animation?.value ?? 1.0, 0.0, 1.0);
    _Gesture.committedTravel = _SlideMotion.gestureTravel * (1.0 - a);
    widget.route.handleCommitBackGesture();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final phase = widget.route.popGestureInProgress ? _phase : _Phase.idle;
    return widget.builder(context, phase);
  }
}
