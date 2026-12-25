import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'tickets.dart';

/// Avisos de las entradas (solo Android, TicketReminder.kt): una hora antes del pase llega
/// un aviso y, desde media hora antes hasta que acaba la película, queda fijo (en Android 16
/// como «actualización en vivo»). Al tocarlo se abre la entrada, lista para enseñar.
abstract final class TicketReminders {
  static const _channel = MethodChannel('cartelera/tickets');
  static final bool supported = !kIsWeb && Platform.isAndroid;

  /// Lo que se le pasa a Android: las entradas con aviso cuyo pase no ha terminado.
  /// El final es el mismo que usa la app para pasarla a «pasadas» ([Ticket.end]).
  @visibleForTesting
  static List<Map<String, Object>> payload(List<Ticket> tickets, DateTime now) {
    final out = <Map<String, Object>>[];
    for (final t in tickets) {
      if (!t.remind) continue;
      final end = t.end;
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
  static Future<void> sync(List<Ticket> tickets, DateTime now) async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('sync', {
        'tickets': jsonEncode(payload(tickets, now)),
      });
    } catch (_) {
      // Sin avisos la entrada sigue en la app: no es motivo para molestar.
    }
  }

  /// Abre los ajustes de notificaciones de la app en Android.
  static Future<void> openNotificationSettings() async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('notificationSettings');
    } catch (_) {}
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
