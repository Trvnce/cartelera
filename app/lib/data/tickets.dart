import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'model.dart';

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

  bool get isPdf => file.toLowerCase().endsWith('.pdf');

  /// Pase de Wallet (.pkpass): el código se pinta a partir de su contenido.
  bool get isPass => file.toLowerCase().endsWith('.pkpass');

  /// La sesión ya ha pasado (con margen: una película larga sigue «en curso»).
  bool isPast(DateTime now) => now.isAfter(start.add(const Duration(hours: 4)));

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
      final list = jsonDecode(await idx.readAsString()) as List;
      _all = _sorted([
        for (final e in list) Ticket.fromJson(e as Map<String, dynamic>),
      ]);
      notifyListeners();
    } catch (_) {
      // Sin carpeta (pruebas) o con el índice dañado: se arranca sin entradas.
    }
  }

  static List<Ticket> _sorted(List<Ticket> l) =>
      l..sort((a, b) => a.start.compareTo(b.start));

  Future<void> _save() async {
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
      filmKey: session.filmKey,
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
    );
    final replaced = [
      for (final o in _all)
        if (o.matches(session)) o,
    ];
    _all = _sorted([
      for (final o in _all)
        if (!o.matches(session)) o,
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
  Future<void> setRemind(String id, bool remind) async {
    _all = [
      for (final t in _all)
        if (t.id == id)
          Ticket(
            id: t.id,
            filmKey: t.filmKey,
            title: t.title,
            cinema: t.cinema,
            start: t.start,
            room: t.room,
            seats: t.seats,
            count: t.count,
            version: t.version,
            file: t.file,
            originalName: t.originalName,
            addedAt: t.addedAt,
            remind: remind,
          )
        else
          t,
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
