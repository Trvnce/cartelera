import 'dart:math' as math;

import 'package:flutter/animation.dart';

/// Dónde está el cartel de una tarjeta y cuánto de él tapan la cabecera y la barra:
/// de ahí sale (y ahí vuelve) el cartel de la ficha.
class FlightInfo {
  const FlightInfo({required this.rect, this.clipTop = 0, this.clipBottom = 0});

  /// Rectángulo del cartel en coordenadas globales.
  final Rect rect;

  /// Fracción del cartel tapada por arriba y por abajo (0–0,95).
  final double clipTop;
  final double clipBottom;
}

/// Busca el cartel de una película en la pantalla anterior (o null si ya no se ve).
typedef FlightLocator = FlightInfo? Function();

/// Recorte y tope del vuelo, como en el prototipo: si la tarjeta está más de [maxTravel]
/// por debajo del destino, o tapada en más del 90 %, el cartel sale desde [maxTravel] por
/// debajo del destino, sin recorte y con un fundido.
({Rect rect, double clipTop, double clipBottom, bool far}) planFlight(FlightInfo card, Rect hero,
    {double maxTravel = 300}) {
  final dy = card.rect.top - hero.top;
  final far = dy > maxTravel || card.clipTop + card.clipBottom > 0.9;
  if (!far) return (rect: card.rect, clipTop: card.clipTop, clipBottom: card.clipBottom, far: false);
  final top = hero.top + math.min(maxTravel.isFinite ? maxTravel : 300, math.max(0, dy));
  return (rect: Rect.fromLTWH(card.rect.left, top, card.rect.width, card.rect.height), clipTop: 0, clipBottom: 0, far: true);
}

/// Fracción tapada de [card] por encima de [winTop] y por debajo de [winBottom].
FlightInfo clipAgainst(Rect card, double winTop, double winBottom) {
  double f(double v) => v.clamp(0.0, 0.95);
  return FlightInfo(
    rect: card,
    clipTop: f((winTop - card.top) / card.height),
    clipBottom: f((card.bottom - winBottom) / card.height),
  );
}

/// Muelle subamortiguado (amortiguación 0,82, frecuencia 13 rad/s) muestreado en [span]
/// segundos, como el `linear()` del prototipo; termina exactamente en 1.
class SpringCurve extends Curve {
  const SpringCurve({this.zeta = 0.82, this.omega = 13, this.span = 0.62});

  final double zeta;
  final double omega;
  final double span;

  @override
  double transformInternal(double t) {
    if (t >= 1) return 1;
    final wd = omega * math.sqrt(1 - zeta * zeta);
    final x = t * span;
    return 1 - math.exp(-zeta * omega * x) * (math.cos(wd * x) + (zeta * omega / wd) * math.sin(wd * x));
  }
}

/// Curvas del rediseño.
abstract final class Curves2 {
  /// Entrada suave de casi todo (barra, pestañas, contenido).
  static const glide = Cubic(0.2, 0.9, 0.25, 1);

  /// Pastilla de pestaña: crece con un pequeño rebote.
  static const pop = Cubic(0.3, 1.5, 0.4, 1);

  /// Vuelta del cartel a su tarjeta.
  static const back = Cubic(0.3, 0.9, 0.3, 1);

  static const spring = SpringCurve();
}

/// 0 → 1 de [t] entre [from] y [from] + [length] (en las mismas unidades).
double phase(double t, double from, double length) => ((t - from) / length).clamp(0.0, 1.0);
