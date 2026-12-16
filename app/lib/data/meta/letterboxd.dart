import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

/// Letterboxd leído de su web pública, como un navegador: despacio (una petición cada
/// [gap]) y solo lo necesario. Sin cuenta ni contraseña: la watchlist y las vistas de un
/// perfil público se ven sin iniciar sesión.
class LetterboxdWeb {
  LetterboxdWeb({http.Client? client}) : _http = client ?? http.Client();

  final http.Client _http;
  static const gap = Duration(milliseconds: 700);
  static const _ua =
      'Mozilla/5.0 (Linux; Android 15) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36';

  Future<void> _queue = Future<void>.value();

  void close() => _http.close();

  /// GET espaciado; devuelve el código y el cuerpo.
  Future<(int, String, Uri)> _get(String url) {
    final done = Completer<(int, String, Uri)>();
    final prev = _queue;
    _queue = done.future.then((_) => Future<void>.delayed(gap), onError: (_) => Future<void>.delayed(gap));
    prev.whenComplete(() async {
      try {
        final req = http.Request('GET', Uri.parse(url))
          ..followRedirects = true
          ..headers.addAll({'User-Agent': _ua, 'Accept': 'text/html', 'Accept-Language': 'es-ES,es;q=0.9,en;q=0.8'});
        final r = await _http.send(req).timeout(const Duration(seconds: 25));
        final body = await r.stream.bytesToString();
        done.complete((r.statusCode, body, r.request?.url ?? Uri.parse(url)));
      } catch (e, st) {
        done.completeError(e, st);
      }
    });
    return done.future;
  }

  /// Slug y nota media (0–5) a partir del id de TMDB: `letterboxd.com/tmdb/{id}/` redirige a
  /// la ficha. `null` si Letterboxd no la tiene.
  Future<({String slug, double? rating})?> film(int tmdbId) async {
    final (code, body, _) = await _get('https://letterboxd.com/tmdb/$tmdbId/');
    if (code == 404) return null;
    if (code != 200) throw LetterboxdException(code);
    final url = RegExp(r'<meta property="og:url" content="https://letterboxd\.com/film/([^/"]+)/').firstMatch(body);
    if (url == null) {
      // «TMDB Import Result»: no la tienen. Cualquier otra página (una comprobación
      // anti-robots, un aviso) no dice nada: se reintenta más tarde en vez de dar la
      // película por inexistente durante una semana.
      if (body.contains('TMDB Import Result')) return null;
      throw LetterboxdException(code);
    }
    final data2 = RegExp(r'<meta name="twitter:data2" content="([\d.]+) out of 5"').firstMatch(body);
    return (slug: url.group(1)!, rating: data2 == null ? null : double.tryParse(data2.group(1)!));
  }

  /// Todos los slugs de una lista paginada del perfil (`watchlist` o `films`), hasta
  /// [maxPages] páginas.
  Future<Set<String>> _paged(String user, String list, {int maxPages = 40}) async {
    final out = <String>{};
    for (var page = 1; page <= maxPages; page++) {
      final url = page == 1 ? 'https://letterboxd.com/$user/$list/' : 'https://letterboxd.com/$user/$list/page/$page/';
      final (code, body, _) = await _get(url);
      if (code == 404) {
        if (page == 1) throw LetterboxdException(404);
        break;
      }
      if (code != 200) throw LetterboxdException(code);
      final slugs = {
        for (final m in RegExp(r'data-(?:item|film)-slug="([^"]+)"').allMatches(body)) m.group(1)!,
      };
      if (slugs.isEmpty) break;
      out.addAll(slugs);
      if (!body.contains('class="next"')) break;
    }
    return out;
  }

  Future<Set<String>> watchlist(String user) => _paged(user, 'watchlist', maxPages: 80);

  /// Las películas que el usuario ha marcado como vistas.
  Future<Set<String>> watched(String user) => _paged(user, 'films', maxPages: 60);
}

class LetterboxdException implements Exception {
  LetterboxdException(this.status);
  final int status;

  String get message => switch (status) {
        404 => 'No existe ese usuario de Letterboxd',
        403 || 429 => 'Letterboxd no deja leer ahora mismo; se reintentará más tarde',
        _ => 'Letterboxd respondió con un error ($status)',
      };

  @override
  String toString() => message;
}

/// La app de Letterboxd del móvil, si está la versión parcheada con el «puente»: da la
/// watchlist y las vistas de la cuenta con sesión iniciada, con ids de TMDB, sin pasar por
/// la web. Sin ella (o en iOS) todo sigue por [LetterboxdWeb].
class LetterboxdBridge {
  static const _channel = MethodChannel('cartelera/letterboxd');
  static bool get supported => !kIsWeb && Platform.isAndroid;

  static Future<Map<String, dynamic>?> _call(String method, {String? arg, Map<String, String>? extras}) async {
    if (!supported) return null;
    try {
      final r = await _channel.invokeMapMethod<String, dynamic>('call', {
        'method': method,
        'arg': arg,
        'extras': extras,
      }).timeout(const Duration(seconds: 40));
      if (r == null || r['ok'] != true) return null;
      final json = r['json'] as String?;
      return json == null ? const {} : jsonDecode(json) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  /// Hay app parcheada, deja llamar a Cartelera y tiene sesión iniciada.
  static Future<bool> available() async {
    final p = await _call('ping');
    return p != null && p['signedIn'] == true;
  }

  /// Nombre de usuario de la cuenta con sesión.
  static Future<String?> username() async {
    final me = await _call('me');
    return (me?['username'] as String?) ?? (me?['displayName'] as String?);
  }

  /// Ids de TMDB de una lista paginada del puente (`watchlist` o `watched`).
  static Future<Set<int>?> _ids(String method, {int maxPages = 60}) async {
    final out = <int>{};
    String? cursor;
    for (var i = 0; i < maxPages; i++) {
      final page = await _call(method, arg: cursor ?? '');
      if (page == null) return i == 0 ? null : out;
      for (final it in (page['items'] as List? ?? const []).cast<Map<String, dynamic>>()) {
        final t = int.tryParse('${it['tmdb'] ?? ''}');
        if (t != null) out.add(t);
      }
      cursor = page['next'] as String?;
      if (cursor == null || cursor.isEmpty) break;
    }
    return out;
  }

  static Future<Set<int>?> watchlist() => _ids('watchlist');
  static Future<Set<int>?> watched() => _ids('watched');
}
