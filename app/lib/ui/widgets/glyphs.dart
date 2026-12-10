import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

/// Iconos del rediseño, dibujados con el mismo trazo fino (1,6 sobre 20) que el prototipo,
/// para que no dependan de ninguna familia de iconos.
enum Glyph { search, refresh, bell, sources, settings, heart, heartFilled, chevronLeft, play, check, close, plus }

class GlyphIcon extends StatelessWidget {
  const GlyphIcon(this.glyph, {super.key, this.size = 20, this.color, this.stroke = 1.6});

  final Glyph glyph;
  final double size;
  final Color? color;

  /// Grosor del trazo en unidades del lienzo de 20.
  final double stroke;

  @override
  Widget build(BuildContext context) {
    final c = color ?? IconTheme.of(context).color ?? AppColors.cream;
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _GlyphPainter(glyph, c, stroke)),
    );
  }
}

class _GlyphPainter extends CustomPainter {
  _GlyphPainter(this.glyph, this.color, this.stroke);

  final Glyph glyph;
  final Color color;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 20;
    canvas.scale(k);
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    switch (glyph) {
      case Glyph.search:
        canvas.drawCircle(const Offset(8.6, 8.6), 5.4, p);
        canvas.drawLine(const Offset(12.8, 12.8), const Offset(17, 17), p);
      case Glyph.refresh:
        // Arco de casi una vuelta que acaba en la esquina de arriba a la derecha.
        final r = Rect.fromCircle(center: const Offset(10, 10), radius: 6.2);
        canvas.drawArc(r, -math.pi / 4.6, -math.pi * 1.62, false, p);
        canvas.drawPath(
          Path()
            ..moveTo(16.4, 3.2)
            ..lineTo(16.4, 6.8)
            ..lineTo(12.8, 6.8),
          p,
        );
      case Glyph.bell:
        canvas.drawPath(
          Path()
            ..moveTo(5, 8.5)
            ..arcToPoint(const Offset(15, 8.5), radius: const Radius.circular(5))
            ..cubicTo(15, 12.5, 16.5, 13.5, 16.5, 13.5)
            ..lineTo(3.5, 13.5)
            ..cubicTo(3.5, 13.5, 5, 12.5, 5, 8.5)
            ..close(),
          p,
        );
        canvas.drawPath(
          Path()
            ..moveTo(8.3, 16.2)
            ..arcToPoint(const Offset(11.7, 16.2), radius: const Radius.circular(1.8), clockwise: false),
          p,
        );
      case Glyph.sources:
        canvas.drawRRect(RRect.fromLTRBR(3, 3.5, 17, 9, const Radius.circular(1)), p);
        canvas.drawRRect(RRect.fromLTRBR(3, 11, 17, 16.5, const Radius.circular(1)), p);
        final dot = Paint()..color = color;
        canvas.drawCircle(const Offset(6, 6.25), stroke * 0.6, dot);
        canvas.drawCircle(const Offset(6, 13.75), stroke * 0.6, dot);
      case Glyph.settings:
        // Dos deslizadores, con el pomo a distinta altura.
        canvas.drawLine(const Offset(3, 6.5), const Offset(17, 6.5), p);
        canvas.drawLine(const Offset(3, 13.5), const Offset(17, 13.5), p);
        final knob = Paint()..color = AppColors.bg;
        for (final c in const [Offset(12.5, 6.5), Offset(7.5, 13.5)]) {
          canvas.drawCircle(c, 2.4, knob);
          canvas.drawCircle(c, 2.4, p);
        }
      case Glyph.heart:
      case Glyph.heartFilled:
        final heart = Path()
          ..moveTo(10, 16.3)
          ..cubicTo(4.2, 12.4, 2.6, 9.4, 2.9, 7.0)
          ..cubicTo(3.2, 4.6, 5.2, 3.4, 7.0, 3.6)
          ..cubicTo(8.4, 3.7, 9.4, 4.6, 10, 5.8)
          ..cubicTo(10.6, 4.6, 11.6, 3.7, 13.0, 3.6)
          ..cubicTo(14.8, 3.4, 16.8, 4.6, 17.1, 7.0)
          ..cubicTo(17.4, 9.4, 15.8, 12.4, 10, 16.3)
          ..close();
        if (glyph == Glyph.heartFilled) canvas.drawPath(heart, Paint()..color = color);
        canvas.drawPath(heart, p);
      case Glyph.chevronLeft:
        canvas.drawPath(
          Path()
            ..moveTo(12.2, 3.9)
            ..lineTo(6.1, 10)
            ..lineTo(12.2, 16.1),
          p,
        );
      case Glyph.play:
        canvas.drawPath(
          Path()
            ..moveTo(4, 2.5)
            ..lineTo(4, 17.5)
            ..lineTo(17, 10)
            ..close(),
          Paint()..color = color,
        );
      case Glyph.check:
        canvas.drawPath(
          Path()
            ..moveTo(3.3, 10.7)
            ..lineTo(8, 15)
            ..lineTo(16.7, 5),
          p,
        );
      case Glyph.close:
        canvas.drawLine(const Offset(5, 5), const Offset(15, 15), p);
        canvas.drawLine(const Offset(15, 5), const Offset(5, 15), p);
      case Glyph.plus:
        canvas.drawLine(const Offset(10, 3.5), const Offset(10, 16.5), p);
        canvas.drawLine(const Offset(3.5, 10), const Offset(16.5, 10), p);
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter old) => old.glyph != glyph || old.color != color || old.stroke != stroke;
}

/// Estrellita de cuatro puntas, rellena, que marca los pases especiales (ciclo,
/// presentación, festival…) junto a su rótulo.
class SpecialStar extends StatelessWidget {
  const SpecialStar({super.key, this.size = 9, this.color = AppColors.amber});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) =>
      SizedBox.square(dimension: size, child: CustomPaint(painter: _StarPainter(color)));
}

class _StarPainter extends CustomPainter {
  _StarPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height, cx = w / 2, cy = h / 2;
    const k = 0.16; // cintura: cuanto menor, puntas más finas
    final path = Path()
      ..moveTo(cx, 0)
      ..quadraticBezierTo(cx + w * k, cy - h * k, w, cy)
      ..quadraticBezierTo(cx + w * k, cy + h * k, cx, h)
      ..quadraticBezierTo(cx - w * k, cy + h * k, 0, cy)
      ..quadraticBezierTo(cx - w * k, cy - h * k, cx, 0)
      ..close();
    canvas.drawPath(path, Paint()..color = color..isAntiAlias = true);
  }

  @override
  bool shouldRepaint(_StarPainter old) => old.color != color;
}

/// Los tres puntos de Letterboxd (naranja, verde, azul), solapados.
class LetterboxdMark extends StatelessWidget {
  const LetterboxdMark({super.key, this.size = 8});
  final double size;

  static const _colors = [Color(0xFFFF8000), Color(0xFF00E054), Color(0xFF40BCF4)];

  @override
  Widget build(BuildContext context) {
    final step = size - size * 2.5 / 8;
    return SizedBox(
      width: size + step * 2,
      height: size,
      child: Stack(
        children: [
          for (var i = 0; i < 3; i++)
            Positioned(
              left: step * i,
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(color: _colors[i], shape: BoxShape.circle),
              ),
            ),
        ],
      ),
    );
  }
}

/// Texto en vertical a lo largo del margen, como los datos impresos en el borde de un
/// negativo: cada dato por su lado y repartidos a lo largo del cartel (el primero arriba,
/// el último abajo; con uno solo, arriba). [upwards] = se lee de abajo arriba (margen
/// izquierdo); si no, de arriba abajo (margen derecho).
class VerticalText extends StatelessWidget {
  const VerticalText(this.parts, {super.key, this.upwards = false, this.color = AppColors.muted, this.width = 14});

  final List<String> parts;
  final bool upwards;
  final Color color;
  final double width;

  @override
  Widget build(BuildContext context) {
    final items = [for (final p in parts) if (p.trim().isNotEmpty) p.trim().toUpperCase()];
    // Leído de abajo arriba, el principio de la fila queda abajo: se le da la vuelta para
    // que el primer dato siga arriba.
    final ordered = upwards ? items.reversed.toList() : items;
    final style = AppType.label(10, color: color);
    Widget text(String t) => Text(
          t,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          softWrap: false,
          textScaler: TextScaler.noScaling,
          style: style,
        );
    return SizedBox(
      width: width,
      child: RotatedBox(
        quarterTurns: upwards ? 3 : 1,
        child: items.length <= 1
            ? Align(
                alignment: upwards ? Alignment.centerRight : Alignment.centerLeft,
                child: items.isEmpty ? const SizedBox.shrink() : text(items.first),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (var i = 0; i < ordered.length; i++) ...[
                    if (i > 0) const SizedBox(width: 14),
                    // Cada dato cabe en un tramo proporcional a su largo: si no caben todos,
                    // se recorta el más largo antes que los cortos.
                    Flexible(flex: ordered[i].length.clamp(1, 80), child: text(ordered[i])),
                  ],
                ],
              ),
      ),
    );
  }
}

/// Rótulo pequeño en mono y mayúsculas (el «.mono» del prototipo).
class MonoText extends StatelessWidget {
  const MonoText(this.text, {super.key, this.color = AppColors.muted, this.size = 10, this.maxLines = 1, this.align});

  final String text;
  final Color color;
  final double size;
  final int maxLines;
  final TextAlign? align;

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      textAlign: align,
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
      style: AppType.label(size, color: color),
    );
  }
}

/// Filete de 1 px.
const hairline = BorderSide(color: AppColors.outline);
