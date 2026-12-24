import 'package:html/dom.dart';
import 'package:html/parser.dart' as hp;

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

Document parseHtml(String s) => hp.parse(s);

String txt(Element? e) => (e?.text ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

Element? q(Element e, String sel) => e.querySelector(sel);
List<Element> qa(Element e, String sel) => e.querySelectorAll(sel);
