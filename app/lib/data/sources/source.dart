import 'dart:io';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as hp;
import 'package:http/http.dart' as http;

import '../model.dart';
import '../net.dart';

/// Un lector: lee la web de un cine (o varios) y devuelve sus pases.
class Source {
  const Source({
    required this.id,
    required this.name,
    required this.url,
    required this.fetch,
    this.emptyIsOk = false,
    this.timeout = const Duration(minutes: 3),
  });
  final String id;
  final String name; // nombre visible en la pantalla de fuentes
  final String url; // web del cine
  final Future<List<Session>> Function(Net net) fetch;

  /// Que no salga ningún pase es normal (no un fallo de lectura): p. ej., eCartelera solo
  /// publica las sesiones de hoy que aún no han empezado, y de noche no queda ninguna. El
  /// propio lector lanza un error si la página no tiene la forma esperada.
  final bool emptyIsOk;

  /// Tiempo máximo de la lectura. Cuenta también la espera en la fila de su web: los cines
  /// de eCartelera comparten web y esperan unos a otros, así que necesitan más.
  final Duration timeout;
}

/// Lectura a medias: el lector trae [sessions], pero algo ha fallado por el camino (p. ej.
/// la mitad de los días no cargó). La app enseña [message] como aviso, se queda con estos
/// pases y conserva además los pases futuros de la lectura anterior que no hayan salido.
class PartialRead implements Exception {
  PartialRead(this.sessions, this.message, {this.minor = false});
  final List<Session> sessions;
  final String message;

  /// Falta poco (alguna ficha suelta): no merece un aviso, pero los pases futuros que ya se
  /// conocían y no han salido se conservan igual.
  final bool minor;
  @override
  String toString() => message;
}

/// Lee las páginas de un cine una a una. La que falla se cuenta y se sigue con las demás; al
/// acabar, [finish] decide si lo leído vale, si hay que avisar o si es un fallo entero.
class PageReader {
  /// Con tantas seguidas sin responder, la web está caída: no se espera a las que quedan
  /// (se agotaría el tiempo de la fuente y se perdería también lo ya leído).
  static const _giveUpAfter = 3;

  int _total = 0, _failed = 0, _inARow = 0;
  Object? _error;
  StackTrace? _trace;

  /// El resultado de [read], o null si ha fallado. Un corte de red se reintenta una vez.
  Future<T?> read<T>(Future<T> Function() read) async {
    _total++;
    if (_inARow >= _giveUpAfter) {
      _failed++;
      return null;
    }
    for (var attempt = 0;; attempt++) {
      try {
        final r = await read();
        _inARow = 0;
        return r;
      } catch (e, st) {
        if (attempt == 0 && (e is SocketException || e is http.ClientException)) {
          await Future<void>.delayed(const Duration(seconds: 1));
          continue;
        }
        _failed++;
        _inARow++;
        _error = e;
        _trace = st;
        return null;
      }
    }
  }

  /// Lo leído ([out]) si no ha fallado nada. Si falta algo, un [PartialRead]: con aviso si es
  /// la mitad o más; si no, callado (se conservan los pases que ya se conocían). [what]:
  /// «días de Renoir», «películas de Capitol»…
  List<Session> finish(List<Session> out, String what) {
    if (_failed == 0) return out;
    if (out.isEmpty) Error.throwWithStackTrace(_error!, _trace!);
    throw PartialRead(out, 'No cargaron $_failed de $_total $what', minor: _failed * 2 < _total);
  }
}

/// Recorre los elementos de una API. El que venga raro (un campo que falta o de otro tipo) se
/// salta y no tumba el resto; si son más de la mitad, la web ha cambiado y se lanza el error.
void eachItem<T>(Iterable<Object?> items, void Function(T item) read) {
  var total = 0, failed = 0;
  Object? error;
  StackTrace? trace;
  for (final i in items) {
    total++;
    try {
      read(i as T);
    } catch (e, st) {
      failed++;
      error = e;
      trace = st;
    }
  }
  if (failed * 2 > total) Error.throwWithStackTrace(error!, trace!);
}

Document parseHtml(String s) => hp.parse(s);

String txt(Element? e) => (e?.text ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

Element? q(Element e, String sel) => e.querySelector(sel);
List<Element> qa(Element e, String sel) => e.querySelectorAll(sel);
