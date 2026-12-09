import 'dart:typed_data';

import 'package:pdfrx/pdfrx.dart';

import 'model.dart';

/// Lo que se ha podido leer del texto de una entrada. Cada dato es opcional: lo que no se
/// reconoce queda en `null` y se escribe a mano en «Revisa la entrada».
class TicketRead {
  const TicketRead({this.title, this.date, this.hour, this.minute, this.room, this.seats, this.count, this.text = ''});

  final String? title;

  /// Día de la sesión (sin hora).
  final DateTime? date;
  final int? hour;
  final int? minute;
  final String? room;

  /// «Fila 7 · 8 y 9» (varias filas, separadas por « / »).
  final String? seats;

  /// Número de entradas (butacas distintas o «2 entradas»).
  final int? count;

  /// Todo el texto, para buscar en él el cine y el título.
  final String text;

  bool get isEmpty => title == null && date == null && hour == null && room == null && seats == null && count == null;
}

/// Resultado de enlazar una entrada leída con la cartelera.
class TicketMatch {
  const TicketMatch(this.session, this.score);
  final Session session;
  final int score;
}

const _months = {
  'ene': 1, 'feb': 2, 'mar': 3, 'abr': 4, 'may': 5, 'jun': 6,
  'jul': 7, 'ago': 8, 'sep': 9, 'set': 9, 'oct': 10, 'nov': 11, 'dic': 12,
};

final _numDate = RegExp(r'(?<!\d)(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{4}|\d{2})(?!\d)');
final _isoDate = RegExp(r'(?<!\d)(\d{4})-(\d{2})-(\d{2})(?!\d)');
final _wordDate = RegExp(
  r'(?<!\d)(\d{1,2})\s+(?:de\s+)?(ene|feb|mar|abr|may|jun|jul|ago|sep|set|oct|nov|dic)[a-zé]*\.?(?:\s+(?:de\s+)?(\d{4}))?',
  caseSensitive: false,
);
final _time = RegExp(r'(?<![\d:.,/])([01]?\d|2[0-3])\s?[:.h]\s?([0-5]\d)(?![\d:/])\s?h?', caseSensitive: false);
final _room = RegExp(r'\b[Ss][Aa][Ll][Aa]\s*[:.\-]?\s*(?:[Nn][º°.]\s*)?(\d{1,2}\b|[A-ZÁÉÍÓÚÑ][\wáéíóúñ]+)');
final _row = RegExp(r'\bfila\s*[:.\-]?\s*([A-Za-z]?\d{1,2}|[A-Z])\b', caseSensitive: false);
final _seat = RegExp(
  r'\b(?:butacas?|asientos?|localidad(?:es)?)\s*[:.\-nº°]*\s*(\d{1,3}(?:\s*(?:,|y|-|/)\s*\d{1,3})*)',
  caseSensitive: false,
);
final _short = RegExp(r'\bF[:\s]?(\d{1,2})\s*[-,/ ]\s*B[:\s]?(\d{1,3})\b');
final _count = RegExp(r'(?<!\d)(\d{1,2})\s*(?:x\s*)?(?:entradas?|localidades|tickets?)\b', caseSensitive: false);
final _title = RegExp(r'^\s*(?:pel[ií]cula|t[ií]tulo|evento|film|espect[aá]culo)\s*[:\-]\s*(.+)$', caseSensitive: false);
final _sessionWord = RegExp(r'sesi[oó]n|fecha|d[ií]a|pase|funci[oó]n|hora|inicio|comienzo', caseSensitive: false);
final _loneLabel = RegExp(
  r'^(?:sala|fila|butacas?|asientos?|localidad(?:es)?|pel[ií]cula|t[ií]tulo|evento|sesi[oó]n|fecha|d[ií]a|hora)\s*[:.\-]?$',
  caseSensitive: false,
);
final _titleLabel = RegExp(r'^(?:pel[ií]cula|t[ií]tulo|evento)$', caseSensitive: false);
final _purchaseWord = RegExp(r'compra|pedido|emisi[oó]n|emitid|operaci[oó]n|impres|factura|caduc|v[aá]lid', caseSensitive: false);

/// Lee de un texto de entrada el día, la hora, la sala, las butacas y cuántas son. Sirve
/// para formatos genéricos («Fecha: 09/12/2026», «Sala 2», «Fila 7 Butaca 8»…): cada cine
/// maqueta a su manera, así que es una propuesta que la persona revisa antes de guardar.
TicketRead parseTicketText(String raw, DateTime now) {
  final split = raw.replaceAll('\r', '\n').split('\n').map((l) => l.replaceAll(RegExp(r'\s+'), ' ').trim()).where((l) => l.isNotEmpty).toList();
  // Un rótulo solo en su línea («Sala» y debajo «3», habitual al leer una imagen) se une
  // con la línea siguiente.
  final lines = <String>[];
  for (var i = 0; i < split.length; i++) {
    if (_loneLabel.hasMatch(split[i]) && i + 1 < split.length && !_loneLabel.hasMatch(split[i + 1])) {
      final label = split[i].replaceAll(RegExp(r'[:.\-]+$'), '').trim();
      lines.add(_titleLabel.hasMatch(label) ? '$label: ${split[i + 1]}' : '$label ${split[i + 1]}');
      i++;
    } else {
      lines.add(split[i]);
    }
  }
  final today = DateTime(now.year, now.month, now.day);

  // Día: de todas las fechas, la de la sesión (no la de compra) y, a igualdad, la más tardía.
  DateTime? date;
  var dateScore = -100;
  var dateLine = -1;
  void offer(DateTime? d, int line) {
    if (d == null) return;
    var s = 0;
    if (_sessionWord.hasMatch(lines[line])) s += 2;
    if (_purchaseWord.hasMatch(lines[line])) s -= 3;
    if (!d.isBefore(today)) s += 1;
    if (s > dateScore || (s == dateScore && date != null && d.isAfter(date!))) {
      date = d;
      dateScore = s;
      dateLine = line;
    }
  }

  DateTime? valid(int y, int m, int d) {
    if (m < 1 || m > 12 || d < 1 || d > 31) return null;
    final dt = DateTime(y, m, d);
    return dt.month == m ? dt : null;
  }

  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    for (final m in _isoDate.allMatches(l)) {
      offer(valid(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!)), i);
    }
    for (final m in _numDate.allMatches(l)) {
      var y = int.parse(m[3]!);
      if (y < 100) y += 2000;
      offer(valid(y, int.parse(m[2]!), int.parse(m[1]!)), i);
    }
    for (final m in _wordDate.allMatches(l)) {
      final month = _months[m[2]!.toLowerCase().substring(0, 3)]!;
      final day = int.parse(m[1]!);
      if (m[3] != null) {
        offer(valid(int.parse(m[3]!), month, day), i);
      } else {
        // Sin año: el que deja la fecha más cerca de hoy (hasta un mes atrás).
        final thisYear = valid(now.year, month, day);
        final d = thisYear != null && thisYear.isBefore(today.subtract(const Duration(days: 30)))
            ? valid(now.year + 1, month, day)
            : thisYear;
        offer(d, i);
      }
    }
  }

  // Hora: mejor la que acompaña a la fecha de la sesión o a una palabra como «hora».
  int? hour, minute;
  var timeScore = -100;
  for (var i = 0; i < lines.length; i++) {
    for (final m in _time.allMatches(lines[i])) {
      var s = 0;
      if (i == dateLine) s += 2;
      if (_sessionWord.hasMatch(lines[i])) s += 2;
      if (_purchaseWord.hasMatch(lines[i])) s -= 3;
      if (RegExp(r'apertura|puertas', caseSensitive: false).hasMatch(lines[i])) s -= 1;
      if (s > timeScore) {
        timeScore = s;
        hour = int.parse(m[1]!);
        minute = int.parse(m[2]!);
      }
    }
  }

  String? room;
  for (final l in lines) {
    final m = _room.firstMatch(l);
    if (m != null) {
      room = 'Sala ${m[1]}';
      break;
    }
  }

  // Butacas: por fila, en el orden en que aparecen. Una fila «vale» para las butacas que
  // la siguen hasta la fila siguiente (varias entradas en el mismo PDF).
  final byRow = <String, List<int>>{};
  void addSeat(String row, int n) {
    final list = byRow.putIfAbsent(row, () => []);
    if (!list.contains(n)) list.add(n);
  }

  var currentRow = '';
  for (final l in lines) {
    for (final m in _short.allMatches(l)) {
      addSeat(m[1]!, int.parse(m[2]!));
    }
    final marks = <(int, String, String)>[
      for (final m in _row.allMatches(l)) (m.start, 'row', m[1]!.toUpperCase()),
      for (final m in _seat.allMatches(l)) (m.start, 'seat', m[1]!),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    for (final (_, kind, value) in marks) {
      if (kind == 'row') {
        currentRow = value;
      } else {
        for (final n in RegExp(r'\d{1,3}').allMatches(value)) {
          addSeat(currentRow, int.parse(n[0]!));
        }
      }
    }
  }
  String list(List<int> n) {
    final s = [...n]..sort();
    return s.length == 1 ? '${s.first}' : '${s.sublist(0, s.length - 1).join(', ')} y ${s.last}';
  }

  final seatCount = byRow.values.fold(0, (a, b) => a + b.length);
  final seats = byRow.isEmpty
      ? (currentRow.isEmpty ? null : 'Fila $currentRow')
      : byRow.entries.map((e) => e.key.isEmpty ? 'Butaca ${list(e.value)}' : 'Fila ${e.key} · ${list(e.value)}').join(' / ');

  int? count = seatCount > 0 ? seatCount : null;
  if (count == null) {
    for (final l in lines) {
      final m = _count.firstMatch(l);
      if (m != null && int.parse(m[1]!) > 0) {
        count = int.parse(m[1]!);
        break;
      }
    }
  }

  String? title;
  for (final l in lines) {
    final m = _title.firstMatch(l);
    if (m != null && m[1]!.trim().isNotEmpty) {
      title = m[1]!.trim();
      break;
    }
  }

  return TicketRead(title: title, date: date, hour: hour, minute: minute, room: room, seats: seats, count: count, text: raw);
}

const _cinemaStop = {'cine', 'cines', 'de', 'del', 'la', 'el', 'los', 'las', 'y', 'sala', 'madrid'};

/// Puntos de cada pase frente a lo leído: día (4), hora (4), cine (3) y título (3). Los
/// pases de otro día (o de otra hora, si el día se sabe) quedan fuera. [titles] da otros
/// títulos de la película (el español y el original de TMDB) para reconocerla aunque la
/// entrada la nombre de otra forma.
List<TicketMatch> _score(TicketRead r, List<Session> sessions, Iterable<String> Function(String filmKey)? titles) {
  final text = ' ${normTitle(r.text)} ';
  final readTitle = r.title == null ? '' : normTitle(r.title!);
  final out = <TicketMatch>[];
  for (final s in sessions) {
    var score = 0;
    if (r.date != null) {
      if (s.start.year != r.date!.year || s.start.month != r.date!.month || s.start.day != r.date!.day) continue;
      score += 4;
    }
    if (r.hour != null) {
      final diff = (s.start.hour * 60 + s.start.minute - r.hour! * 60 - (r.minute ?? 0)).abs();
      if (diff > 5) {
        if (r.date != null) continue;
      } else {
        score += 4;
      }
    }
    final cinema = normTitle(s.cinema).split(' ').where((t) => t.length > 1 && !_cinemaStop.contains(t)).toList();
    if (cinema.isNotEmpty && cinema.every((t) => text.contains(' $t '))) score += 3;
    final names = {normTitle(s.title), if (titles != null) ...titles(s.filmKey).map(normTitle)}..remove('');
    if (names.any((t) => text.contains(' $t ') || (readTitle.isNotEmpty && (readTitle.contains(t) || t.contains(readTitle))))) {
      score += 3;
    }
    out.add(TicketMatch(s, score));
  }
  return out;
}

/// Busca el pase de la cartelera al que pertenece la entrada. Solo devuelve un pase si gana
/// sin empate y con lo mínimo: día y hora más cine o título. Con [sameFilm] (se añade desde
/// la ficha) la película ya se sabe y basta con el día, o con que solo haya un pase.
TicketMatch? matchTicket(
  TicketRead r,
  List<Session> sessions, {
  bool sameFilm = false,
  Iterable<String> Function(String filmKey)? titles,
}) {
  if (sessions.isEmpty) return null;
  TicketMatch? best;
  var tie = false;
  for (final m in _score(r, sessions, titles)) {
    if (best == null || m.score > best.score) {
      best = m;
      tie = false;
    } else if (m.score == best.score) {
      tie = true;
    }
  }
  if (best == null || tie) return null;
  final enough = sameFilm ? (best.score >= 4 || sessions.length == 1) : best.score >= 11;
  return enough ? best : null;
}

/// Los pases que podrían ser el de la entrada cuando [matchTicket] no se decide, del más al
/// menos probable (y, a igualdad, por hora). Hace falta al menos el día, la hora o el
/// título; como mucho [max].
List<Session> ticketCandidates(
  TicketRead r,
  List<Session> sessions, {
  Iterable<String> Function(String filmKey)? titles,
  int max = 12,
}) {
  final scored = _score(r, sessions, titles).where((m) => m.score >= 3).toList()
    ..sort((a, b) {
      final c = b.score.compareTo(a.score);
      return c != 0 ? c : a.session.start.compareTo(b.session.start);
    });
  return [for (final m in scored.take(max)) m.session];
}

/// El cine que nombra la entrada, entre los de la cartelera; `null` si no sale ninguno.
String? readCinema(TicketRead r, Iterable<String> cinemas) {
  final text = ' ${normTitle(r.text)} ';
  String? best;
  var bestLen = 0;
  for (final c in cinemas) {
    final tokens = normTitle(c).split(' ').where((t) => t.length > 1 && !_cinemaStop.contains(t)).toList();
    if (tokens.isEmpty || !tokens.every((t) => text.contains(' $t '))) continue;
    if (tokens.length > bestLen) {
      best = c;
      bestLen = tokens.length;
    }
  }
  return best;
}

/// El texto de un PDF (hasta 4 páginas), página a página.
Future<String> pdfText(Uint8List bytes) async {
  await pdfrxFlutterInitialize();
  final doc = await PdfDocument.openData(bytes);
  try {
    final out = StringBuffer();
    for (final page in doc.pages.take(4)) {
      final t = await page.loadStructuredText();
      out.writeln(t.fullText);
    }
    return out.toString();
  } finally {
    await doc.dispose();
  }
}

/// Lee una entrada en PDF. `null` si no es un PDF con texto o no se puede abrir.
Future<TicketRead?> readTicketPdf(Uint8List bytes, DateTime now) async {
  try {
    final text = await pdfText(bytes);
    if (text.trim().isEmpty) return null;
    return parseTicketText(text, now);
  } catch (_) {
    return null;
  }
}
