import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'model.dart';
import 'tickets.dart';

/// Avisos de las entradas (solo Android, TicketReminder.kt): una hora antes del pase llega
/// un aviso y, desde media hora antes hasta que acaba la película, queda fijo (en Android 16
/// como «actualización en vivo»). Al tocarlo se abre la entrada, lista para enseñar.
abstract final class TicketReminders {
  static const _channel = MethodChannel('cartelera/tickets');
  static final bool supported = !kIsWeb && Platform.isAndroid;

  /// Lo que se le pasa a Android: las entradas con aviso cuyo pase no ha terminado.
  /// El final es la duración del pase en la cartelera (o dos horas y media) más un margen.
  @visibleForTesting
  static List<Map<String, Object>> payload(
    List<Ticket> tickets,
    List<Session> sessions,
    DateTime now,
  ) {
    final out = <Map<String, Object>>[];
    for (final t in tickets) {
      if (!t.remind) continue;
      int? minutes;
      for (final s in sessions) {
        if (t.matches(s)) minutes = s.durationMin;
      }
      final end = t.start.add(Duration(minutes: (minutes ?? 150) + 15));
      if (!end.isAfter(now)) continue;
      final place = [if (t.cinema.isNotEmpty) t.cinema, ?t.room].join(' · ');
      out.add({
        'id': t.id,
        'title': t.title,
        'time':
            '${t.start.hour.toString().padLeft(2, '0')}:${t.start.minute.toString().padLeft(2, '0')}',
        'place': place,
        'seats': t.seats ?? '',
        'start': t.start.millisecondsSinceEpoch,
        'end': end.millisecondsSinceEpoch,
      });
    }
    return out;
  }

  /// Programa los avisos de [tickets] y quita los de las entradas que ya no están.
  static Future<void> sync(
    List<Ticket> tickets,
    List<Session> sessions,
    DateTime now,
  ) async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('sync', {
        'tickets': jsonEncode(payload(tickets, sessions, now)),
      });
    } catch (_) {
      // Sin avisos la entrada sigue en la app: no es motivo para molestar.
    }
  }

  /// [onOpen] recibe el id de la entrada cuyo aviso se ha tocado. Devuelve el id con el que
  /// se abrió la app, si fue por un aviso.
  ///
  /// [onFile] recibe (ruta, nombre) de un archivo compartido con la app desde otra
  /// («Compartir → Cartelera» o un pase de Wallet abierto con ella).
  static Future<String?> init({
    required ValueChanged<String> onOpen,
    void Function(String path, String name)? onFile,
  }) async {
    if (!supported) return null;
    void file(Object? a) {
      if (onFile == null || a is! Map) return;
      final path = a['path'], name = a['name'];
      if (path is String && name is String) onFile(path, name);
    }

    _channel.setMethodCallHandler((call) async {
      final id = call.arguments;
      if (call.method == 'open' && id is String && id.isNotEmpty) onOpen(id);
      if (call.method == 'incoming') file(call.arguments);
    });
    try {
      file(await _channel.invokeMethod<Object?>('initialFile'));
    } catch (_) {}
    try {
      return await _channel.invokeMethod<String>('initial');
    } catch (_) {
      return null;
    }
  }
}
