import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:html/dom.dart';

import 'model.dart';
import 'net.dart';
import 'safe_file.dart';
import 'sources/source.dart';

/// Completa el póster de los pases que no lo traen. La imagen de la web del propio cine
/// manda (es la de esa película, sin riesgo de emparejar mal):
/// 1. el cartel vertical de la ficha del cine (leída una vez y guardada en [cacheFile]);
/// 2. si no hay, el póster de otro cine con el mismo título (verticales primero);
/// 3. si tampoco, la imagen apaisada de la ficha del cine (un fotograma, un cartel ancho).
const _vertical = {'embajadores': 0, 'golem': 1, 'renoir': 2, 'ecartelera': 3, 'cineteca': 4, 'filmoteca': 5, 'equis': 6, 'pce': 7, 'callao': 8, 'mk2palacio': 9};
const _maxFetch = 160;

/// Versión del formato de la caché: al cambiar cómo se elige la imagen, se relee todo.
const _cacheVersion = '3';

Future<void> fillPosters(List<Session> sessions, Net net, File cacheFile,
    {Duration budget = const Duration(seconds: 100)}) async {
  Map<String, String?> cache = {};
  try {
    if (await cacheFile.exists()) {
      cache = (jsonDecode(await cacheFile.readAsString()) as Map<String, dynamic>).cast<String, String?>();
      if (cache['_v'] != _cacheVersion) cache = {};
    }
  } catch (_) {}
  cache['_v'] = _cacheVersion;

  // Fichas que hay que mirar (una por URL), en paralelo; Net ya espacia por web. Si se
  // agota el tiempo, se usa lo que haya llegado.
  final toFetch = <String>{};
  for (final s in sessions) {
    if (s.poster == null && s.infoUrl != null && !cache.containsKey(s.infoUrl)) toFetch.add(s.infoUrl!);
  }
  try {
    await Future.wait(toFetch.take(_maxFetch).map((url) async {
      try {
        cache[url] = pagePoster(parseHtml(await net.getText(url)), url)?.encode();
      } on HttpException catch (e) {
        // La ficha ya no existe: no se vuelve a pedir. Cualquier otro fallo (sin red, web
        // caída) no se apunta, para volver a intentarlo la próxima vez.
        if (e.message == 'HTTP 404' || e.message == 'HTTP 410') cache[url] = null;
      } catch (_) {}
    })).timeout(budget);
  } on TimeoutException catch (_) {}

  // 1. Cartel vertical de la ficha del propio cine.
  for (final s in sessions) {
    if (s.poster != null || s.infoUrl == null) continue;
    final img = PageImage.decode(cache[s.infoUrl]);
    if (img != null && img.portrait) s.poster = img.url;
  }

  // 2. El de otro cine con el mismo título.
  final byTitle = <String, (int, String)>{};
  for (final s in sessions) {
    if (s.poster == null) continue;
    final rank = _vertical[s.source.split(':').first] ?? 9; // ecartelera:<cine> → ecartelera
    final cur = byTitle[s.filmKey];
    if (cur == null || rank < cur.$1) byTitle[s.filmKey] = (rank, s.poster!);
  }
  for (final s in sessions) {
    if (s.poster != null) continue;
    final t = byTitle[s.filmKey];
    if (t != null) s.poster = t.$2;
  }

  // 3. La imagen apaisada de la ficha del cine (y, para los pases de la misma película
  // sin ficha, la de su vecina).
  final wide = <String, String>{};
  for (final s in sessions) {
    if (s.poster != null || s.infoUrl == null) continue;
    final img = PageImage.decode(cache[s.infoUrl]);
    if (img != null) {
      s.poster = img.url;
      wide.putIfAbsent(s.filmKey, () => img.url);
    }
  }
  for (final s in sessions) {
    s.poster ??= wide[s.filmKey];
  }
  try {
    await writeSafely(cacheFile, jsonEncode(cache));
  } catch (_) {}
}

/// La imagen elegida de una ficha, y si es vertical (un cartel).
class PageImage {
  const PageImage(this.url, {required this.portrait});
  final String url;
  final bool portrait;

  String encode() => '${portrait ? 'P' : 'L'}|$url';

  static PageImage? decode(String? s) {
    if (s == null) return null;
    if (!s.startsWith('P|') && !s.startsWith('L|')) return PageImage(s, portrait: false);
    return PageImage(s.substring(2), portrait: s.startsWith('P|'));
  }
}

final _junk = RegExp(r'logo|icon|avatar|sprite|\.svg($|\?)|\.gif($|\?)', caseSensitive: false);
final _posterName = RegExp(r'poster|cartel|afiche|affiche|[-_]pos[-_.]|teaser', caseSensitive: false);

/// El cartel de una ficha de cine: primero una imagen vertical del contenido (con su
/// ancho y alto en la etiqueta, también las de carga diferida), después una con nombre de
/// cartel, y si no, la og:image. Devuelve null si solo hay logos.
PageImage? pagePoster(Document doc, String pageUrl) {
  String? abs(String? u) {
    if (u == null || u.trim().isEmpty || u.startsWith('data:')) return null;
    try {
      return Uri.parse(pageUrl).resolve(u.trim()).toString();
    } catch (_) {
      return null;
    }
  }

  PageImage? named;
  for (final img in doc.querySelectorAll('img')) {
    final a = img.attributes;
    final src = abs(a['data-src'] ?? a['data-lazy-src'] ?? a['data-original'] ?? a['src']);
    if (src == null || _junk.hasMatch(src)) continue;
    final w = int.tryParse(a['width'] ?? ''), h = int.tryParse(a['height'] ?? '');
    if (w != null && h != null && w >= 150 && h > w * 1.2) return PageImage(src, portrait: true);
    if (named == null && _posterName.hasMatch(src) && (w == null || h == null || h > w)) {
      named = PageImage(src, portrait: true);
    }
  }
  if (named != null) return named;
  final og = abs(doc.querySelector('meta[property="og:image"]')?.attributes['content'] ??
      doc.querySelector('meta[name="twitter:image"]')?.attributes['content']);
  if (og == null || _junk.hasMatch(og)) return null;
  return PageImage(og, portrait: _posterName.hasMatch(og));
}
