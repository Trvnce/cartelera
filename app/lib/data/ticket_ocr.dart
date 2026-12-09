import 'dart:io';

import 'package:flutter/services.dart';

import 'ticket_reader.dart';

/// Lee el texto de una imagen (captura o foto de una entrada) en el propio móvil, sin
/// enviarla a ningún sitio: en Android con ML Kit y en iPhone con Vision, por el canal
/// `cartelera/ticket_ocr` (MainActivity.kt y AppDelegate.swift).
class TicketOcr {
  static const _channel = MethodChannel('cartelera/ticket_ocr');

  /// Sustituible en las pruebas: recibe la ruta de la imagen y devuelve su texto.
  static Future<String?> Function(String path) recognize = _native;

  static Future<String?> _native(String path) async {
    try {
      return await _channel.invokeMethod<String>('text', {'path': path});
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null; // escritorio y pruebas: no hay lector
    }
  }
}

/// Lee una entrada en imagen. `null` si no se reconoce ningún texto.
Future<TicketRead?> readTicketImage(
  Uint8List bytes,
  String fileName,
  DateTime now,
) async {
  File? tmp;
  try {
    final dir = Directory.systemTemp;
    final dot = fileName.lastIndexOf('.');
    final ext = dot < 0 ? '.jpg' : fileName.substring(dot).toLowerCase();
    tmp = File('${dir.path}/ticket-ocr$ext');
    await tmp.writeAsBytes(bytes, flush: true);
    final text = await TicketOcr.recognize(tmp.path);
    if (text == null || text.trim().isEmpty) return null;
    return parseTicketText(text, now);
  } catch (_) {
    return null;
  } finally {
    try {
      await tmp?.delete();
    } catch (_) {}
  }
}
