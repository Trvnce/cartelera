import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'package:path_provider/path_provider.dart';

import 'classify.dart';
import 'model.dart';
import 'net.dart';
import 'posters.dart';
import 'sources/academia.dart';
import 'sources/artistic.dart';
import 'sources/berlanga.dart';
import 'sources/callao.dart';
import 'sources/capitol.dart';
import 'sources/casamerica.dart';
import 'sources/cba.dart';
import 'sources/cineteca.dart';
import 'sources/ecartelera.dart';
import 'sources/embajadores.dart';
import 'sources/equis.dart';
import 'sources/filmoteca.dart';
import 'sources/golem.dart';
import 'sources/la_rambla.dart';
import 'sources/madrid_agenda.dart';
import 'sources/mk2_palacio.dart';
import 'sources/ocine.dart';
import 'sources/odeon.dart';
import 'sources/palacio_prensa.dart';
import 'sources/pce.dart';
import 'sources/pillalas.dart';
import 'sources/plaza_coslada.dart';
import 'sources/reina_sofia.dart';
import 'sources/renoir.dart';
import 'sources/reservaentradas.dart';
import 'sources/source.dart';
import 'sources/spazio.dart';
import 'sources/verdi.dart';
import 'sources/yelmo.dart';

/// Todas las fuentes, en el orden en que se enseñan.
final allSources = <Source>[
  filmoteca, cineteca, renoir, golem, embajadores, verdi, cba, academia,
  berlanga, equis, casamerica, pce, artistic, callao, mk2Palacio, capitol, palacioPrensa, condeDuque, zoco,
  reston, plazaCoslada, laRambla, spazio, reinaSofia, madridAgenda, ...odeonSources, ...ocineSources, ...yelmoSources,
  ...ecarteleraSources,
];

/// Lee todas las fuentes desde el móvil. Cada fuente va por su lado (en paralelo) y
/// [Net] espacia las peticiones a una misma web. Una fuente rota no tumba a las demás:
/// de ella se conserva lo último bueno de [previous], marcado como `stale`.
///
/// Con [budget], ninguna fuente espera más allá de ese tiempo desde el principio (la tarea en
/// segundo plano tiene un máximo que pone Android); [posterBudget] es el tope de los pósters.
Future<Snapshot> refreshAll({
  Snapshot? previous,
  required void Function(RefreshProgress p) onProgress,
  List<Source>? sources,
  Duration? budget,
  Duration posterBudget = const Duration(seconds: 100),
}) async {
  final list = sources ?? allSources;
  final net = await Net.create();
  final now = DateTime.now();
  final running = <String>{for (final s in list) s.name};
  final finished = <SourceStatus>[];
  final sessions = <Session>[];
  final clock = Stopwatch()..start();
  // Fuentes leídas bien pero con alguna página perdida: se conservan sus pases de antes.
  final incomplete = <String>{};

  Duration limitOf(Source src) {
    if (budget == null) return src.timeout;
    final left = budget - clock.elapsed;
    return left < src.timeout ? (left.isNegative ? Duration.zero : left) : src.timeout;
  }

  void report() => onProgress(RefreshProgress(
        total: list.length + 1, // +1: pósters
        done: finished.length,
        running: running.toList(),
        finished: List.of(finished),
      ));
  report();

  // Una lectura de una fuente. `transient`: el fallo es de red o de tiempo (no de la web),
  // y merece un segundo intento.
  final before = {for (final f in previous?.sources ?? const <SourceStatus>[]) f.id: f};
  Future<({List<Session> got, String? error, bool transient})> read(Source src) async {
    try {
      final got = cleanSessions(await src.fetch(net).timeout(limitOf(src))).map(classify).toList();
      if (got.isEmpty && !src.emptyIsOk) {
        return (got: got, error: 'La web respondió pero no se leyó ningún pase (¿ha cambiado?)', transient: false);
      }
      return (got: got, error: dropWarning(before[src.id], got.length), transient: false);
    } on PartialRead catch (e) {
      if (e.minor && e.sessions.isNotEmpty) {
        incomplete.add(src.id);
        final got = cleanSessions(e.sessions).map(classify).toList();
        return (got: got, error: dropWarning(before[src.id], got.length), transient: false);
      }
      return (got: cleanSessions(e.sessions).map(classify).toList(), error: e.message, transient: false);
    } catch (e) {
      return (got: <Session>[], error: _short(e), transient: _isTransient(e));
    }
  }

  void finish(Source src, ({List<Session> got, String? error, bool transient}) r) {
    sessions.addAll(r.got);
    running.remove(src.name);
    finished.removeWhere((f) => f.id == src.id);
    finished.add(SourceStatus(id: src.id, name: src.name, url: src.url, ok: r.error == null, count: r.got.length, error: r.error, at: now));
    report();
  }

  try {
    final retry = <Source>[];
    await Future.wait(list.map((src) async {
      final r = await read(src);
      if (r.transient) retry.add(src);
      finish(src, r);
    }));

    // Segundo intento para lo que falló por la red o por tiempo: pasa, sobre todo, si el
    // sistema ha dormido la app a mitad de lectura y, al despertar, todas las esperas
    // han vencido de golpe.
    if (retry.isNotEmpty && (budget == null || budget - clock.elapsed > const Duration(seconds: 40))) {
      await Future<void>.delayed(const Duration(seconds: 2));
      running.addAll(retry.map((s) => s.name));
      report();
      await Future.wait(retry.map((src) async => finish(src, await read(src))));
    }

    running.add('Pósters');
    report();
    try {
      final dir = await getApplicationSupportDirectory();
      await fillPosters(sessions, net, File('${dir.path}/posters.json'), budget: posterBudget)
          .timeout(posterBudget + const Duration(seconds: 30));
    } catch (_) {}
    running.remove('Pósters');
  } finally {
    net.close();
  }

  // De las fuentes que fallaron, avisaron o se quedaron a medias hoy, lo último que se supo
  // (solo pases futuros que no hayan vuelto a salir, aunque sea en otra sala).
  final failed = {...incomplete, for (final f in finished) if (!f.ok) f.id};
  if (previous != null && failed.isNotEmpty) {
    final have = {for (final s in sessions) s.slot};
    for (final s in previous.sessions) {
      if (failed.contains(s.source) && s.start.isAfter(now) && !have.contains(s.slot)) {
        s.stale = true;
        sessions.add(s);
      }
    }
  }

  sessions.sort((a, b) {
    final c = a.start.compareTo(b.start);
    return c != 0 ? c : a.cinema.compareTo(b.cinema);
  });
  final order = {for (var i = 0; i < list.length; i++) list[i].id: i};
  finished.sort((a, b) => (order[a.id] ?? 99).compareTo(order[b.id] ?? 99));
  return Snapshot(generatedAt: now, sources: finished, sessions: sessions);
}

/// Quita pases sin título y repetidos (misma sala, hora y título) de una lectura.
List<Session> cleanSessions(List<Session> got) {
  final seen = <String>{};
  return [for (final s in got) if (s.title.trim().isNotEmpty && seen.add(s.key)) s];
}

/// Aviso si una fuente trae muchos menos pases que la vez anterior (menos de un tercio,
/// cuando antes traía 10 o más): suele ser que la web ha cambiado o ha cargado a medias.
/// Como cuenta como aviso, se conservan también los pases que ya se conocían. La vez
/// siguiente se compara con esta lectura, así que el aviso no se arrastra para siempre.
String? dropWarning(SourceStatus? prev, int count) {
  if (prev == null || !prev.ok || prev.count < 10 || count * 3 >= prev.count) return null;
  return 'Solo $count pases (la última vez, ${prev.count}): puede que la web haya cambiado o cargado a medias';
}

bool _isTransient(Object e) {
  if (e is TimeoutException || e is SocketException || e is http.ClientException) return true;
  // La conexión segura se cortó a medias (red mala), salvo que el certificado sea el problema.
  if (e is HandshakeException) return !e.toString().contains('CERTIFICATE_VERIFY_FAILED');
  if (e is HttpException) {
    final code = int.tryParse(RegExp(r'^HTTP (\d{3})').firstMatch(e.message)?.group(1) ?? '');
    return code == null || code >= 500 || code == 429;
  }
  return false;
}

String _short(Object e) {
  final s = e.toString().replaceFirst(RegExp(r'^(Exception|HttpException|SocketException|HandshakeException|ClientException):\s*'), '');
  if (s.contains('CERTIFICATE_VERIFY_FAILED')) return 'Certificado de la web no válido para el móvil';
  if (e is TimeoutException) return 'La web ha tardado demasiado en contestar';
  if (e is HandshakeException || e is SocketException || s.contains('Failed host lookup')) return 'Sin conexión con la web';
  return s.length > 160 ? '${s.substring(0, 160)}…' : s;
}
