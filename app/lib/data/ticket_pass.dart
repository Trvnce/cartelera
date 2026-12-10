import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'ticket_reader.dart';

/// Un pase de Wallet (.pkpass): lo que hace falta para enseñarlo y para leer sus datos.
/// El archivo es un zip con un `pass.json`; el código no viene dibujado, sino como texto
/// ([code]) y un tipo ([format]), y la app lo pinta al enseñar la entrada.
///
/// Los datos vienen rotulados («Sala: 8», «Entradas: 8»), así que se leen campo a campo
/// y no adivinando sobre el texto, como con un PDF o una foto.
class WalletPass {
  const WalletPass({
    required this.text,
    this.code,
    this.format = 'qr',
    this.altText,
    this.date,
    this.hasTime = true,
    this.title,
    this.venue,
    this.room,
    this.seats,
    this.count,
  });

  /// Contenido del código (lo que lee el lector de la puerta).
  final String? code;

  /// `qr`, `pdf417`, `aztec` o `code128`.
  final String format;

  /// Texto que acompaña al código (el localizador, normalmente).
  final String? altText;

  /// Los campos del pase, uno por línea («Sala: 3»), para el lector de entradas.
  final String text;

  /// Día y hora del evento, en hora local.
  final DateTime? date;

  /// [date] trae la hora de verdad (no solo el día).
  final bool hasTime;

  /// La película, sin la versión pegada («VOSE …»).
  final String? title;

  /// El cine («Kinépolis Madrid Ciudad de la Imagen»).
  final String? venue;

  /// «Sala 8».
  final String? room;

  /// «Fila 14 · 8, 9 y 10».
  final String? seats;

  /// Cuántas entradas son (un solo código puede valer para varias).
  final int? count;

  /// El código, listo para guardarlo con la entrada.
  TicketCode? get ticketCode => code == null ? null : TicketCode(code!, format, _clean(altText));
}

const _formats = {
  'PKBarcodeFormatQR': 'qr',
  'PKBarcodeFormatPDF417': 'pdf417',
  'PKBarcodeFormatAztec': 'aztec',
  'PKBarcodeFormatCode128': 'code128',
};

/// Un campo del pase: su rótulo y su valor, ya como texto.
class _Field {
  const _Field(this.group, this.key, this.label, this.value, this.raw);
  final String group;
  final String key;
  final String label;
  final String value;
  final Map<String, dynamic> raw;

  /// Rótulo y clave, en minúsculas y sin tildes, para reconocer qué es.
  String get name => _fold('$label $key');
}

String? _clean(String? s) {
  final t = s?.replaceAll(RegExp(r'\s+'), ' ').trim();
  return t == null || t.isEmpty ? null : t;
}

String _fold(String s) => s
    .toLowerCase()
    .replaceAll(RegExp('[áà]'), 'a')
    .replaceAll(RegExp('[éè]'), 'e')
    .replaceAll(RegExp('[íì]'), 'i')
    .replaceAll(RegExp('[óò]'), 'o')
    .replaceAll(RegExp('[úùü]'), 'u');

/// «8.0» → «8»: hay pases que guardan los números enteros como decimales.
String _text(Object? v) {
  if (v is num) return v == v.roundToDouble() ? '${v.round()}' : '$v';
  final s = '$v'.trim();
  final m = RegExp(r'^(\d+)\.0+$').firstMatch(s);
  return m != null ? m[1]! : s;
}

final _roomName = RegExp(r'\b(?:sala|room|screen|hall)\b');
final _countName = RegExp(
  r'\b(?:entradas|tickets|cantidad|localidades|personas|asistentes|quantity|qty|n[ºo°.]?\s*(?:de\s+)?entradas)\b',
);
final _rowName = RegExp(r'\b(?:fila|row)\b');
final _seatName = RegExp(r'\b(?:butacas?|asientos?|seats?|localidad)\b');
final _titleName = RegExp(r'\b(?:pelicula|titulo|evento|film|movie|event|show|espectaculo|obra)\b');
final _venueWord = RegExp(
  r'\b(?:cines?|cinemas?|multicines|kin[eé]polis|cinesa|yelmo|ocine|mk2|odeon|renoir|verdi|golem|'
  r'filmoteca|cineteca|teatros?|auditorio)\b',
  caseSensitive: false,
);
final _company = RegExp(
  r'[\s,]+(?:group|grupo|n\.?\s?v\.?|s\.?\s?a\.?\s?u?\.?|s\.?\s?l\.?\s?u?\.?|gmbh|ltd\.?|inc\.?|b\.?v\.?)(?=[\s,]|$)',
  caseSensitive: false,
);

/// ¿Parece el nombre de un cine? Sin cifras largas ni frases.
bool _isVenue(String s) =>
    _venueWord.hasMatch(s) && s.length <= 60 && !RegExp(r'\d{3}|:|https?|www\.').hasMatch(s);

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

    final fields = <_Field>[];
    for (final style in const ['eventTicket', 'generic', 'boardingPass', 'coupon', 'storeCard']) {
      final s = json[style];
      if (s is! Map<String, dynamic>) continue;
      for (final group in const ['headerFields', 'primaryFields', 'secondaryFields', 'auxiliaryFields', 'backFields']) {
        final list = s[group];
        if (list is! List) continue;
        for (final f in list.whereType<Map<String, dynamic>>()) {
          final value = f['value'];
          if (value == null || _text(value).isEmpty) continue;
          final label = f['label'] is String ? (f['label'] as String).trim() : '';
          final key = f['key'] is String ? f['key'] as String : '';
          fields.add(_Field(group, key, label, _text(value), f));
        }
      }
    }

    final lines = <String>[];
    void add(Object? v) {
      if (v is String && v.trim().isNotEmpty) lines.add(v.trim());
    }

    add(json['organizationName']);
    add(json['logoText']);
    add(json['description']);
    for (final f in fields) {
      // Los textos largos del reverso (condiciones) no ayudan a leer la entrada.
      if (f.group == 'backFields' && f.value.length > 80) continue;
      lines.add(f.label.isNotEmpty ? '${f.label}: ${f.value}' : f.value);
    }

    final semantics = json['semantics'] is Map<String, dynamic> ? json['semantics'] as Map<String, dynamic> : const <String, dynamic>{};
    final front = fields.where((f) => f.group != 'backFields').toList();
    final all = [...front, ...fields.where((f) => f.group == 'backFields' && f.value.length <= 80)];

    // Día y hora: lo que diga el pase como dato del evento, luego los campos de fecha
    // (uno con el día y otro con la hora, a veces) y, por último, `relevantDate`.
    DateTime? when, day, time;
    var hasTime = true;
    final start = semantics['eventStartDate'];
    if (start is String) when = DateTime.tryParse(start)?.toLocal();
    if (when == null) {
      for (final f in front) {
        // `ignoresTimeZone`: la hora es la que pone, esté donde esté el móvil.
        final d = f.raw['ignoresTimeZone'] == true
            ? DateTime.tryParse(f.value.replaceFirst(RegExp(r'(?:[zZ]|[+-]\d\d(?::?\d\d)?)$'), ''))
            : DateTime.tryParse(f.value)?.toLocal();
        if (d == null || !RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(f.value)) continue;
        final ds = f.raw['dateStyle'], ts = f.raw['timeStyle'];
        final showsDay = ds != 'PKDateStyleNone' && (ds != null || ts == null);
        final showsTime = ts != 'PKDateStyleNone' && (ts != null || ds == null) && f.value.contains('T');
        if (showsDay) day ??= d;
        if (showsTime) time ??= d;
      }
      final relevant = json['relevantDate'];
      final r = relevant is String ? DateTime.tryParse(relevant)?.toLocal() : null;
      final d = day ?? time ?? r;
      if (d != null) {
        final t = time ?? (day == null ? r : null);
        hasTime = t != null;
        when = DateTime(d.year, d.month, d.day, t?.hour ?? 0, t?.minute ?? 0);
      }
    }

    // El cine: el dato del evento, un campo que lo nombre (en el rótulo o en el valor)
    // o, si no, quien emite el pase, sin el «Group N.V.».
    String? venue = _clean(semantics['venueName'] as String?);
    _Field? venueLabel;
    if (venue == null) {
      for (final f in all) {
        if (_isVenue(f.label) && !_roomName.hasMatch(_fold(f.label))) {
          venue = f.label;
          venueLabel = f;
          break;
        }
        if (_isVenue(f.value) && !_roomName.hasMatch(_fold(f.value))) {
          venue = f.value;
          break;
        }
      }
    }
    for (final k in const ['logoText', 'organizationName']) {
      if (venue != null) break;
      final v = json[k];
      if (v is String && _isVenue(v)) venue = _clean(v.replaceAll(_company, ''));
    }

    // La película: el dato del evento, un campo «Película», el que va rotulado con el
    // cine (así lo hace Kinépolis) o el principal.
    String? title = _clean(semantics['eventName'] as String?);
    title ??= all.where((f) => _titleName.hasMatch(_fold(f.label))).map((f) => f.value).firstOrNull;
    title ??= venueLabel?.value;
    title ??= front
        .where((f) => f.group == 'primaryFields' && DateTime.tryParse(f.value) == null && int.tryParse(f.value) == null && !_isVenue(f.value))
        .map((f) => f.value)
        .firstOrNull;
    if (title != null) title = stripVersion(title);

    String? room;
    for (final f in all) {
      if (!_roomName.hasMatch(_fold(f.label)) || _rowName.hasMatch(f.name) || _seatName.hasMatch(f.name)) continue;
      final n = int.tryParse(f.value);
      room = n != null ? 'Sala $n' : (_roomName.hasMatch(_fold(f.value)) ? f.value : 'Sala ${f.value}');
      break;
    }

    // Butacas: «Fila/Butaca: 14/08, 14/09…» o «Fila: 7» y «Butaca: 8, 9» por separado.
    final byRow = <String, List<int>>{};
    void seat(String row, int n) {
      final l = byRow.putIfAbsent(row, () => []);
      if (!l.contains(n)) l.add(n);
    }

    String? row;
    final seatSemantics = semantics['seats'];
    if (seatSemantics is List) {
      for (final s in seatSemantics.whereType<Map<String, dynamic>>()) {
        final n = int.tryParse(_text(s['seatNumber']));
        if (n != null) seat(_text(s['seatRow'] ?? ''), n);
      }
    }
    if (byRow.isEmpty) {
      for (final f in all) {
        final name = _fold(f.label);
        final isRow = _rowName.hasMatch(name), isSeat = _seatName.hasMatch(name);
        if (isRow && isSeat) {
          for (final m in RegExp(r'([A-Za-z]?\d{1,3}|[A-Za-z])\s*[/\-–:]\s*(\d{1,3})').allMatches(f.value)) {
            seat(m[1]!.toUpperCase().replaceFirst(RegExp(r'^0+(?=\d)'), ''), int.parse(m[2]!));
          }
        } else if (isRow) {
          row ??= f.value.toUpperCase().replaceFirst(RegExp(r'^0+(?=\d)'), '');
        } else if (isSeat && !_countName.hasMatch(name)) {
          for (final m in RegExp(r'\d{1,3}').allMatches(f.value)) {
            seat(row ?? '', int.parse(m[0]!));
          }
        }
      }
      // La fila puede venir después de las butacas.
      if (row != null && byRow.length == 1 && byRow.containsKey('')) {
        byRow[row] = byRow.remove('')!;
      }
    }
    String list(List<int> n) {
      final s = [...n]..sort();
      return s.length == 1 ? '${s.first}' : '${s.sublist(0, s.length - 1).join(', ')} y ${s.last}';
    }

    final seats = byRow.isEmpty
        ? (row == null ? null : 'Fila $row')
        : byRow.entries.map((e) => e.key.isEmpty ? 'Butaca ${list(e.value)}' : 'Fila ${e.key} · ${list(e.value)}').join(' / ');
    final seatCount = byRow.values.fold(0, (a, b) => a + b.length);

    int? count;
    for (final f in all) {
      if (!_countName.hasMatch(_fold(f.label))) continue;
      final n = int.tryParse(f.value);
      if (n != null && n > 0 && n < 100) {
        count = n;
        break;
      }
    }
    count ??= seatCount > 0 ? seatCount : null;

    return WalletPass(
      text: lines.join('\n'),
      code: code,
      format: format,
      altText: alt,
      date: when,
      hasTime: hasTime,
      title: title,
      venue: venue,
      room: room,
      seats: seats,
      count: count,
    );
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
  final code = pass.ticketCode;
  // Lo que el pase rotula manda sobre lo que se lea de su texto.
  return TicketRead(
    title: pass.title ?? r.title,
    date: d == null ? r.date : DateTime(d.year, d.month, d.day),
    hour: d != null && pass.hasTime ? d.hour : r.hour,
    minute: d != null && pass.hasTime ? d.minute : r.minute,
    room: pass.room ?? r.room,
    seats: pass.seats ?? r.seats,
    count: pass.count ?? r.count,
    text: r.text,
    titleGuesses: pass.title != null ? const [] : r.titleGuesses,
    codes: [?code],
    cinema: pass.venue,
  );
}
