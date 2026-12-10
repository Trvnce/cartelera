import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:zxing2/qrcode.dart';

import 'tickets.dart';

/// Segundo lector de QR, escrito en Dart: no depende del lector del móvil (ML Kit, Vision),
/// así que funciona igual en cualquier aparato. Se usa cuando el del móvil no responde o no
/// encuentra nada. Solo entiende QR, que es lo que llevan casi todas las entradas.

/// Los QR de una imagen codificada (PNG, JPG, WebP…), de arriba abajo. Vacío si no hay
/// ninguno o el formato no se puede abrir.
List<TicketCode> findQrInFile(Uint8List bytes) {
  try {
    final image = img.decodeImage(bytes);
    if (image == null) return const [];
    return findQrInImage(image);
  } catch (_) {
    return const [];
  }
}

/// Los QR de una página ya dibujada, en BGRA (como la entrega pdfrx).
List<TicketCode> findQrInBgra((Uint8List, int, int) a) {
  try {
    return findQrInImage(
      img.Image.fromBytes(width: a.$2, height: a.$3, bytes: a.$1.buffer, numChannels: 4, order: img.ChannelOrder.bgra),
    );
  } catch (_) {
    return const [];
  }
}

/// Busca todos los QR de la imagen: lee uno, lo tapa de blanco y vuelve a buscar (un PDF
/// con varias entradas lleva uno por entrada).
List<TicketCode> findQrInImage(img.Image source, {int max = 8}) {
  // Demasiado grande no ayuda y tarda: como mucho 2000 px de lado.
  var image = source;
  final longest = image.width > image.height ? image.width : image.height;
  if (longest > 2000) {
    image = img.copyResize(
      image,
      width: (image.width * 2000 / longest).round(),
      height: (image.height * 2000 / longest).round(),
      interpolation: img.Interpolation.average,
    );
  }
  final w = image.width, h = image.height;
  // A grises sobre blanco (la transparencia de una captura cuenta como papel).
  final argb = Int32List(w * h);
  var i = 0;
  for (final p in image) {
    final a = p.maxChannelValue == 0 ? 1.0 : p.a / p.maxChannelValue;
    int mix(num c) => (c * 255 / p.maxChannelValue * a + 255 * (1 - a)).round().clamp(0, 255);
    argb[i++] = 0xff000000 | (mix(p.r) << 16) | (mix(p.g) << 8) | mix(p.b);
  }

  final found = <(double, double, String)>[];
  final hints = DecodeHints()..put(DecodeHintType.tryHarder);
  for (var n = 0; n < max; n++) {
    Result? r;
    for (final hybrid in const [true, false]) {
      try {
        final src = RGBLuminanceSource(w, h, argb);
        r = QRCodeReader().decode(BinaryBitmap(hybrid ? HybridBinarizer(src) : GlobalHistogramBinarizer(src)), hints: hints);
        break;
      } catch (_) {
        // No hay (más) códigos con esta forma de pasar a blanco y negro: se prueba la otra.
      }
    }
    if (r == null || r.resultPoints.isEmpty) break;
    var x0 = double.infinity, y0 = double.infinity, x1 = -1.0, y1 = -1.0;
    for (final p in r.resultPoints) {
      if (p.x < x0) x0 = p.x;
      if (p.y < y0) y0 = p.y;
      if (p.x > x1) x1 = p.x;
      if (p.y > y1) y1 = p.y;
    }
    if (r.text.isNotEmpty && !found.any((f) => f.$3 == r!.text)) found.add((y0, x0, r.text));
    // Se tapa el código (con margen: las esquinas leídas son los centros de sus marcas).
    final m = ((x1 - x0) > (y1 - y0) ? (x1 - x0) : (y1 - y0)) * 0.3 + 4;
    final left = (x0 - m).floor().clamp(0, w - 1), right = (x1 + m).ceil().clamp(0, w - 1);
    final top = (y0 - m).floor().clamp(0, h - 1), bottom = (y1 + m).ceil().clamp(0, h - 1);
    for (var y = top; y <= bottom; y++) {
      argb.fillRange(y * w + left, y * w + right + 1, 0xffffffff);
    }
  }
  found.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
  return [for (final f in found) TicketCode(f.$3)];
}
