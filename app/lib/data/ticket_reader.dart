import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:pdfrx/pdfrx.dart';

import 'model.dart';
import 'qr_reader.dart';
import 'ticket_ocr.dart';
import 'tickets.dart';

export 'tickets.dart' show TicketCode, codeName;

/// Lo que se ha podido leer del texto de una entrada. Cada dato es opcional: lo que no se
/// reconoce queda en `null` y se escribe a mano en «Revisa la entrada».
class TicketRead {
  const TicketRead({
    this.title,
    this.date,
    this.hour,
    this.minute,
    this.room,
    this.seats,
    this.count,
    this.text = '',
    this.titleGuesses = const [],
    this.codes = const [],
    this.cinema,
  });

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

  /// Líneas que podrían ser el título cuando la entrada no lo rotula («Película: …»), de la
  /// más a la menos probable. Se confirman buscándolas en TMDB.
  final List<String> titleGuesses;

  /// Los códigos (QR, de barras…) encontrados en el archivo.
  final List<TicketCode> codes;

  /// El cine tal como lo nombra la entrada, cuando viene rotulado (pases de Wallet).
  final String? cinema;

  TicketRead withCodes(List<TicketCode> codes) => TicketRead(
    title: title,
    date: date,
    hour: hour,
    minute: minute,
    room: room,
    seats: seats,
    count: count,
    text: text,
    titleGuesses: titleGuesses,
    codes: codes,
    cinema: cinema,
  );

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
  r'(?<!\d)(\d{1,2})[\s\-/.]+(?:de\s+)?(ene|feb|mar|abr|may|jun|jul|ago|sep|set|oct|nov|dic)[a-zé]*\.?(?:[\s\-/.,]+(?:de\s+)?(\d{4}|\d{2})(?![\d:.h]))?',
  caseSensitive: false,
);

/// «09/12» sin año: solo vale en una línea que habla de la sesión (ver [parseTicketText]).
final _shortDate = RegExp(r'(?<![\d/.\-,])(\d{1,2})/(\d{1,2})(?![\d/.\-,])');
final _time = RegExp(
  r'(?<![\d:.,/])([01]?\d|2[0-3])\s?([:.h])\s?([0-5]\d)(?::[0-5]\d)?(?![\d:/]|\.\d)(\s?h)?',
  caseSensitive: false,
);
final _money = RegExp(r'€|\beur(?:os?)?\b|precio|importe|total|pvp|tarifa', caseSensitive: false);
final _room = RegExp(r'\b[Ss][Aa][Ll][Aa]\s*[:.\-]?\s*(?:[Nn][º°.]\s*)?(\d{1,2}\b|[A-ZÁÉÍÓÚÑ][\wáéíóúñ]+)');
final _row = RegExp(r'\bfil(?:a\b|\.)\s*[:.\-]?\s*([A-Za-z]?\d{1,2}|[A-Z])\b', caseSensitive: false);
final _seat = RegExp(
  r'\b(?:butacas?|but\.|asientos?|asto\.?|localidad(?:es)?)\s*[:.\-nº°]*\s*(\d{1,3}(?:\s*(?:,|y|-|/)\s*\d{1,3})*)',
  caseSensitive: false,
);

/// «Fila/Butaca: 7/12».
final _rowSeat = RegExp(
  r'\bfila\s*[/\-y]\s*(?:butaca|asiento)\s*[:.]?\s*([A-Za-z]?\d{1,2}|[A-Z])\s*[/\-]\s*(\d{1,3})\b',
  caseSensitive: false,
);
final _short = RegExp(r'\bF[:\s]?(\d{1,2})\s*[-,/ ]\s*B[:\s]?(\d{1,3})\b');
final _count = RegExp(r'(?<!\d)(\d{1,2})\s*(?:x\s*)?(?:entradas?|localidades|tickets?)\b', caseSensitive: false);
final _title = RegExp(r'^\s*(?:pel[ií]cula|t[ií]tulo|evento|film|espect[aá]culo)\s*[:\-]\s*(.+)$', caseSensitive: false);
final _sessionWord = RegExp(r'sesi[oó]n|fecha|d[ií]a|pase|funci[oó]n|hora|inicio|comienzo', caseSensitive: false);
final _loneLabel = RegExp(
  r'^(?:sala|fila|butacas?|asientos?|localidad(?:es)?|pel[ií]cula|t[ií]tulo|evento|sesi[oó]n|fecha|d[ií]a|hora|cine|precio|tarifa|tipo|entradas?|importe|total|localizador|pedido|zona|n[º°]|c[oó]digo)\s*[:.\-]?$',
  caseSensitive: false,
);
final _titleLabel = RegExp(r'^(?:pel[ií]cula|t[ií]tulo|evento)$', caseSensitive: false);
final _purchaseWord = RegExp(r'compra|pedido|emisi[oó]n|emitid|operaci[oó]n|impres|factura|caduc|v[aá]lid', caseSensitive: false);

/// Lee de un texto de entrada el día, la hora, la sala, las butacas y cuántas son. Sirve
/// para formatos genéricos («Fecha: 09/12/2026», «Sala 2», «Fila 7 Butaca 8»…): cada cine
/// maqueta a su manera, así que es una propuesta que la persona revisa antes de guardar.
TicketRead parseTicketText(String raw, DateTime now, {List<String> big = const []}) {
  final lines = _ticketLines(raw);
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
    // Sin año: el que deja la fecha más cerca de hoy (hasta un mes atrás).
    DateTime? near(int month, int day) {
      final thisYear = valid(now.year, month, day);
      return thisYear != null && thisYear.isBefore(today.subtract(const Duration(days: 30)))
          ? valid(now.year + 1, month, day)
          : thisYear;
    }

    for (final m in _wordDate.allMatches(l)) {
      final month = _months[m[2]!.toLowerCase().substring(0, 3)]!;
      final day = int.parse(m[1]!);
      if (m[3] != null) {
        var y = int.parse(m[3]!);
        if (y < 100) y += 2000;
        offer(valid(y, month, day), i);
      } else {
        offer(near(month, day), i);
      }
    }
    // «09/12 20:30»: día y mes sin año, solo junto a una hora o a una palabra de sesión
    // (y nunca en la línea de las butacas: «Fila 7/8»).
    if ((_sessionWord.hasMatch(l) || _time.hasMatch(l)) && !_row.hasMatch(l) && !_seat.hasMatch(l) && !_money.hasMatch(l)) {
      for (final m in _shortDate.allMatches(l)) {
        if (_time.matchAsPrefix(l, m.start) != null) continue; // es una hora, no una fecha
        offer(near(int.parse(m[2]!), int.parse(m[1]!)), i);
      }
    }
  }

  // Hora: mejor la que acompaña a la fecha de la sesión o a una palabra como «hora».
  int? hour, minute;
  var timeScore = -100;
  for (var i = 0; i < lines.length; i++) {
    for (final m in _time.allMatches(lines[i])) {
      final spoken = _sessionWord.hasMatch(lines[i]);
      // «6.50» es casi siempre un precio: con punto solo vale «22.30 h» o junto a «hora».
      if (m[2] == '.' && m[4] == null && !spoken && i != dateLine) continue;
      var s = 0;
      if (i == dateLine) s += 2;
      if (spoken) s += 2;
      if (_money.hasMatch(lines[i]) && !spoken) s -= 3;
      if (_purchaseWord.hasMatch(lines[i])) s -= 3;
      if (RegExp(r'apertura|puertas', caseSensitive: false).hasMatch(lines[i])) s -= 1;
      if (s > timeScore) {
        timeScore = s;
        hour = int.parse(m[1]!);
        minute = int.parse(m[3]!);
      }
    }
  }

  String? room;
  for (final l in lines) {
    final m = _room.firstMatch(l);
    if (m != null) {
      // «SALA 07» → «Sala 7»; «SALA ROJA» → «Sala Roja».
      final v = m[1]!;
      final n = int.tryParse(v);
      room = 'Sala ${n ?? (v == v.toUpperCase() && v.length > 3 ? '${v[0]}${v.substring(1).toLowerCase()}' : v)}';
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
    final pair = _rowSeat.firstMatch(l);
    if (pair != null) {
      addSeat(pair[1]!.toUpperCase(), int.parse(pair[2]!));
      continue;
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

  return TicketRead(
    title: title,
    date: date,
    hour: hour,
    minute: minute,
    room: room,
    seats: seats,
    count: count,
    text: raw,
    titleGuesses: title != null ? const [] : guessTitles(raw, big: big),
  );
}

/// Las líneas de la entrada, listas para leer: sin huecos, con los despistes típicos de
/// leer una imagen corregidos («2O:3O» → «20:30») y con cada rótulo junto a su dato cuando
/// la entrada los pone en una tabla («Sala  Fila  Butaca» y debajo «3  7  12») o uno
/// encima de otro («Sala» y debajo «3»).
List<String> _ticketLines(String raw) {
  String tidy(String s) => _fixDigits(s.replaceAll(RegExp(r'\s+'), ' ').trim());
  // Cada fila, en casillas (las separa un tabulador cuando el texto viene de una imagen
  // o de un PDF con su maqueta; ver `layoutText`).
  final rows = [
    for (final l in raw.replaceAll('\r', '\n').split('\n'))
      [for (final c in l.split('\t')) if (tidy(c).isNotEmpty) tidy(c)],
  ].where((r) => r.isNotEmpty).toList();

  String join(String label, String value) {
    final l = label.replaceAll(RegExp(r'[:.\-]+$'), '').trim();
    return _titleLabel.hasMatch(l) ? '$l: $value' : '$l $value';
  }

  bool label(String s) => _loneLabel.hasMatch(s);
  final lines = <String>[];
  for (var i = 0; i < rows.length; i++) {
    var cells = rows[i];
    // Una sola casilla con varios rótulos seguidos («SALA FILA BUTACA»): cada palabra es uno.
    if (cells.length == 1) {
      final words = cells.single.split(' ');
      if (words.length >= 2 && words.every(label)) cells = words;
    }
    final labels = cells.where(label).length;
    // Cabecera de tabla («FILA  BUTACA  VUELVE AL CINE»): al menos dos rótulos, y debajo
    // una fila por entrada con el mismo número de datos (en casillas o en palabras).
    if (cells.length >= 2 && labels >= 2) {
      var j = i + 1;
      for (; j < rows.length; j++) {
        var values = rows[j];
        if (values.length != cells.length && values.length == 1) values = values.single.split(' ');
        if (values.length != cells.length || values.any(label)) break;
        for (var k = 0; k < cells.length; k++) {
          if (label(cells[k])) lines.add(join(cells[k], values[k]));
        }
      }
      if (j > i + 1) {
        i = j - 1;
        continue;
      }
    }
    // Un rótulo solo en su fila («Sala» y debajo «3»).
    if (cells.length == 1 && labels == 1 && i + 1 < rows.length && !rows[i + 1].every(label)) {
      lines.add(join(cells.single, rows[i + 1].join(' ')));
      i++;
      continue;
    }
    lines.add(rows[i].join(' '));
  }
  return lines;
}

/// Al leer una imagen, un cero sale a veces como «O» y un uno como «l» o «I». Se corrigen
/// solo pegados a otras cifras («2O:3O», «l9:00», «O9/12»), nunca dentro de una palabra.
String _fixDigits(String s) => s
    .replaceAllMapped(RegExp(r'(?<=\d)[oO](?![A-Za-zÁ-ú])|(?<![A-Za-zÁ-ú])[oO](?=\d)'), (_) => '0')
    .replaceAllMapped(RegExp(r'(?<=\d)[lI](?=[\d:])|(?<![A-Za-zÁ-ú\d])[lI](?=\d[:.]\d\d)'), (_) => '1');

final _noise = RegExp(
  r'www\.|https?:|\.(?:com|es|org|net)\b|@|€|\bc\.?i\.?f\b|\bn\.?i\.?f\b|localizador|\biva\b|gracias|conserve|imprim|presenta|v[aá]lid|\bqr\b|tel[eé]fono|e-?mail',
  caseSensitive: false,
);
final _labelish = RegExp(
  r'(?:precio|importe|total|compra|pedido|tarifa|sala|fila|butacas?|asientos?|sesi[oó]n|fecha|hora|d[ií]a|entradas?|tickets?|c[oó]digo|referencia|cliente|cine|zona|tipo|operaci[oó]n|n[º°])',
  caseSensitive: false,
);
final _labelStart = RegExp('^${_labelish.pattern}\\b', caseSensitive: false);
final _labelValue = RegExp('\\b${_labelish.pattern}\\s*(?::|[nº°#.]*\\s*\\d)', caseSensitive: false);
final _wholeNoise = RegExp(
  r'^(?:general|normal|reducida|adultos?|online|web|madrid|entrada|ticket|cines?|cinema|vose?|digital|2d|3d|taquilla|internet|copia|duplicado)$',
  caseSensitive: false,
);

/// «CINES PRINCESA», «TEATROS DEL CANAL»: la línea que nombra el sitio.
final _venue = RegExp(
  r'^(?:cines?|multicines|teatros?|filmoteca|cineteca|auditorio|c[ií]rculo|cinemas?)\s+\S.{1,38}$',
  caseSensitive: false,
);

/// Lo que los cines pegan al título: «V.O.S.», «VOSE», «(Doblada)», «3D»…
final _versionTail = RegExp(
  r'[\s\-–·(\[]*\b(?:v\.?\s?o\.?\s?s\.?\s?e?\.?|v\.?\s?o\.?|vose?|doblada|castellano|digital|3d|atmos|4k)(?![\wÁ-ú])[\s.)\]]*$',
  caseSensitive: false,
);

final _versionLead = RegExp(
  r'^(?:v\.?\s?o\.?\s?s\.?\s?e?\.?|v\.?\s?o\.?|vose?|dob(?:lada)?|3d)(?![\wÁ-ú])[\s.:\-–·]*',
  caseSensitive: false,
);

/// El título sin la coletilla de la versión: «SENTIDO Y SENSIBILIDAD V.O.S.» → «SENTIDO Y
/// SENSIBILIDAD».
String stripVersion(String title) {
  var t = title.trim();
  // Delante también: «VOSE Dune: Parte Tres» (así lo rotula Kinépolis).
  final lead = _versionLead.firstMatch(t);
  if (lead != null && lead.end < t.length) t = t.substring(lead.end).trim();
  for (var i = 0; i < 3; i++) {
    final m = _versionTail.firstMatch(t);
    if (m == null || m.start == 0) break;
    t = t.substring(0, m.start).trim();
  }
  return t;
}

/// El cine (o el teatro) que nombra la entrada cuando no es ninguno de la cartelera: la
/// primera línea que empieza por «Cines», «Teatro»… `null` si no hay ninguna.
String? guessVenue(String raw) {
  for (final row in raw.replaceAll('\r', '\n').split('\n')) {
    for (final cell in row.split('\t')) {
      final c = cell.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (_venue.hasMatch(c) && !RegExp(r'\d{3}|:').hasMatch(c)) {
        return c == c.toUpperCase() ? titleCase(c) : c;
      }
    }
  }
  return null;
}

const _small = {'de', 'del', 'la', 'las', 'el', 'los', 'y', 'en', 'a', 'al', 'con', 'por', 'un', 'una', 'o', 'e'};

/// «SENTIDO Y SENSIBILIDAD» → «Sentido y Sensibilidad» (para lo que la entrada grita).
String titleCase(String s) {
  final words = s.toLowerCase().split(' ');
  return [
    for (var i = 0; i < words.length; i++)
      i > 0 && _small.contains(words[i]) || words[i].isEmpty
          ? words[i]
          : '${words[i][0].toUpperCase()}${words[i].substring(1)}',
  ].join(' ');
}

/// Las líneas de una entrada que podrían ser el título de la película: ni rótulos, ni
/// fechas, ni precios, ni direcciones. Primero las de letra más grande ([big]) y después
/// el resto, en su orden. Es una suposición: se confirma buscando en TMDB.
List<String> guessTitles(String raw, {List<String> big = const [], int max = 6}) {
  String? clean(String line) {
    var l = line.replaceAll(RegExp(r'\s+'), ' ').trim();
    l = l.replaceFirst(RegExp(r'^(?:pel[ií]cula|t[ií]tulo|evento|film)\s*[:\-]?\s*', caseSensitive: false), '').trim();
    if (_venue.hasMatch(l)) return null;
    l = stripVersion(l);
    if (l.length < 2 || l.length > 70) return null;
    final letters = RegExp(r'[A-Za-zÁ-ú]').allMatches(l).length;
    final digits = RegExp(r'\d').allMatches(l).length;
    if (letters < 2 || digits * 2 > letters) return null;
    if (_noise.hasMatch(l) || _wholeNoise.hasMatch(l) || _labelStart.hasMatch(l) || _labelValue.hasMatch(l)) return null;
    if (_numDate.hasMatch(l) || _isoDate.hasMatch(l) || _wordDate.hasMatch(l) || _time.hasMatch(l)) return null;
    return l;
  }

  final out = <String>[];
  final seen = <String>{};
  void add(String line) {
    final c = clean(line);
    if (c != null && seen.add(normTitle(c)) && normTitle(c).isNotEmpty) out.add(c);
  }

  for (final l in big) {
    add(l);
  }
  for (final row in raw.replaceAll('\r', '\n').split('\n')) {
    for (final cell in row.split('\t')) {
      add(cell);
    }
  }
  return out.take(max).toList();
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
    // Si la entrada dice en qué cine es (un pase de Wallet), un pase de otro cine no vale
    // aunque coincidan la película, el día y la hora.
    if (!sameCinema(r, s)) continue;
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

/// ¿Puede ser [s] el pase de la entrada, por el cine? Siempre, salvo que la entrada diga
/// su cine ([TicketRead.cinema]) y no sea el de [s].
bool sameCinema(TicketRead r, Session s) {
  final named = r.cinema;
  if (named == null) return true;
  final text = ' ${normTitle(named)} ';
  final cinema = normTitle(s.cinema).split(' ').where((t) => t.length > 1 && !_cinemaStop.contains(t)).toList();
  return cinema.isNotEmpty && cinema.every((t) => text.contains(' $t '));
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

/// El cine de una entrada para guardarla: el de la cartelera que nombra (mejor si lo
/// dice el rótulo del cine del pase), o tal cual lo escribe la entrada.
String? ticketCinema(TicketRead r, Iterable<String> cinemas) {
  final named = r.cinema;
  if (named != null) return readCinema(TicketRead(text: named), cinemas) ?? named;
  return readCinema(r, cinemas) ?? guessVenue(r.text);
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

/// Lo leído de un PDF: su texto, con la maqueta de cada página, las líneas de letra más
/// grande y los códigos que lleva dibujados.
class PdfScan {
  const PdfScan({this.text = '', this.big = const [], this.codes = const []});
  final String text;
  final List<String> big;
  final List<TicketCode> codes;
}

/// Lee un PDF (hasta 4 páginas). El texto sale del propio PDF, colocado como en el papel;
/// los códigos, de «fotografiar» cada página y pasarla por el lector del móvil, que de paso
/// lee el texto de los PDF que son solo una imagen (escaneados o hechos con una captura).
Future<PdfScan> scanPdf(Uint8List bytes, {bool codes = true}) async {
  await pdfrxFlutterInitialize();
  final doc = await PdfDocument.openData(bytes);
  try {
    final out = StringBuffer();
    final big = <ScanLine>[];
    final found = <TicketCode>[];
    for (final page in doc.pages.take(4)) {
      var lines = <ScanLine>[];
      try {
        final t = await page.loadStructuredText();
        lines = [
          for (final f in t.fragments)
            if (f.text.trim().isNotEmpty)
              ScanLine(
                f.text.replaceAll(RegExp(r'\s+'), ' ').trim(),
                x: f.bounds.left,
                y: page.height - f.bounds.top,
                w: f.bounds.right - f.bounds.left,
                h: f.bounds.top - f.bounds.bottom,
              ),
        ];
        if (lines.isEmpty && t.fullText.trim().isNotEmpty) lines = [ScanLine(t.fullText)];
      } catch (_) {}
      if (codes || lines.isEmpty) {
        final scan = await _scanPage(page);
        for (final c in scan.codes) {
          if (!found.contains(c)) found.add(c);
        }
        if (lines.isEmpty) lines = scan.lines;
      }
      out.writeln(layoutText(lines));
      big.addAll(lines);
    }
    return PdfScan(text: out.toString(), big: biggestLines(big), codes: found);
  } finally {
    await doc.dispose();
  }
}

/// «Fotografía» una página (a unos 200 ppp, lo justo para que un código pequeño se lea) y
/// la pasa por el lector del móvil. Si este no encuentra códigos (o no responde), los
/// busca el lector propio sobre la misma «foto».
Future<ImageScan> _scanPage(PdfPage page) async {
  try {
    final longest = page.width > page.height ? page.width : page.height;
    if (longest <= 0) return const ImageScan();
    final scale = (2400 / longest).clamp(1.0, 3.0);
    final w = (page.width * scale).round(), h = (page.height * scale).round();
    final image = await page.render(width: w, height: h, fullWidth: w.toDouble(), fullHeight: h.toDouble(), backgroundColor: 0xffffffff);
    if (image == null) return const ImageScan();
    final (Uint8List, int, int) shot;
    try {
      shot = (Uint8List.fromList(image.pixels), image.width, image.height);
    } finally {
      image.dispose();
    }
    ImageScan? scan;
    try {
      scan = await TicketOcr.scanBytes(await compute(_png, shot));
    } catch (_) {}
    if (scan != null && scan.codes.isNotEmpty) return scan;
    List<TicketCode> own = const [];
    try {
      own = await compute(findQrInBgra, shot);
    } catch (_) {}
    return ImageScan(lines: scan?.lines ?? const [], codes: own);
  } catch (_) {
    return const ImageScan();
  }
}

Uint8List _png((Uint8List, int, int) a) => img.encodePng(
  img.Image.fromBytes(width: a.$2, height: a.$3, bytes: a.$1.buffer, numChannels: 4, order: img.ChannelOrder.bgra),
  level: 1,
);

/// El texto de un PDF (hasta 4 páginas), página a página.
Future<String> pdfText(Uint8List bytes) async => (await scanPdf(bytes, codes: false)).text;

/// Lee una entrada en PDF. `null` si no se puede abrir o no trae ni texto ni códigos.
Future<TicketRead?> readTicketPdf(Uint8List bytes, DateTime now) async {
  try {
    final pdf = await scanPdf(bytes);
    if (pdf.text.trim().isEmpty && pdf.codes.isEmpty) return null;
    return parseTicketText(pdf.text, now, big: pdf.big).withCodes(pdf.codes);
  } catch (_) {
    return null;
  }
}

/// Busca los códigos de una entrada ya guardada (las de versiones anteriores no los traen).
/// `null` si el archivo no se ha podido mirar.
Future<List<TicketCode>?> scanTicketCodes(Uint8List bytes, String fileName) async {
  try {
    if (fileName.toLowerCase().endsWith('.pdf')) return (await scanPdf(bytes)).codes;
    final dot = fileName.lastIndexOf('.');
    final scan = await TicketOcr.scanBytes(bytes, ext: dot < 0 ? '.jpg' : fileName.substring(dot).toLowerCase());
    final codes = scan?.codes ?? const <TicketCode>[];
    return codes.isNotEmpty ? codes : await qrInFile(bytes);
  } catch (_) {
    return null;
  }
}
