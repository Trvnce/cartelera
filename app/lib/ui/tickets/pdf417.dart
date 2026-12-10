import 'dart:typed_data';

import 'package:barcode/barcode.dart';

/// PDF417 que los lectores sí leen.
///
/// El PDF417 del paquete `barcode` (2.2.9) calcula mal el indicador de la izquierda de
/// las filas 1, 4, 7…: usa `(filas - 3) ~/ 3` donde la norma dice `(filas - 1) ~/ 3`. Las
/// dos cuentas solo coinciden cuando el número de filas es múltiplo de 3; si no, el
/// lector de la puerta da el código por erróneo. Aquí se prueba con otras proporciones
/// (y, si hace falta, más corrección de errores) hasta dar con un código de 3, 6, 9…
/// filas, que sale idéntico a uno correcto.
class SafePdf417 extends Barcode {
  const SafePdf417({this.moduleHeight = 4});

  /// Alto de cada fila, en módulos (el paquete trae 2: códigos muy planos).
  final double moduleHeight;

  static final _cache = <String, Barcode>{};

  static const _ratios = [3.0, 2.5, 3.5, 2.0, 4.0, 4.5, 1.5, 5.0, 6.0, 1.0];

  Barcode _pick(Uint8List data) {
    final key = '$moduleHeight|${String.fromCharCodes(data)}';
    final hit = _cache[key];
    if (hit != null) return hit;
    Barcode? found;
    search:
    for (final level in const [Pdf417SecurityLevel.level2, Pdf417SecurityLevel.level3, Pdf417SecurityLevel.level4]) {
      for (final ratio in _ratios) {
        final b = Barcode.pdf417(securityLevel: level, moduleHeight: moduleHeight, preferredRatio: ratio);
        try {
          if (pdf417Rows(b, data) % 3 == 0) {
            found = b;
            break search;
          }
        } catch (_) {
          // No cabe con esa forma: se prueba la siguiente.
        }
      }
    }
    if (_cache.length > 50) _cache.clear();
    return _cache[key] = found ?? Barcode.pdf417(moduleHeight: moduleHeight);
  }

  @override
  Iterable<BarcodeElement> makeBytes(
    Uint8List data, {
    required double width,
    required double height,
    bool drawText = false,
    double? fontHeight,
    double? textPadding,
  }) => _pick(data).makeBytes(
    data,
    width: width,
    height: height,
    drawText: drawText,
    fontHeight: fontHeight,
    textPadding: textPadding,
  );

  @override
  Iterable<int> get charSet => Iterable<int>.generate(256);

  @override
  String get name => 'PDF417';

  @override
  int get maxLength => 990;
}

/// Filas de un PDF417 ya hecho: cada fila es una franja de barras con el mismo alto.
int pdf417Rows(Barcode b, Uint8List data) => b
    .makeBytes(data, width: 1000, height: 1000)
    .whereType<BarcodeBar>()
    .map((e) => e.top.toStringAsFixed(2))
    .toSet()
    .length;
