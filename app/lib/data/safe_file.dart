import 'dart:io';

/// Quién escribe: la pantalla («ui») o la comprobación en segundo plano («fondo»). Pueden
/// guardar el mismo fichero a la vez, y cada una usa su propio borrador.
String safeWriter = 'ui';

final _last = <String, Future<void>>{};

/// Escribe [text] en [f] sin dejarlo nunca a medias: primero en un borrador y luego se cambia
/// de nombre, que es instantáneo. Si el móvil se apaga o Android cierra la app a mitad, queda
/// entero lo que había antes. Dos guardados del mismo fichero van uno detrás de otro.
Future<void> writeSafely(File f, String text) {
  final before = _last[f.path];
  final next = () async {
    if (before != null) {
      try {
        await before;
      } catch (_) {}
    }
    final tmp = File('${f.path}.$safeWriter.tmp');
    await tmp.writeAsString(text, flush: true);
    await tmp.rename(f.path);
  }();
  return _last[f.path] = next;
}
