import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'qr_reader.dart';
import 'ticket_reader.dart';

/// Una línea de texto leída de una imagen, con su sitio (en píxeles o en cualquier unidad
/// común a toda la imagen, con el origen arriba a la izquierda).
class ScanLine {
  const ScanLine(this.text, {this.x = 0, this.y = 0, this.w = 0, this.h = 0});
  final String text;
  final double x, y, w, h;
}

/// Lo que el móvil ve en una imagen: el texto, línea a línea con su sitio, y los códigos
/// (QR, PDF417, Aztec, de barras…) con su contenido.
class ImageScan {
  const ImageScan({this.lines = const [], this.codes = const []});
  final List<ScanLine> lines;
  final List<TicketCode> codes;

  /// El texto tal como se lee en el papel: por filas, de izquierda a derecha.
  String get text => layoutText(lines);
}

/// Lee una imagen (captura o foto de una entrada) en el propio móvil, sin enviarla a ningún
/// sitio: en Android con ML Kit y en iPhone con Vision, por el canal `cartelera/ticket_ocr`
/// (TicketOcr.kt y AppDelegate.swift).
class TicketOcr {
  static const _channel = MethodChannel('cartelera/ticket_ocr');

  /// Sustituible en las pruebas: recibe la ruta de la imagen y devuelve lo leído.
  static Future<ImageScan?> Function(String path) scan = _native;

  /// Por qué no respondió el lector del móvil la última vez (`null` si respondió). Se
  /// enseña en «Revisa la entrada» para saber qué pasa en un móvil concreto.
  static String? lastProblem;

  static Future<ImageScan?> _native(String path) async {
    lastProblem = null;
    try {
      final r = await _channel.invokeMethod<Map<Object?, Object?>>('scan', {'path': path});
      if (r == null) return null;
      if (r['problem'] is String) lastProblem = r['problem'] as String;
      double n(Object? v) => v is num ? v.toDouble() : 0;
      return ImageScan(
        lines: [
          for (final l in (r['lines'] as List? ?? const []).whereType<Map<Object?, Object?>>())
            if (l['t'] is String && (l['t'] as String).trim().isNotEmpty)
              ScanLine(l['t'] as String, x: n(l['x']), y: n(l['y']), w: n(l['w']), h: n(l['h'])),
        ],
        codes: [
          for (final c in (r['codes'] as List? ?? const []).whereType<Map<Object?, Object?>>())
            if (c['v'] is String && (c['v'] as String).isNotEmpty)
              TicketCode(c['v'] as String, c['f'] is String ? c['f'] as String : 'qr'),
        ],
      );
    } on PlatformException catch (e) {
      lastProblem = e.message ?? e.code;
      return null;
    } on MissingPluginException {
      lastProblem = 'este aparato no tiene lector';
      return null; // escritorio y pruebas: no hay lector
    } catch (e) {
      lastProblem = '$e';
      return null;
    }
  }

  /// Carpeta para la copia temporal de la imagen: la de caché de la app (la «temporal del
  /// sistema» no siempre se puede escribir en un móvil).
  static Future<Directory> _tmpDir() async {
    try {
      return await getTemporaryDirectory();
    } catch (_) {
      return Directory.systemTemp;
    }
  }

  /// Lee una imagen que está en memoria (la copia a un archivo temporal).
  static Future<ImageScan?> scanBytes(Uint8List bytes, {String ext = '.png'}) async {
    File? tmp;
    try {
      tmp = File('${(await _tmpDir()).path}/ticket-scan-${DateTime.now().microsecondsSinceEpoch}$ext');
      await tmp.writeAsBytes(bytes, flush: true);
      return await scan(tmp.path);
    } catch (e) {
      lastProblem = 'no se pudo copiar la imagen ($e)';
      return null;
    } finally {
      try {
        await tmp?.delete();
      } catch (_) {}
    }
  }
}

/// Ordena las líneas leídas de una imagen como se leen en el papel. El lector las devuelve
/// por bloques (una columna entera y luego la otra), y así «Sala» queda lejos de su «3»:
/// aquí se juntan en la misma fila las que están a la misma altura, de izquierda a derecha.
/// Cada fila es una lista de «casillas»: los trozos casi pegados son palabras de la misma
/// frase (un PDF las da sueltas) y forman una sola casilla; con un hueco de verdad en
/// medio, son casillas distintas.
List<List<ScanLine>> layoutRows(List<ScanLine> lines) {
  final all = [for (final l in lines) if (l.text.trim().isNotEmpty) l];
  if (all.isEmpty) return const [];
  // Sin medidas (pruebas, lector antiguo): en el orden en que llegan.
  if (all.every((l) => l.h <= 0)) return [for (final l in all) [l]];
  all.sort((a, b) => (a.y + a.h / 2).compareTo(b.y + b.h / 2));
  final rows = <List<ScanLine>>[];
  for (final l in all) {
    final mid = l.y + l.h / 2;
    List<ScanLine>? home;
    if (rows.isNotEmpty) {
      final row = rows.last;
      // Misma fila si el centro de la línea cae dentro de la altura de alguna de la fila
      // (y el de esa dentro de la suya): letras de tamaños parecidos a la misma altura.
      for (final o in row) {
        final omid = o.y + o.h / 2;
        if (mid > o.y && mid < o.y + o.h && omid > l.y && omid < l.y + l.h) {
          home = row;
          break;
        }
      }
    }
    home == null ? rows.add([l]) : home.add(l);
  }
  final out = <List<ScanLine>>[];
  for (final row in rows) {
    row.sort((a, b) => a.x.compareTo(b.x));
    final cells = <ScanLine>[];
    for (final l in row) {
      final last = cells.isEmpty ? null : cells.last;
      final gap = last == null ? 0.0 : l.x - (last.x + last.w);
      final h = last == null || l.h < last.h ? l.h : last.h;
      if (last != null && last.w > 0 && gap < h * 0.8) {
        final top = l.y < last.y ? l.y : last.y;
        final bottom = l.y + l.h > last.y + last.h ? l.y + l.h : last.y + last.h;
        cells[cells.length - 1] = ScanLine(
          '${last.text.trim()} ${l.text.trim()}',
          x: last.x,
          y: top,
          w: l.x + l.w - last.x,
          h: bottom - top,
        );
      } else {
        cells.add(l);
      }
    }
    out.add(cells);
  }
  return out;
}

/// El texto de [layoutRows]: una fila por línea y un tabulador entre casillas.
String layoutText(List<ScanLine> lines) =>
    [for (final row in layoutRows(lines)) row.map((l) => l.text.trim()).join('\t')].join('\n');

/// Las frases de letra más grande, de mayor a menor: en una entrada, el título de la
/// película suele ser de lo que más destaca.
List<String> biggestLines(List<ScanLine> lines, {int max = 8}) {
  final sized = [
    for (final row in layoutRows(lines))
      for (final l in row)
        if (l.h > 0 && l.text.trim().length >= 2) l,
  ];
  // Orden estable: a igual tamaño (con un margen), la que va antes en el papel.
  final order = {for (var i = 0; i < sized.length; i++) sized[i]: i};
  sized.sort((a, b) {
    final big = a.h > b.h ? a.h : b.h;
    if ((a.h - b.h).abs() > big * 0.12) return b.h.compareTo(a.h);
    return order[a]!.compareTo(order[b]!);
  });
  return [for (final l in sized.take(max)) l.text.trim()];
}

/// Lee una entrada en imagen: sus datos y sus códigos. `null` si no se reconoce nada.
/// Si el lector del móvil no encuentra el código (o no responde), lo busca el lector
/// propio (qr_reader.dart).
Future<TicketRead?> readTicketImage(Uint8List bytes, String fileName, DateTime now) async {
  final dot = fileName.lastIndexOf('.');
  final ext = dot < 0 ? '.jpg' : fileName.substring(dot).toLowerCase();
  final scan = await TicketOcr.scanBytes(bytes, ext: ext);
  var codes = scan?.codes ?? const <TicketCode>[];
  if (codes.isEmpty) codes = await qrInFile(bytes);
  final text = scan?.text ?? '';
  if (text.trim().isEmpty && codes.isEmpty) return null;
  return parseTicketText(text, now, big: biggestLines(scan?.lines ?? const [])).withCodes(codes);
}

/// Los QR de una imagen con el lector propio, fuera del hilo de la interfaz.
Future<List<TicketCode>> qrInFile(Uint8List bytes) async {
  try {
    return await compute(findQrInFile, bytes);
  } catch (_) {
    return const [];
  }
}
