import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'model.dart';
import 'tickets.dart';

/// Añadir el pase de una entrada al calendario del móvil. No se escribe nada a escondidas:
/// se abre la pantalla de «nuevo evento» del calendario (Google Calendar o el que haya en
/// Android; el de Apple en iPhone) ya rellena, y la persona solo tiene que guardarla.
/// Por eso no hace falta pedir permiso del calendario. Canal propio, sin plugin:
/// MainActivity.kt y AppDelegate.swift.
abstract final class TicketCalendar {
  static const _channel = MethodChannel('cartelera/calendar');
  static final bool supported = !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// El evento: la película, el cine, de la hora del pase hasta que acaba (la duración
  /// de la cartelera, o dos horas si no se sabe) y en la nota la sala y las butacas.
  @visibleForTesting
  static Map<String, Object> event(Ticket t, List<Session> sessions) {
    int? minutes = t.runtime;
    for (final s in sessions) {
      if (t.matches(s)) minutes ??= s.durationMin;
    }
    final end = t.start.add(Duration(minutes: minutes ?? 120));
    final notes = [
      if (t.room != null && t.room!.trim().isNotEmpty) t.room!.trim(),
      if (t.seats != null && t.seats!.trim().isNotEmpty) t.seats!.trim(),
      if (t.count > 1) '${t.count} entradas',
    ].join(' · ');
    return {
      'title': t.title,
      'location': t.cinema,
      'notes': notes.isEmpty ? 'Entrada guardada en Cartelera' : '$notes\nEntrada guardada en Cartelera',
      'start': t.start.millisecondsSinceEpoch,
      'end': end.millisecondsSinceEpoch,
    };
  }

  /// Abre el calendario con el pase. false si no hay calendario o no se ha podido abrir.
  static Future<bool> add(Ticket t, List<Session> sessions) async {
    if (!supported) return false;
    try {
      return await _channel.invokeMethod<bool>('add', event(t, sessions)) ?? false;
    } catch (_) {
      return false;
    }
  }
}
