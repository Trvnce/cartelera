import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'motion.dart';
import 'theme.dart';

/// Arranque «Tirar del asa»: la app nace bajo una hoja amarilla, igual que la pantalla fija del
/// sistema (solo amarillo, sin logo: así no hay dos logos que tengan que casar). El logo entra
/// aquí, y cuando lo guardado está cargado el asa baja y se lleva la hoja entera. Mientras
/// espera, el asa da tironcitos.
class SplashGate extends StatefulWidget {
  const SplashGate({super.key, required this.listenable, required this.isReady, required this.child});

  /// Avisa cuando puede haber cambiado [isReady] (el modelo de la app).
  final Listenable listenable;

  /// `true` cuando lo guardado ya está cargado y se puede soltar la hoja.
  final bool Function() isReady;
  final Widget child;

  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate> with TickerProviderStateMixin {
  /// Entrada del logo sobre el amarillo: el cartel sube y aparece, y el asa detrás.
  late final _intro = AnimationController(vsync: this, duration: const Duration(milliseconds: 260));

  /// Tironcito de espera: baja un poco y vuelve, una vez cada 900 ms.
  late final _nudge = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  /// El tirón de verdad: asa, hoja y la app que termina de subir.
  late final _pull = AnimationController(vsync: this, duration: const Duration(milliseconds: 730));

  /// La entrada del logo y un instante quieto para que el gesto se lea.
  static const _beat = Duration(milliseconds: 440);
  static const _giveUp = Duration(seconds: 5);

  Timer? _beatTimer, _giveUpTimer;
  bool _gone = false;
  bool _started = false;
  bool _pulling = false;

  @override
  void initState() {
    super.initState();
    _pull.addStatusListener((s) {
      if (s == AnimationStatus.completed) setState(() => _gone = true);
    });
    _intro.forward();
    widget.listenable.addListener(_check);
    // Si al acabar la entrada lo guardado aún no está, tironcitos.
    _beatTimer = Timer(_beat, () {
      if (_started) return;
      if (widget.isReady()) {
        _start();
      } else {
        _nudge.repeat();
      }
    });
    // Pase lo que pase, la hoja no se queda puesta.
    _giveUpTimer = Timer(_giveUp, _start);
  }

  void _check() {
    // Antes del primer instante quieto no se suelta: lo hace el temporizador de arriba.
    if (widget.isReady() && _nudge.isAnimating) _start();
  }

  void _start() {
    if (_started) return;
    _started = true;
    _beatTimer?.cancel();
    _giveUpTimer?.cancel();
    _release();
  }

  /// Al llegar lo guardado, la app pinta la cartelera entera y ese fotograma es largo: si el
  /// tirón empezara a la vez, se lo comería. Se espera a que pase y entonces se suelta.
  Future<void> _release() async {
    await WidgetsBinding.instance.endOfFrame;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    _nudge.stop(); // se queda donde esté: el tirón sigue desde ahí, sin salto
    setState(() => _pulling = true);
    _pull.forward();
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_check);
    _beatTimer?.cancel();
    _giveUpTimer?.cancel();
    _intro.dispose();
    _nudge.dispose();
    _pull.dispose();
    super.dispose();
  }

  static double _seg(double ms, double from, double len) => ((ms - from) / len).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    if (_gone) return widget.child;
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        AnimatedBuilder(
          animation: _pull,
          child: widget.child,
          builder: (context, child) {
            if (reduce) return child!;
            final h = Motion.enter.transform(_seg(_pull.value * 730, 170, 560));
            return Transform.translate(
              offset: Offset(0, 22 * (1 - h)),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  child!,
                  // La app llega algo apagada y se enciende al quedar libre.
                  IgnorePointer(
                    child: ColoredBox(color: AppColors.bg.withValues(alpha: 0.65 * (1 - h))),
                  ),
                ],
              ),
            );
          },
        ),
        // Iconos del sistema oscuros mientras manda el amarillo.
        AnnotatedRegion<SystemUiOverlayStyle>(
          value: _pulling ? _light : _dark,
          child: AbsorbPointer(
            child: ExcludeSemantics(
              child: AnimatedBuilder(
                animation: Listenable.merge([_intro, _nudge, _pull]),
                builder: (context, _) {
                  final ms = _pull.value * 730;
                  if (reduce) {
                    return Opacity(
                      opacity: 1 - _seg(ms, 0, 220),
                      child: const CustomPaint(
                        painter: _SheetPainter(sheet: 0, bar: 0, poster: 0, posterIn: 1, barIn: 1),
                      ),
                    );
                  }
                  final size = MediaQuery.sizeOf(context);
                  final k = _seg(_nudge.value, 0, 0.6);
                  final nudge = 7 * Curves.easeInOut.transform(k < 0.5 ? k * 2 : 2 - k * 2);
                  final dip = 18 * Motion.standard.transform(_seg(ms, 0, 200));
                  final sheet = (size.height + 30) * Motion.exit.transform(_seg(ms, 150, 430));
                  final im = _intro.value * 260;
                  final posterIn = Motion.enter.transform(_seg(im, 0, 220));
                  final barIn = Motion.enter.transform(_seg(im, 70, 190));
                  return CustomPaint(
                    painter: _SheetPainter(
                      sheet: sheet,
                      bar: dip + nudge + 12 * (1 - barIn),
                      poster: dip * 0.45 + nudge * 0.3 + 12 * (1 - posterIn),
                      posterIn: posterIn,
                      barIn: barIn,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }

  static const _dark = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
    statusBarBrightness: Brightness.light,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.dark,
    systemNavigationBarContrastEnforced: false,
  );
  static const _light = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.light,
    systemNavigationBarContrastEnforced: false,
  );
}

/// La hoja amarilla con el logo «Asa» en el centro de la pantalla: el dibujo del icono
/// (lienzo de 108) ocupando 288 dp.
/// La geometría es la de branding/gen_icon.py; si cambia allí, cambia aquí.
class _SheetPainter extends CustomPainter {
  const _SheetPainter({
    required this.sheet,
    required this.bar,
    required this.poster,
    required this.posterIn,
    required this.barIn,
  });

  /// Cuánto ha bajado la hoja entera, y cuánto de más el asa y el cartel (dp).
  final double sheet, bar, poster;

  /// Cuánto han aparecido ya el cartel y el asa (0–1).
  final double posterIn, barIn;

  static const _k = 288 / 108;
  static const _poster = Rect.fromLTRB(39.82, 28.91, 68.18, 69.27);
  static const _bar = Rect.fromLTRB(39.82, 75.82, 68.18, 79.09);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Rect.fromLTWH(0, sheet, size.width, size.height), Paint()..color = AppColors.amber);
    Paint ink(double a) => Paint()..color = AppColors.onAmber.withValues(alpha: a);
    Rect place(Rect r, double dy) => Rect.fromLTRB(
      size.width / 2 + (r.left - 54) * _k,
      size.height / 2 + (r.top - 54) * _k + sheet + dy,
      size.width / 2 + (r.right - 54) * _k,
      size.height / 2 + (r.bottom - 54) * _k + sheet + dy,
    );
    canvas.drawRect(place(_poster, poster), ink(posterIn));
    final b = place(_bar, bar);
    canvas.drawRRect(RRect.fromRectAndRadius(b, Radius.circular(b.height / 2)), ink(barIn));
  }

  @override
  bool shouldRepaint(_SheetPainter old) =>
      old.sheet != sheet || old.bar != bar || old.poster != poster || old.posterIn != posterIn || old.barIn != barIn;
}
