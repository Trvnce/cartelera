import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'ticket_reader.dart';

/// Un pase de Wallet (.pkpass): lo que hace falta para enseñarlo y para leer sus datos.
/// El archivo es un zip con un `pass.json`; el código no viene dibujado, sino como texto
/// ([code]) y un tipo ([format]), y la app lo pinta al enseñar la entrada.
class WalletPass {
  const WalletPass({required this.text, this.code, this.format = 'qr', this.altText, this.date});

  /// Contenido del código (lo que lee el lector de la puerta).
  final String? code;

  /// `qr`, `pdf417`, `aztec` o `code128`.
  final String format;

  /// Texto que acompaña al código (el localizador, normalmente).
  final String? altText;

  /// Los campos del pase, uno por línea («Sala: 3»), para el lector de entradas.
  final String text;

  /// Día y hora del evento, si el pase los declara (`relevantDate`), en hora local.
  final DateTime? date;
}

const _formats = {
  'PKBarcodeFormatQR': 'qr',
  'PKBarcodeFormatPDF417': 'pdf417',
  'PKBarcodeFormatAztec': 'aztec',
  'PKBarcodeFormatCode128': 'code128',
};

/// Abre un .pkpass. `null` si no es un pase (no es un zip o no trae `pass.json`).
WalletPass? readWalletPass(Uint8List bytes) {
  try {
    final zip = ZipDecoder().decodeBytes(bytes);
    final entry = zip.findFile('pass.json');
    if (entry == null) return null;
    final json = jsonDecode(utf8.decode(entry.content as List<int>, allowMalformed: true));
    if (json is! Map<String, dynamic>) return null;

    // Códigos: `barcodes` (lista, el primero que se sepa pintar) o el antiguo `barcode`.
    final codes = [
      if (json['barcodes'] is List) ...(json['barcodes'] as List).whereType<Map<String, dynamic>>(),
      if (json['barcode'] is Map<String, dynamic>) json['barcode'] as Map<String, dynamic>,
    ];
    String? code, alt;
    var format = 'qr';
    for (final c in codes) {
      final f = _formats[c['format']];
      final m = c['message'];
      if (f == null || m is! String || m.isEmpty) continue;
      code = m;
      format = f;
      alt = c['altText'] is String ? c['altText'] as String : null;
      break;
    }

    final lines = <String>[];
    void add(Object? v) {
      if (v is String && v.trim().isNotEmpty) lines.add(v.trim());
    }

    add(json['organizationName']);
    add(json['logoText']);
    add(json['description']);
    for (final style in const ['eventTicket', 'generic', 'boardingPass', 'coupon', 'storeCard']) {
      final s = json[style];
      if (s is! Map<String, dynamic>) continue;
      for (final group in const ['headerFields', 'primaryFields', 'secondaryFields', 'auxiliaryFields', 'backFields']) {
        final fields = s[group];
        if (fields is! List) continue;
        for (final f in fields.whereType<Map<String, dynamic>>()) {
          final label = f['label'];
          final value = f['value'];
          if (value == null || '$value'.trim().isEmpty) continue;
          // Los textos largos del reverso (condiciones) no ayudan a leer la entrada.
          if (group == 'backFields' && '$value'.length > 80) continue;
          lines.add(label is String && label.trim().isNotEmpty ? '${label.trim()}: $value' : '$value');
        }
      }
    }
    final relevant = json['relevantDate'];
    final date = relevant is String ? DateTime.tryParse(relevant)?.toLocal() : null;
    return WalletPass(text: lines.join('\n'), code: code, format: format, altText: alt, date: date);
  } catch (_) {
    return null;
  }
}

/// Lee una entrada que es un pase de Wallet. `null` si el archivo no es un pase.
TicketRead? readTicketPass(Uint8List bytes, DateTime now) {
  final pass = readWalletPass(bytes);
  if (pass == null) return null;
  final r = parseTicketText(pass.text, now);
  final d = pass.date;
  if (d == null) return r;
  // El día y la hora que declara el pase mandan sobre los que se lean de sus campos.
  return TicketRead(
    title: r.title,
    date: DateTime(d.year, d.month, d.day),
    hour: d.hour,
    minute: d.minute,
    room: r.room,
    seats: r.seats,
    count: r.count,
    text: r.text,
    titleGuesses: r.titleGuesses,
  );
}
