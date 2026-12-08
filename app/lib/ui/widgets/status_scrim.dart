import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../adaptive.dart';
import '../theme.dart';

/// Franja de la barra de estado que queda a la vista cuando la cabecera se esconde al
/// hacer scroll. La cabecera entra y sale por encima de ella, así que no cambia nunca:
/// - **Android**: un degradado negro que oscurece la barra de estado y se apaga un poco
///   por debajo, para que los iconos se lean sobre cualquier cartel.
/// - **iOS**: el material de las barras de iOS: lo de debajo se ve desenfocado a través
///   de un negro translúcido.
class StatusBarScrim extends StatelessWidget {
  const StatusBarScrim({super.key, required this.statusHeight});

  /// Alto de la barra de estado (`MediaQuery.paddingOf(context).top`).
  final double statusHeight;

  /// Cuánto baja el degradado de Android por debajo de la barra de estado.
  static const fade = 36.0;

  @override
  Widget build(BuildContext context) {
    if (statusHeight <= 0) return const SizedBox.shrink();
    return RepaintBoundary(child: isCupertino(context) ? _ios() : _android());
  }

  Widget _android() {
    final h = statusHeight + fade;
    return SizedBox(
      height: h,
      width: double.infinity,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [0, statusHeight / h, 1],
            colors: [
              AppColors.bg.withValues(alpha: 0.86),
              AppColors.bg.withValues(alpha: 0.55),
              AppColors.bg.withValues(alpha: 0),
            ],
          ),
        ),
      ),
    );
  }

  Widget _ios() {
    return SizedBox(
      height: statusHeight,
      width: double.infinity,
      child: ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
          child: ColoredBox(color: AppColors.bg.withValues(alpha: 0.62)),
        ),
      ),
    );
  }
}
