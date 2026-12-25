// Utilidades de texto y fechas compartidas por los lectores (port de cartelera/text.py).

const months = {
  'ene': 1, 'enero': 1, 'feb': 2, 'febrero': 2, 'mar': 3, 'marzo': 3, 'abr': 4, 'abril': 4,
  'may': 5, 'mayo': 5, 'jun': 6, 'junio': 6, 'jul': 7, 'julio': 7, 'ago': 8, 'agosto': 8,
  'sep': 9, 'sept': 9, 'septiembre': 9, 'oct': 10, 'octubre': 10, 'nov': 11, 'noviembre': 11,
  'dic': 12, 'diciembre': 12,
};

int? monthOf(String s) {
  final k = s.toLowerCase().trim();
  return months[k] ?? months[k.length >= 3 ? k.substring(0, 3) : k];
}

String clean(String? s) => (s ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

DateTime today() {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day);
}

/// Las carteleras no dan el año: el de hoy, salvo que la fecha quede muy atrás (en diciembre,
/// «3 de enero» es del año que viene) o demasiado lejos (en enero, un «30 de diciembre» que
/// aún no han quitado ya pasó: no es un pase para dentro de un año).
int inferYear(int month, int day, [DateTime? ref]) {
  final t = ref ?? today();
  var y = t.year;
  final away = DateTime(y, month, day).difference(t).inDays;
  if (away < -60) y += 1;
  if (away > 300) y -= 1;
  return y;
}

/// Fecha + «20:15» / «20.15» / «20:15h».
DateTime at(DateTime d, String hhmm) {
  final m = RegExp(r'(\d{1,2})[:.](\d{2})').firstMatch(hhmm);
  if (m == null) throw FormatException('Hora no válida: $hhmm');
  final h = int.parse(m.group(1)!), min = int.parse(m.group(2)!);
  // «24:30» existe en alguna web (pase de madrugada, día siguiente); «25:70», no.
  if (h > 24 || min > 59) throw FormatException('Hora no válida: $hhmm');
  return DateTime(d.year, d.month, d.day, h, min);
}

/// Como [at], pero null si la hora no se entiende («Agotado», «25:70»): un pase mal escrito
/// se salta y no tumba la lectura de todo el cine.
DateTime? tryAt(DateTime d, String hhmm) {
  try {
    return at(d, hhmm);
  } on FormatException {
    return null;
  }
}

/// [n] días después de [d], a la misma hora. Sumar 24 horas falla los días de cambio de hora.
DateTime plusDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n, d.hour, d.minute);

final _versionPatterns = <(String, RegExp)>[
  ('VOSE', RegExp(r'v\.?\s?o\.?\s?s\.?\s?e|vose|subtitulad|sub\.?\s*castellano|v\.o\.\s*sub', caseSensitive: false)),
  ('DOBLADA', RegExp(r'doblad|\bv\.?\s?e\.?(?=\W|$)|\(cast\)', caseSensitive: false)),
  ('ES', RegExp(r'versi[oó]n original castellano|original en castellano', caseSensitive: false)),
  ('VO', RegExp(r'\bv\.?\s?o\.?(?!\s*s)(?=\W|$)|versi[oó]n original', caseSensitive: false)),
];

String? detectVersion(List<String?> texts) {
  final t = texts.whereType<String>().join(' ').toLowerCase();
  for (final (code, pat) in _versionPatterns) {
    if (pat.hasMatch(t)) return code;
  }
  return null;
}

/// Versión según la ficha oficial de la copia: idioma hablado («Doblada Castellano»,
/// «ORIGINAL OTRAS») y subtítulos («Castellano», «SIN SUBTITULOS»). Original en otro idioma
/// y sin subtítulos no es creíble en una sala comercial: se deja sin versión.
String? spokenVersion(String? spoken, String? subtitles) {
  final s = (spoken ?? '').toLowerCase();
  if (s.contains('doblad')) return 'DOBLADA';
  if (!s.contains('original')) return null;
  if (s.contains('castellano') || s.contains('español')) return 'ES';
  return (subtitles ?? '').toLowerCase().contains('castellano') ? 'VOSE' : null;
}

/// Quita «(VOSE)», «(V.O.S.E.)», «(DOBLADA AL ESPAÑOL)», «(OCAP)»… del título.
String stripVersion(String title) => clean(title.replaceAll(
    RegExp(r'\s*[\(\[](v\.?\s?o\.?\s?s?\.?\s?e?\.?|vose|vos|vo|doblada[^)\]]*|ocap|cast|v\.e\.)[\)\]]\s*', caseSensitive: false),
    ' '));

/// «EL PRECIO DE LA RED» → «El precio de la red» (solo títulos enteros en mayúsculas).
String tidyTitle(String t) {
  final letters = t.runes.map(String.fromCharCode).where((c) => c.toLowerCase() != c.toUpperCase()).toList();
  if (letters.isEmpty || letters.any((c) => c != c.toUpperCase())) return t;
  final s = t.toLowerCase();
  return s.replaceAllMapped(RegExp(r'(^|[.:¿¡!?]\s+|\(\s*)(\p{L})', unicode: true),
      (m) => '${m.group(1)}${m.group(2)!.toUpperCase()}');
}

/// «festival rizoma» → «Festival Rizoma».
String capWords(String s) => s
    .toLowerCase()
    .split(' ')
    .where((w) => w.isNotEmpty)
    .map((w) => w[0].toUpperCase() + w.substring(1))
    .join(' ');

final _cyclePrefix = RegExp(
    r'cl[aá]sicos|ciclo|festival|cinemad|muestra|semana|domingo|jueves|noche|retrospectiva|homenaje|especial|foro|filmoteca|documenta|rizoma|m[aá]rgenes',
    caseSensitive: false);

/// «Domingo de clásicos: Alien» → («Alien», «Domingo de clásicos»).
(String, String?) splitCycle(String title) {
  final i = title.indexOf(':');
  if (i < 0) return (title, null);
  final pre = clean(title.substring(0, i));
  final post = clean(title.substring(i + 1));
  if (post.isNotEmpty && pre.length <= 45 && _cyclePrefix.hasMatch(pre)) return (post, pre);
  return (title, null);
}

/// Resuelve rutas relativas.
String? absUrl(String base, String? href) {
  if (href == null || href.trim().isEmpty) return null;
  return Uri.parse(base).resolve(href.trim()).toString();
}

final _num = RegExp(r'\d+');
int? firstInt(String? s) {
  final m = _num.firstMatch(s ?? '');
  return m == null ? null : int.parse(m.group(0)!);
}

/// Hora de Madrid (sin depender de la zona del móvil) de un instante en segundos Unix.
/// Horario de verano europeo: del último domingo de marzo al último de octubre, a la 01:00 UTC.
DateTime madridFromEpoch(int seconds) {
  final u = DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);
  DateTime lastSunday(int month) {
    var d = DateTime.utc(u.year, month + 1, 1).subtract(const Duration(days: 1));
    while (d.weekday != DateTime.sunday) {
      d = d.subtract(const Duration(days: 1));
    }
    return DateTime.utc(d.year, d.month, d.day, 1);
  }

  final summer = !u.isBefore(lastSunday(3)) && u.isBefore(lastSunday(10));
  final l = u.add(Duration(hours: summer ? 2 : 1));
  return DateTime(l.year, l.month, l.day, l.hour, l.minute);
}
