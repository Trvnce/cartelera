import 'dart:ui' show ImageFilter, lerpDouble;

import 'package:flutter/material.dart';

import '../adaptive.dart';
import '../theme.dart';

/// Franja de la barra de estado cuando la cabecera se esconde al hacer scroll.
///
/// Con la cabecera a la vista ([t] = 0) es negro liso, como la cabecera. Al esconderse
/// ([t] = 1) cambia según el sistema:
/// - **Android**: un degradado negro que oscurece la barra de estado y se apaga un poco
///   por debajo, para que los iconos se lean sobre cualquier cartel.
/// - **iOS**: el material de las barras de iOS: lo de debajo se ve desenfocado a través
///   de un negro translúcido.
///
/// Va dentro de un [Positioned] (o similar) que empieza arriba del todo; la altura la
/// pone ella.
class StatusBarScrim extends StatelessWidget {
  const StatusBarScrim({super.key, required this.t, required this.statusHeight});

  /// 0 = cabecera a la vista, 1 = cabecera escondida.
  final double t;

  /// Alto de la barra de estado (`MediaQuery.paddingOf(context).top`).
  final double statusHeight;

  /// Cuánto baja el degradado de Android por debajo de la barra de estado.
  static const fade = 36.0;

  @override
  Widget build(BuildContext context) {
    final k = t.clamp(0.0, 1.0);
    if (statusHeight <= 0) return const SizedBox.shrink();
    return isCupertino(context) ? _ios(k) : _android(k);
  }

  Widget _android(double k) {
    // La parte que baja de la barra crece con [k]: con la cabecera a la vista no tapa nada.
    final h = statusHeight + fade * k;
    final edge = statusHeight / h;
    return SizedBox(
      height: h,
      width: double.infinity,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [0, edge, 1],
            colors: [
              AppColors.bg.withValues(alpha: lerpDouble(1, 0.86, k)!),
              AppColors.bg.withValues(alpha: lerpDouble(1, 0.55, k)!),
              AppColors.bg.withValues(alpha: 0),
            ],
          ),
        ),
      ),
    );
  }

  Widget _ios(double k) {
    final tint = ColoredBox(color: AppColors.bg.withValues(alpha: lerpDouble(1, 0.62, k)!));
    return SizedBox(
      height: statusHeight,
      width: double.infinity,
      child: k == 0
          ? tint
          : ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 22 * k, sigmaY: 22 * k),
                child: tint,
              ),
            ),
    );
  }
}

/// Recorta lo que suba por encima de la barra de estado: la cabecera que se esconde se
/// mete bajo [StatusBarScrim] y no debe asomar a través del degradado o del desenfoque.
class BelowStatusBarClipper extends CustomClipper<Rect> {
  const BelowStatusBarClipper(this.top);
  final double top;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(0, top, size.width, size.height);

  @override
  bool shouldReclip(BelowStatusBarClipper old) => old.top != top;
}
