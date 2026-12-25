import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// Descargas educadas desde el móvil: navegador «normal», una petición cada
/// [perHostGap] por web y caché en memoria durante una actualización.
class Net {
  Net._(this._client);

  static const userAgent =
      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Mobile Safari/537.36 CarteleraPersonal/1.0';
  static const perHostGap = Duration(milliseconds: 900);
  static const timeout = Duration(seconds: 30);

  final http.Client _client;
  final Map<String, Future<Uint8List>> _cache = {};
  final Map<String, Future<void>> _hostQueue = {};

  /// Algunas webs (Embajadores) no envían su certificado intermedio y Android no lo
  /// descarga solo: se añade a la confianza del cliente desde los assets.
  static Future<Net> create() async {
    final ctx = SecurityContext(withTrustedRoots: true);
    for (final a in const ['assets/certs/intermediates.pem']) {
      try {
        final pem = await rootBundle.load(a);
        ctx.setTrustedCertificatesBytes(pem.buffer.asUint8List());
      } catch (_) {/* sin intermedios extra */}
    }
    final io = HttpClient(context: ctx)
      ..connectionTimeout = const Duration(seconds: 15)
      ..userAgent = userAgent;
    return Net._(IOClient(io));
  }

  void close() => _client.close();

  /// Una petición fallida no se queda en la caché: si no, reintentarla dentro de la
  /// misma actualización devolvería el mismo error sin volver a preguntar a la web.
  ///
  /// [headers] se añaden a los de siempre (p. ej. `Origin` para una API que solo responde
  /// a la web del cine). Con [post], la petición es un POST sin cuerpo (Ocine).
  Future<Uint8List> getBytes(String url, {Map<String, String>? headers, bool post = false}) {
    final key = post ? 'POST $url' : url;
    return _cache.putIfAbsent(key, () => _fetch(url, headers: headers, post: post).catchError((Object e, StackTrace st) {
          _cache.remove(key);
          return Future<Uint8List>.error(e, st);
        }));
  }

  Future<String> getText(String url, {Map<String, String>? headers, bool post = false}) async =>
      decode(await getBytes(url, headers: headers, post: post));

  Future<dynamic> getJson(String url, {Map<String, String>? headers, bool post = false}) async =>
      decodeJson(await getText(url, headers: headers, post: post));

  /// Envía un formulario (POST con [fields]). Sin caché: cada envío depende del anterior.
  Future<String> postForm(String url, Map<String, String> fields) async =>
      decode(await _fetch(url, post: true, body: fields));

  /// POST con un cuerpo JSON (APIs GraphQL). Sin caché, como [postForm].
  Future<dynamic> postJson(String url, Object body, {Map<String, String>? headers}) async =>
      jsonDecode(decode(await _fetch(url, post: true, body: jsonEncode(body), headers: {'Content-Type': 'application/json', ...?headers})));

  Future<Uint8List> _fetch(String url, {Map<String, String>? headers, bool post = false, Object? body}) async {
    final host = Uri.parse(url).host;
    // Encola por web: la siguiente petición al mismo host espera a la anterior + hueco.
    final prev = _hostQueue[host] ?? Future<void>.value();
    final done = Completer<void>();
    _hostQueue[host] = done.future;
    await prev;
    try {
      final h = {
        'Accept-Language': 'es-ES,es;q=0.9',
        'Accept': 'text/html,application/json,application/pdf,*/*',
        ...?headers,
      };
      final resp = await (post ? _client.post(Uri.parse(url), headers: h, body: body) : _client.get(Uri.parse(url), headers: h)).timeout(timeout);
      if (resp.statusCode >= 400) {
        throw HttpException('HTTP ${resp.statusCode}', uri: Uri.parse(url));
      }
      return resp.bodyBytes;
    } finally {
      Future<void>.delayed(perHostGap, done.complete);
    }
  }

  /// UTF-8 y, si no cuadra, Windows-1252 (algunas webs mezclan).
  static String decode(Uint8List b) {
    try {
      return utf8.decode(b);
    } on FormatException {
      return String.fromCharCodes([for (final c in b) c >= 0x80 && c < 0xa0 ? _cp1252[c - 0x80] : c]);
    }
  }

  /// Lo que Windows-1252 tiene donde Latin-1 no tiene nada: «€», comillas tipográficas, rayas…
  static const _cp1252 = [
    0x20ac, 0x81, 0x201a, 0x0192, 0x201e, 0x2026, 0x2020, 0x2021, 0x02c6, 0x2030, 0x0160, 0x2039, 0x0152, 0x8d, 0x017d, 0x8f, //
    0x90, 0x2018, 0x2019, 0x201c, 0x201d, 0x2022, 0x2013, 0x2014, 0x02dc, 0x2122, 0x0161, 0x203a, 0x0153, 0x9d, 0x017e, 0x0178,
  ];
}

/// Lee un JSON aunque traiga saltos de línea o tabuladores sueltos dentro de los textos
/// (inválidos, pero la agenda del Ayuntamiento los manda a veces, y uno solo dejaba sin leer
/// los cientos de actividades restantes). Solo se repasa si no se puede leer tal cual.
dynamic decodeJson(String body) {
  try {
    return jsonDecode(body);
  } on FormatException {
    final out = StringBuffer();
    var inText = false, escaped = false;
    for (final c in body.codeUnits) {
      if (inText && c < 0x20) {
        out.write(escaped ? 'n' : ' ');
        escaped = false;
        continue;
      }
      out.writeCharCode(c);
      if (escaped) {
        escaped = false;
      } else if (inText && c == 0x5C) {
        escaped = true;
      } else if (c == 0x22) {
        inText = !inText;
      }
    }
    return jsonDecode(out.toString());
  }
}
