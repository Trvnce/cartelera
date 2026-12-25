import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'model.dart';
import 'ticket_pass.dart';

/// El código de una entrada (el QR, o el de barras): su contenido y de qué tipo es, para
/// volver a pintarlo grande y nítido al enseñarla.
class TicketCode {
  const TicketCode(this.value, [this.format = 'qr', this.text]);

  /// Lo que lee el lector de la puerta.
  final String value;

  /// `qr`, `aztec`, `pdf417`, `datamatrix`, `code128`, `code39`, `ean13`, `ean8`, `itf`…
  final String format;

  /// Lo que va escrito bajo el código (el localizador), si el archivo lo dice.
  final String? text;

  /// Solo se vuelve a pintar un código de texto corriente: uno con datos binarios podría
  /// no salir idéntico, y entonces se enseña el archivo original.
  bool get drawable => value.isNotEmpty && value.length <= 1200 && value.runes.every((r) => r >= 0x20 && r < 0x7f);

  Map<String, dynamic> toJson() => {'value': value, 'format': format, 'text': ?text};

  factory TicketCode.fromJson(Map<String, dynamic> j) =>
      TicketCode(j['value'] as String, j['format'] as String? ?? 'qr', j['text'] as String?);

  @override
  bool operator ==(Object other) => other is TicketCode && other.value == value && other.format == format;

  @override
  int get hashCode => Object.hash(value, format);
}

/// Cómo se le llama a un tipo de código: «QR» o, para los demás, lo que parece.
String codeName(String format) => switch (format) {
  'qr' => 'QR',
  'aztec' => 'Código Aztec',
  'pdf417' => 'Código PDF417',
  'datamatrix' => 'Código Data Matrix',
  _ => 'Código de barras',
};

/// Una entrada comprada: los datos del pase al que pertenece y el archivo original
/// (PDF o imagen) tal cual lo dio el cine, guardado dentro de la app.
class Ticket {
  Ticket({
    required this.id,
    required this.filmKey,
    required this.title,
    required this.cinema,
    required this.start,
    required this.file,
    required this.addedAt,
    this.room,
    this.seats,
    this.count = 1,
    this.version,
    this.originalName,
    this.remind = true,
    this.codes,
    this.tmdbId,
    this.poster,
    this.year,
    this.runtime,
  });

  final String id;

  /// Clave de la película en la cartelera (`Session.filmKey`).
  final String filmKey;
  final String title;
  final String cinema;
  final DateTime start;
  final String? room;
  final String? seats;
  final int count;
  final String? version;

  /// Nombre del archivo guardado, dentro de la carpeta de entradas.
  final String file;

  /// Nombre que tenía el archivo al elegirlo.
  final String? originalName;
  final DateTime addedAt;

  /// Avisar antes del pase (ver `ticket_reminder.dart`).
  final bool remind;

  /// Los códigos leídos del archivo (uno por entrada si el PDF trae varias). `null`: aún
  /// no se ha buscado (entradas guardadas con una versión anterior); vacío: no tiene.
  final List<TicketCode>? codes;

  /// La película en TMDB, cuando se eligió al escribir el título (o venía de la cartelera).
  final int? tmdbId;

  /// Dirección del cartel de la película.
  final String? poster;
  final int? year;

  /// Lo que dura la película, en minutos (de la cartelera o de TMDB), si se sabe.
  final int? runtime;

  /// Cuánto se deja la entrada a mano cuando no se sabe lo que dura la película: lo
  /// normal es llegar, como mucho, media hora tarde.
  static const defaultRuntime = 90;

  /// Cuándo acaba el pase: la hora de la entrada más lo que dura la película (o hora y media
  /// si no se sabe). Hasta entonces la entrada está en curso (en la app y en el aviso
  /// fijo); después pasa a «pasadas».
  DateTime get end => start.add(Duration(minutes: runtime ?? defaultRuntime));

  Ticket copyWith({bool? remind, List<TicketCode>? codes, int? runtime}) => Ticket(
    id: id,
    filmKey: filmKey,
    title: title,
    cinema: cinema,
    start: start,
    file: file,
    addedAt: addedAt,
    room: room,
    seats: seats,
    count: count,
    version: version,
    originalName: originalName,
    remind: remind ?? this.remind,
    codes: codes ?? this.codes,
    tmdbId: tmdbId,
    poster: poster,
    year: year,
    runtime: runtime ?? this.runtime,
  );

  bool get isPdf => file.toLowerCase().endsWith('.pdf');

  /// Pase de Wallet (.pkpass): el código se pinta a partir de su contenido.
  bool get isPass => file.toLowerCase().endsWith('.pkpass');

  /// La película ya ha acabado (ver [end]).
  bool isPast(DateTime now) => !now.isBefore(end);

  /// ¿Es la entrada de este pase? Misma película, mismo cine y misma hora.
  bool matches(Session s) =>
      s.filmKey == filmKey && s.cinema == cinema && s.start == start;

  Map<String, dynamic> toJson() => {
    'id': id,
    'film_key': filmKey,
    'title': title,
    'cinema': cinema,
    'start': start.toIso8601String(),
    'room': room,
    'seats': seats,
    'count': count,
    'version': version,
    'file': file,
    'original_name': originalName,
    'added_at': addedAt.toIso8601String(),
    'remind': remind,
    if (codes != null) 'codes': [for (final c in codes!) c.toJson()],
    if (tmdbId != null) 'tmdb_id': tmdbId,
    if (poster != null) 'poster': poster,
    if (year != null) 'year': year,
    if (runtime != null) 'runtime': runtime,
  };

  factory Ticket.fromJson(Map<String, dynamic> j) => Ticket(
    id: j['id'] as String,
    filmKey: j['film_key'] as String,
    title: j['title'] as String,
    cinema: j['cinema'] as String,
    start: DateTime.parse(j['start'] as String),
    room: j['room'] as String?,
    seats: j['seats'] as String?,
    count: (j['count'] as num?)?.toInt() ?? 1,
    version: j['version'] as String?,
    file: j['file'] as String,
    originalName: j['original_name'] as String?,
    addedAt: DateTime.parse(j['added_at'] as String),
    remind: j['remind'] as bool? ?? true,
    codes: j['codes'] is List
        ? [for (final c in (j['codes'] as List).whereType<Map<String, dynamic>>()) TicketCode.fromJson(c)]
        : null,
    tmdbId: (j['tmdb_id'] as num?)?.toInt(),
    poster: j['poster'] as String?,
    year: (j['year'] as num?)?.toInt(),
    runtime: (j['runtime'] as num?)?.toInt(),
  );
}

/// Extensiones que se aceptan al elegir el archivo de la entrada.
const ticketExtensions = ['pdf', 'png', 'jpg', 'jpeg', 'webp', 'heic', 'pkpass'];

/// Las entradas guardadas en el móvil: un índice (`tickets.json`) y, al lado, una copia
/// del archivo original de cada una. Nada sale del dispositivo.
class TicketStore extends ChangeNotifier {
  TicketStore({Future<Directory> Function()? dir}) : _dir = dir ?? _defaultDir;

  final Future<Directory> Function() _dir;
  Directory? _folder;

  static Future<Directory> _defaultDir() async =>
      Directory('${(await getApplicationSupportDirectory()).path}/tickets');

  List<Ticket> _all = const [];

  /// Todas, por hora del pase.
  List<Ticket> get all => _all;

  bool get isEmpty => _all.isEmpty;

  Future<Directory> _ensureFolder() async {
    final f = _folder ??= await _dir();
    if (!f.existsSync()) await f.create(recursive: true);
    return f;
  }

  File _index(Directory f) => File('${f.path}/tickets.json');

  Future<void> load() async {
    try {
      final f = await _ensureFolder();
      final idx = _index(f);
      if (!idx.existsSync()) return;
      final raw = await idx.readAsString();
      List list;
      var damaged = false;
      try {
        list = jsonDecode(raw) as List;
      } catch (_) {
        list = const [];
        damaged = true;
      }
      final read = <Ticket>[];
      for (final e in list) {
        // Una entrada ilegible no se lleva por delante a las demás.
        try {
          read.add(_withPassCode(f, Ticket.fromJson(e as Map<String, dynamic>)));
        } catch (_) {
          damaged = true;
        }
      }
      // El próximo guardado sustituye el índice: se aparta una copia de lo que no se entendió.
      if (damaged) await idx.copy('${f.path}/tickets.dañado.json');
      _all = _sorted(read);
      notifyListeners();
    } catch (_) {
      // Sin carpeta (pruebas) o con el índice dañado: se arranca sin entradas.
    }
  }

  /// Los pases de Wallet guardados con una versión anterior no traen su código copiado:
  /// se saca del propio pase (para la miniatura de Favoritas y la entrada en grande).
  static Ticket _withPassCode(Directory f, Ticket t) {
    if (!t.isPass || (t.codes?.isNotEmpty ?? false)) return t;
    try {
      final code = readWalletPass(File('${f.path}/${t.file}').readAsBytesSync())?.ticketCode;
      return code == null ? t : t.copyWith(codes: [code]);
    } catch (_) {
      return t;
    }
  }

  static List<Ticket> _sorted(List<Ticket> l) =>
      l..sort((a, b) => a.start.compareTo(b.start));

  /// Los guardados van de uno en uno: dos a la vez se pisarían el archivo temporal.
  Future<void>? _saving;

  Future<void> _save() {
    final before = _saving;
    final next = () async {
      if (before != null) {
        try {
          await before;
        } catch (_) {}
      }
      await _write();
    }();
    _saving = next;
    return next;
  }

  Future<void> _write() async {
    final f = await _ensureFolder();
    final tmp = File('${f.path}/tickets.json.tmp');
    await tmp.writeAsString(
      jsonEncode([for (final t in _all) t.toJson()]),
      flush: true,
    );
    await tmp.rename(_index(f).path);
  }

  /// El archivo original de una entrada (puede no existir si se borró desde fuera).
  File? fileOf(Ticket t) =>
      _folder == null ? null : File('${_folder!.path}/${t.file}');

  /// Guarda una entrada nueva para [session] con una copia de [bytes]. Si ese pase ya
  /// tenía entrada, la sustituye.
  Future<Ticket> add({
    required Session session,
    required String title,
    required List<int> bytes,
    required String fileName,
    String? room,
    String? seats,
    int count = 1,
    DateTime? now,
    List<TicketCode>? codes,
    String? filmKey,
    int? tmdbId,
    String? poster,
    int? year,
    int? runtime,
  }) async {
    final f = await _ensureFolder();
    final at = now ?? DateTime.now();
    final id = at.microsecondsSinceEpoch.toRadixString(36);
    final dot = fileName.lastIndexOf('.');
    final ext = dot < 0 ? '' : fileName.substring(dot + 1).toLowerCase();
    final stored = '$id.${ticketExtensions.contains(ext) ? ext : 'bin'}';
    await File('${f.path}/$stored').writeAsBytes(bytes, flush: true);
    String? clean(String? s) => s == null || s.trim().isEmpty ? null : s.trim();
    final t = Ticket(
      id: id,
      filmKey: filmKey ?? session.filmKey,
      title: title,
      cinema: session.cinema,
      start: session.start,
      room: clean(room),
      seats: clean(seats),
      count: count < 1 ? 1 : count,
      version: session.version,
      file: stored,
      originalName: fileName,
      addedAt: at,
      codes: codes,
      tmdbId: tmdbId,
      poster: poster ?? session.poster,
      year: year ?? session.year,
      runtime: _validRuntime(runtime ?? session.durationMin),
    );
    bool same(Ticket o) => o.filmKey == t.filmKey && o.cinema == t.cinema && o.start == t.start;
    final replaced = [
      for (final o in _all)
        if (same(o)) o,
    ];
    _all = _sorted([
      for (final o in _all)
        if (!same(o)) o,
      t,
    ]);
    await _save();
    for (final o in replaced) {
      await _deleteFile(f, o);
    }
    notifyListeners();
    return t;
  }

  /// Activa o quita el aviso de una entrada.
  Future<void> setRemind(String id, bool remind) => _update(id, (t) => t.copyWith(remind: remind));

  /// Apunta lo que dura la película de cada entrada en [runtimes] (id → minutos), para que
  /// la entrada sepa cuándo acaba aunque el pase ya no esté en la cartelera.
  Future<void> setRuntimes(Map<String, int> runtimes) async {
    final changes = {
      for (final e in runtimes.entries)
        if (_validRuntime(e.value) case final m? when byId(e.key) != null && byId(e.key)!.runtime != m) e.key: m,
    };
    if (changes.isEmpty) return;
    _all = [
      for (final t in _all)
        if (changes[t.id] case final m?) t.copyWith(runtime: m) else t,
    ];
    notifyListeners();
    await _ensureFolder();
    await _save();
  }

  /// Una duración creíble (un dato raro de una web no deja la entrada activa días).
  static int? _validRuntime(int? m) => m != null && m > 0 && m <= 600 ? m : null;

  /// Guarda los códigos leídos del archivo de una entrada (vacío: no tiene ninguno).
  Future<void> setCodes(String id, List<TicketCode> codes) => _update(id, (t) => t.copyWith(codes: codes));

  Future<void> _update(String id, Ticket Function(Ticket) change) async {
    _all = [
      for (final t in _all)
        if (t.id == id) change(t) else t,
    ];
    notifyListeners();
    await _ensureFolder();
    await _save();
  }

  Future<void> remove(String id) async {
    final gone = [
      for (final t in _all)
        if (t.id == id) t,
    ];
    if (gone.isEmpty) return;
    _all = [
      for (final t in _all)
        if (t.id != id) t,
    ];
    notifyListeners();
    final f = await _ensureFolder();
    await _save();
    for (final t in gone) {
      await _deleteFile(f, t);
    }
  }

  /// Quita una entrada de la lista pero deja su archivo, para poder deshacerlo con
  /// [restore]. Si no se deshace, hay que llamar a [forget] para borrar el archivo.
  Future<Ticket?> take(String id) async {
    final t = byId(id);
    if (t == null) return null;
    _all = [
      for (final o in _all)
        if (o.id != id) o,
    ];
    notifyListeners();
    await _save();
    return t;
  }

  /// Devuelve a la lista una entrada quitada con [take].
  Future<void> restore(Ticket t) async {
    if (byId(t.id) != null) return;
    _all = _sorted([..._all, t]);
    notifyListeners();
    await _save();
  }

  /// Borra el archivo de una entrada quitada con [take] (si no ha vuelto a la lista).
  Future<void> forget(Ticket t) async {
    if (byId(t.id) != null) return;
    await _deleteFile(await _ensureFolder(), t);
  }

  Future<void> _deleteFile(Directory f, Ticket t) async {
    try {
      final file = File('${f.path}/${t.file}');
      if (file.existsSync()) await file.delete();
    } catch (_) {}
  }

  Ticket? byId(String id) {
    for (final t in _all) {
      if (t.id == id) return t;
    }
    return null;
  }

  /// La entrada de un pase, si la hay.
  Ticket? forSession(Session s) {
    for (final t in _all) {
      if (t.matches(s)) return t;
    }
    return null;
  }

  bool hasFilm(String filmKey, DateTime now) =>
      _all.any((t) => t.filmKey == filmKey && !t.isPast(now));
}
