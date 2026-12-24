// Que un fallo suelto (una página, un pase mal escrito, la red) no deje sin cartelera.
import 'dart:io';
import 'dart:typed_data';

import 'package:cartelera/data/engine.dart';
import 'package:cartelera/data/model.dart';
import 'package:cartelera/data/net.dart';
import 'package:cartelera/data/safe_file.dart';
import 'package:cartelera/data/sources/source.dart';
import 'package:cartelera/data/text.dart';
import 'package:flutter_test/flutter_test.dart';

Session _s(String title, {String source = 'a', Duration from = const Duration(hours: 5), String? room}) =>
    Session(source: source, cinema: 'Cine $source', title: title, start: _base.add(from), room: room);

final _base = DateTime.now();

Source _src(String id, Future<List<Session>> Function() fetch) =>
    Source(id: id, name: id, url: 'https://$id', fetch: (_) => fetch());

SourceStatus _st(String id, {bool ok = true, int count = 1}) =>
    SourceStatus(id: id, name: id, url: 'https://$id', ok: ok, count: count, at: _base);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('una página que falla no tumba el cine: se conserva lo que ya se sabía, sin aviso', () async {
    final reader = PageReader();
    final out = <Session>[];
    for (var i = 0; i < 5; i++) {
      out.addAll(await reader.read(() async => i == 2 ? throw const HttpException('HTTP 500') : [_s('Película $i')]) ?? const []);
    }
    final prev = Snapshot(
      generatedAt: _base,
      sources: [_st('a')],
      sessions: [_s('Película 1', room: 'Sala 2'), _s('Película 2')],
    );
    final snap = await refreshAll(previous: prev, sources: [_src('a', () async => reader.finish(out, 'páginas'))], onProgress: (_) {});
    expect(snap.sources.single.ok, isTrue);
    expect(snap.sessions.map((s) => s.title), unorderedEquals(['Película 0', 'Película 1', 'Película 2', 'Película 3', 'Película 4']));
    // El que no se pudo confirmar va marcado; el que solo cambió de sala no se duplica.
    expect(snap.sessions.where((s) => s.stale).map((s) => s.title), ['Película 2']);
  });

  test('si falla la mitad, se avisa; si no se lee nada, es un fallo con su causa', () async {
    final half = PageReader();
    await half.read(() async => 1);
    await half.read<int>(() async => throw const FormatException('x'));
    expect(() => half.finish([_s('Alien')], 'días'), throwsA(isA<PartialRead>().having((e) => e.minor, 'minor', isFalse)));
    final none = PageReader();
    await none.read<int>(() async => throw const HttpException('HTTP 503'));
    expect(() => none.finish([], 'días'), throwsA(isA<HttpException>()));
  });

  test('con la web caída no se espera a todas las páginas', () async {
    final reader = PageReader();
    var asked = 0;
    for (var i = 0; i < 10; i++) {
      await reader.read<int>(() async {
        asked++;
        throw const HttpException('HTTP 500');
      });
    }
    expect(asked, 3);
  });

  test('un corte de red se reintenta', () async {
    var n = 0;
    final got = await PageReader().read(() async => n++ == 0 ? throw const SocketException('corte') : 'ok');
    expect(got, 'ok');
  });

  test('un elemento raro de una API se salta; si son casi todos, la web ha cambiado', () {
    final titles = <String>[];
    void read(Map<String, dynamic> m) => titles.add(m['t'] as String);
    eachItem<Map<String, dynamic>>([<String, dynamic>{'t': 'Alien'}, <String, dynamic>{'t': 3}, <String, dynamic>{'t': 'Ordet'}], read);
    expect(titles, ['Alien', 'Ordet']);
    expect(() => eachItem<Map<String, dynamic>>([<String, dynamic>{}, <String, dynamic>{}, <String, dynamic>{'t': 'Alien'}], read), throwsA(anything));
  });

  test('una fuente rota conserva sus pases futuros y no toca a las demás', () async {
    final prev = Snapshot(generatedAt: _base, sources: [_st('a'), _st('b')], sessions: [
      _s('Alien'),
      _s('Ya pasó', from: const Duration(hours: -2)),
      _s('Vieja', source: 'b'),
    ]);
    final snap = await refreshAll(
      previous: prev,
      sources: [_src('a', () async => throw const FormatException('cambió')), _src('b', () async => [_s('Nueva', source: 'b')])],
      onProgress: (_) {},
    );
    expect(snap.sources.map((s) => s.ok), [false, true]);
    expect(snap.sessions.map((s) => s.title), unorderedEquals(['Alien', 'Nueva']));
  });

  test('con tope de tiempo, una fuente lenta no se lleva a las demás', () async {
    final snap = await refreshAll(
      sources: [
        _src('a', () => Future.delayed(const Duration(seconds: 30), () => <Session>[])),
        _src('b', () async => [_s('Alien', source: 'b')]),
      ],
      onProgress: (_) {},
      budget: const Duration(milliseconds: 300),
      posterBudget: const Duration(milliseconds: 300),
    );
    expect(snap.sources.first.error, contains('demasiado'));
    expect(snap.sessions.single.title, 'Alien');
  });

  test('el año de una fecha sin año, a los dos lados de Nochevieja', () {
    expect(inferYear(1, 3, DateTime(2026, 12, 24)), 2027);
    expect(inferYear(12, 30, DateTime(2027, 1, 2)), 2026); // ya pasó: no es para dentro de un año
    expect(inferYear(12, 20, DateTime(2026, 11, 1)), 2026);
  });

  test('sumar días no se tuerce con el cambio de hora', () {
    expect(plusDays(DateTime(2027, 3, 27), 2), DateTime(2027, 3, 29));
    expect(plusDays(DateTime(2026, 10, 24, 0, 15), 1), DateTime(2026, 10, 25, 0, 15));
    expect(tryAt(DateTime(2026, 1, 1), 'Agotado'), isNull);
  });

  test('las webs en Windows-1252 conservan el euro y las comillas', () {
    expect(Net.decode(Uint8List.fromList([0x93, 0x41, 0xf1, 0x6f, 0x94, 0x20, 0x35, 0x80])), '“Año” 5€');
    expect(Net.decode(Uint8List.fromList('Año 5€'.codeUnits.map((c) => c > 255 ? 0x80 : c).toList())), 'Año 5€');
  });

  test('guardar dos veces a la vez deja el fichero entero, con lo último', () async {
    final dir = await Directory.systemTemp.createTemp('cartelera');
    final f = File('${dir.path}/x.json');
    await Future.wait([writeSafely(f, 'a' * 100000), writeSafely(f, 'b')]);
    expect(await f.readAsString(), 'b');
    expect(dir.listSync(), hasLength(1));
    await dir.delete(recursive: true);
  });

  test('un salto de línea suelto en un texto no deja sin leer el JSON entero', () {
    final j = decodeJson('{\n\t"a": "Centro Ouka Leele.\nAula \\"2\\"",\n "b": 3}') as Map;
    expect(j, {'a': 'Centro Ouka Leele. Aula "2"', 'b': 3});
    expect(() => decodeJson('<html>caído</html>'), throwsFormatException);
  });
}
