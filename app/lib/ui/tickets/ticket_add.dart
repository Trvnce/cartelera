import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/model.dart';
import '../../data/ticket_ocr.dart';
import '../../data/ticket_pass.dart';
import '../../data/ticket_reader.dart';
import '../../data/tickets.dart';
import '../app_model.dart';
import '../format.dart';
import 'ticket_choose_screen.dart';
import 'ticket_edit_screen.dart';

/// Elige el archivo de una entrada y sigue con [addTicketFile]. Devuelve `true` si se llegó
/// a abrir la pantalla de revisar.
Future<bool> pickAndAddTicket(
  BuildContext context,
  AppModel model, {
  required bool gallery,
  Film? film,
  Session? chosen,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  if (_picking) return false; // dos toques seguidos abrían dos veces el selector
  _picking = true;
  try {
    // Con «cualquier archivo»: no todos los móviles saben filtrar por .pkpass.
    final f = gallery ? await FilePicker.pickFile(type: FileType.image) : await FilePicker.pickFile(type: FileType.any);
    if (f == null) return false;
    final bytes = await f.xFile.readAsBytes();
    if (!context.mounted) return false;
    return await addTicketFile(context, model, bytes: bytes, name: f.name, film: film, chosen: chosen);
  } catch (_) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('No se ha podido abrir ese archivo')));
    return false;
  } finally {
    _picking = false;
  }
}

bool _picking = false;

/// Lee el archivo de una entrada (PDF, imagen o pase de Wallet) y abre «Revisa la entrada».
///
/// Con [film] (desde la ficha) la película ya se sabe: el pase es el que digan el día y la
/// hora de la entrada o, si no se leen, [chosen]. Sin [film] (desde Favoritas o compartida
/// desde otra app) se busca el pase en toda la cartelera; si hay varios posibles se eligen
/// y, si no hay ninguno, la entrada se guarda sin enlazar.
/// Devuelve `true` si se llegó a abrir la pantalla de revisar.
Future<bool> addTicketFile(
  BuildContext context,
  AppModel model, {
  required Uint8List bytes,
  required String name,
  Film? film,
  Session? chosen,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  void say(String text) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 5)));
  try {
    final lower = name.toLowerCase();
    final dot = lower.lastIndexOf('.');
    final ext = dot < 0 ? '' : lower.substring(dot + 1);
    if (!ticketExtensions.contains(ext)) {
      say('Ese archivo no es una entrada: elige un PDF, una imagen o un pase de Wallet.');
      return false;
    }
    // Leer un PDF o una captura puede tardar unos segundos: que se vea que está en ello.
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Leyendo la entrada…'), duration: Duration(seconds: 30)));
    final TicketRead? read;
    if (ext == 'pdf') {
      read = await readTicketPdf(bytes, model.now);
    } else if (ext == 'pkpass') {
      read = readTicketPass(bytes, model.now);
      if (read == null) {
        say('Ese pase de Wallet no se puede abrir.');
        return false;
      }
    } else {
      read = await readTicketImage(bytes, name, model.now);
    }
    messenger.hideCurrentSnackBar();
    final image = ext != 'pdf' && ext != 'pkpass';
    Iterable<String> titles(String key) {
      final m = model.meta.of(key);
      return [?m?.title, ?m?.originalTitle];
    }

    Session? session;
    var manual = false;
    var found = false;
    // Una entrada que dice su cine (un pase de Wallet) solo se une a un pase de ese cine.
    bool here(Session s) => read == null || sameCinema(read, s);
    final filmSessions = film == null ? const <Session>[] : film.sessions.where(here).toList();
    if (film != null && filmSessions.isNotEmpty) {
      session =
          (read == null
              ? null
              : matchTicket(read, filmSessions, sameFilm: true)?.session) ??
          (chosen != null && here(chosen) ? chosen : null) ??
          filmSessions.first;
    } else {
      // Desde Favoritas: 1) el pase que encaja sin dudas; 2) si hay varios posibles, se
      // eligen en «¿Cuál es tu película?»; 3) si no hay ninguno, se guarda sin enlazar.
      session = read == null
          ? null
          : matchTicket(read, model.upcoming, titles: titles)?.session;
      found = session != null;
      if (session == null) {
        final candidates = read == null
            ? const <Session>[]
            : ticketCandidates(read, model.upcoming, titles: titles);
        if (candidates.isNotEmpty) {
          final choice = await navigator.push(
            MaterialPageRoute<TicketChoice>(
              builder: (_) => TicketChooseScreen(
                candidates: candidates,
                now: model.now,
                readLine: _readLine(read!, model),
              ),
            ),
          );
          if (choice == null) return false;
          session = choice.session;
        }
        if (session == null) {
          manual = true;
          final now = model.now;
          final d = read?.date ?? DateTime(now.year, now.month, now.day);
          session = Session(
            source: 'entrada',
            cinema:
                (read == null
                    ? null
                    : ticketCinema(read, {
                        for (final s in model.upcoming) s.cinema,
                      })) ??
                '',
            title: read?.title == null ? '' : stripVersion(read!.title!),
            start: DateTime(
              d.year,
              d.month,
              d.day,
              read?.hour ?? 20,
              read?.minute ?? 0,
            ),
          );
        }
      }
    }
    final target = session;
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => TicketEditScreen(
          model: model,
          title: film?.title ?? target.title,
          session: target,
          bytes: bytes,
          fileName: name,
          read: read,
          image: image,
          manual: manual,
          found: found,
        ),
      ),
    );
    return true;
  } catch (_) {
    say('No se ha podido abrir ese archivo');
    return false;
  }
}

/// Lo leído de la entrada, en una línea, para «¿Cuál es tu película?».
String? _readLine(TicketRead r, AppModel model) {
  final parts = [
    if (r.date != null) fmtDate(r.date!),
    if (r.hour != null) fmtTime(DateTime(2000, 1, 1, r.hour!, r.minute ?? 0)),
    ?r.title,
    ?ticketCinema(r, {for (final s in model.upcoming) s.cinema}),
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}
