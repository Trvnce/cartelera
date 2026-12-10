// Lectura de entradas con la forma de las reales (los datos están cambiados): una captura
// de pillalas.com (Cines Princesa) y un PDF de Teatros del Canal con dos entradas.

import 'dart:convert';
import 'dart:io';

import 'package:barcode_widget/barcode_widget.dart';
import 'package:cartelera/data/meta/meta_store.dart';
import 'package:cartelera/data/meta/tmdb.dart';
import 'package:cartelera/data/model.dart';
import 'package:cartelera/data/repository.dart';
import 'package:cartelera/data/sources/source.dart';
import 'package:cartelera/data/ticket_ocr.dart';
import 'package:cartelera/data/ticket_reader.dart';
import 'package:cartelera/data/tickets.dart';
import 'package:cartelera/ui/app_model.dart';
import 'package:cartelera/ui/theme.dart';
import 'package:cartelera/ui/tickets/ticket_edit_screen.dart';
import 'package:cartelera/ui/tickets/ticket_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// La captura, como la devuelve el lector del móvil: por bloques (la columna «FILA» entera
/// antes que «BUTACA») y con el sitio de cada línea.
const _capture = [
  ScanLine('SENTIDO Y SENSIBILIDAD V.O.S.', x: 296, y: 32, w: 632, h: 40),
  ScanLine('CINES PRINCESA', x: 296, y: 162, w: 332, h: 38),
  ScanLine('LUNES, 2 NOVIEMBRE 2026', x: 296, y: 232, w: 476, h: 36),
  ScanLine('SALA 07', x: 296, y: 316, w: 246, h: 54),
  ScanLine('16:00', x: 664, y: 316, w: 168, h: 54),
  ScanLine('SENTIDO', x: 100, y: 242, w: 92, h: 16),
  ScanLine('SENSIBILIDAD', x: 76, y: 270, w: 146, h: 16),
  ScanLine('LOCALIZADOR: 12ABCD (2 ENTRADA/S)', x: 62, y: 432, w: 860, h: 40),
  ScanLine('FILA', x: 112, y: 1000, w: 96, h: 36),
  ScanLine('6', x: 146, y: 1068, w: 26, h: 38),
  ScanLine('6', x: 146, y: 1140, w: 26, h: 38),
  ScanLine('BUTACA', x: 294, y: 1000, w: 176, h: 36),
  ScanLine('01', x: 354, y: 1068, w: 54, h: 38),
  ScanLine('03', x: 354, y: 1140, w: 54, h: 38),
  ScanLine('VUELVE AL CINE', x: 536, y: 1000, w: 354, h: 36),
  ScanLine('A1111B', x: 622, y: 1068, w: 180, h: 38),
  ScanLine('C2222D', x: 622, y: 1140, w: 182, h: 38),
  ScanLine('pillalas.com', x: 362, y: 1486, w: 340, h: 50),
];

/// El texto del PDF, ya colocado por filas (dos columnas: la entrada y las condiciones).
const _pdf = '''
CIBELES, EL RITUAL
Ballet Español de la Comunidad de Madrid
SALA ROJA
Fecha: 11/12/26\tHora:\t20:00 h
CIF: G00000000
El programa de mano estará disponible en nuestra
Localizador: AB1CD2EF3
página web desde 3 días antes del estreno.
Iniciada la representación no se permitirá el acceso a la Sala
https://www.teatroscanal.com/.
* Al comprar la entrada, compruebe que el espectáculo, fecha, horario,
situación y precio sean los correctos, ya que no se admitirán cambios ni
Sala Roja Patio filas 15-18
le rembolsará la primera compra, excepto los gastos de devolución 1€/loc.
PUERTA: 1\tintelectual del espectáculo, quedando prohibida cualquier filmación,
FILA:\t15 BUTACA: 8
Tarifa General\t* El organizador se reserva el derecho de admisión según la ley, de
PRECIO: 25,00€ (EXENTO DE IVA)\taquellas personas que manifiesten conductas perjudiciales
Referencia ticket: 1000000000000002
Sala Roja Patio filas 15-18\tcomida en las salas.
PUERTA: 1\tconsidere peligroso.
FILA:\t15 BUTACA: 6
Tarifa General
PRECIO: 25,00€ (EXENTO DE IVA)
Referencia ticket: 1000000000000001
TEATROS DEL CANAL
Cea Bermudez,1 (esquina Bravo Murillo) 28003 Madrid - T 91
308 99 99 - F 91 308 99 98
AUTOBUSES: 3, 12, 37, 149
''';

class _FakeRepo extends CarteleraRepository {
  @override
  bool get isStale => false;

  @override
  Future<void> load() async {
    snapshot = Snapshot(generatedAt: DateTime.now(), sources: const [], sessions: const []);
    notifyListeners();
  }

  @override
  Future<void> refresh({List<Source>? sources, bool partial = false}) async {}
}

/// TMDB de mentira: dos «Sentido y sensibilidad» (1995 y 2026) y nada para lo demás.
http.Client _tmdb(List<String> log) => MockClient((req) async {
  final q = req.url.queryParameters['query'] ?? '';
  log.add(q);
  final hits = normTitle(q).startsWith('sentido')
      ? [
          {'id': 4584, 'title': 'Sentido y sensibilidad', 'original_title': 'Sense and Sensibility', 'release_date': '1995-12-13', 'poster_path': '/a.jpg', 'vote_count': 3000},
          {'id': 999001, 'title': 'Sentido y sensibilidad', 'original_title': 'Sense and Sensibility', 'release_date': '2026-09-11', 'poster_path': '/b.jpg', 'vote_count': 80},
        ]
      : <Map<String, dynamic>>[];
  return http.Response.bytes(utf8.encode(jsonEncode({'results': hits})), 200, headers: {'content-type': 'application/json'});
});

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026, 12, 9, 18);

  test('captura de pillalas.com: tabla de butacas, sala, fecha larga y título sin rótulo', () {
    final text = layoutText(_capture);
    expect(text, contains('FILA\tBUTACA\tVUELVE AL CINE\n6\t01\tA1111B\n6\t03\tC2222D'));
    expect(text, contains('SALA 07\t16:00'));
    final r = parseTicketText(text, now, big: biggestLines(_capture));
    expect(r.date, DateTime(2026, 11, 2));
    expect((r.hour, r.minute), (16, 0));
    expect(r.room, 'Sala 7');
    expect(r.seats, 'Fila 6 · 1 y 3');
    expect(r.count, 2);
    expect(r.title, isNull);
    expect(r.titleGuesses.first, 'SENTIDO Y SENSIBILIDAD');
    expect(guessVenue(r.text), 'Cines Princesa');
  });

  test('PDF de Teatros del Canal: dos entradas, fecha con año corto y sala con nombre', () {
    final r = parseTicketText(_pdf, now, big: const ['CIBELES, EL RITUAL', 'Ballet Español de la Comunidad de Madrid', 'SALA ROJA']);
    expect(r.date, DateTime(2026, 12, 11));
    expect((r.hour, r.minute), (20, 0));
    expect(r.room, 'Sala Roja');
    expect(r.seats, 'Fila 15 · 6 y 8');
    expect(r.count, 2);
    expect(r.titleGuesses.first, 'CIBELES, EL RITUAL');
    expect(guessVenue(r.text), 'Teatros del Canal');
  });

  test('despistes al leer una imagen, precios y fechas sin año', () {
    var r = parseTicketText('Sesión: O9/12 2O:3O\nPrecio 6.50\nSALA FILA BUTACA\n3 7 12', now);
    expect(r.date, DateTime(2026, 12, 9));
    expect((r.hour, r.minute), (20, 30));
    expect(r.room, 'Sala 3');
    expect(r.seats, 'Fila 7 · 12');
    // Un precio no es una hora, y «09.12.2026» es una fecha, no las 9:12.
    r = parseTicketText('Total 9.20 €\n09.12.2026\n18:45:00', now);
    expect(r.date, DateTime(2026, 12, 9));
    expect((r.hour, r.minute), (18, 45));
    r = parseTicketText('12-DIC-2026 22.30 h\nFila/Butaca: 4/11', now);
    expect(r.date, DateTime(2026, 12, 12));
    expect((r.hour, r.minute), (22, 30));
    expect(r.seats, 'Fila 4 · 11');
    expect(stripVersion('Fatherland (VOSE)'), 'Fatherland');
    expect(stripVersion('SENTIDO Y SENSIBILIDAD V.O.S.'), 'SENTIDO Y SENSIBILIDAD');
    expect(stripVersion('Vos'), 'Vos');
  });

  test('las palabras sueltas de un PDF vuelven a ser frases, y los huecos, casillas', () {
    const words = [
      ScanLine('Fecha:', x: 10, y: 100, w: 40, h: 10),
      ScanLine('11/12/26', x: 53, y: 100, w: 50, h: 10),
      ScanLine('Hora:', x: 200, y: 100, w: 30, h: 10),
      ScanLine('EL', x: 70, y: 20, w: 30, h: 24),
      ScanLine('RITUAL', x: 106, y: 20, w: 80, h: 24),
      ScanLine('CIBELES,', x: 10, y: 20, w: 54, h: 24),
    ];
    expect(layoutText(words), 'CIBELES, EL RITUAL\nFecha: 11/12/26\tHora:');
    expect(biggestLines(words).first, 'CIBELES, EL RITUAL');
  });

  test('un código con datos raros no se vuelve a pintar', () {
    expect(const TicketCode('1000000000000002').drawable, isTrue);
    expect(const TicketCode('ñ\u0001').drawable, isFalse);
    final t = Ticket.fromJson(
      Ticket(id: 'a', filmKey: 'x', title: 'X', cinema: 'C', start: now, file: 'a.png', addedAt: now, codes: const [TicketCode('ABC', 'pdf417')], tmdbId: 7, poster: 'https://p/x.jpg', year: 1995).toJson(),
    );
    expect(t.codes, const [TicketCode('ABC', 'pdf417')]);
    expect((t.tmdbId, t.poster, t.year), (7, 'https://p/x.jpg', 1995));
    // Las guardadas antes no dicen nada de códigos: se buscarán al abrirlas.
    expect(Ticket.fromJson({...t.toJson()}..remove('codes')).codes, isNull);
  });

  testWidgets('sin enlazar: el título se empareja con TMDB, se guarda con cartel y enseña sus códigos', (tester) async {
    tester.view.physicalSize = const Size(392, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final dir = Directory.systemTemp.createTempSync('tickets');
    addTearDown(() => dir.deleteSync(recursive: true));
    // Los carteles piden una carpeta de caché al sistema: aquí, la temporal de la prueba.
    for (final channel in const ['plugins.flutter.io/path_provider', 'com.tekartik.sqflite']) {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        MethodChannel(channel),
        (call) async => call.method.startsWith('get') ? dir.path : null,
      );
    }
    final log = <String>[];
    final store = TicketStore(dir: () async => dir);
    final meta = MetaStore(apiKey: 'k', tmdb: (k) => TmdbClient(k, client: _tmdb(log)), dir: () async => dir, bridgeAvailable: () async => false);
    final model = AppModel(_FakeRepo(), meta: meta, tickets: store);
    await tester.runAsync(model.init);
    addTearDown(model.dispose);
    final text = layoutText(_capture);
    final read = parseTicketText(text, now, big: biggestLines(_capture)).withCodes(const [TicketCode('12ABCD'), TicketCode('34EFGH')]);

    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: TicketEditScreen(
        model: model,
        title: '',
        session: Session(source: 'entrada', cinema: guessVenue(text)!, title: '', start: DateTime(2026, 11, 2, 16)),
        bytes: _png,
        fileName: 'captura.png',
        read: read,
        image: true,
        manual: true,
      ),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    // De las dos películas con ese título, la del año de la entrada.
    expect(find.text('ENLAZADA CON TMDB'), findsOneWidget);
    expect(find.textContaining('2026 · SENSE AND SENSIBILITY'), findsOneWidget);
    expect(find.text('Cines Princesa'), findsOneWidget);
    expect(find.text('2 · QR'), findsOneWidget);
    expect(find.text('Sala 7'), findsOneWidget);
    expect(log.first, 'Sentido y Sensibilidad');

    // «Cambiar» enseña las dos; escribir otro título vuelve a buscar.
    await tester.tap(find.byKey(const ValueKey('ticket-film')));
    await tester.pumpAndSettle();
    expect(find.text('ES ESTA'), findsNWidgets(2));
    await tester.enterText(find.byKey(const ValueKey('ticket-title')), 'Cibeles');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.textContaining('NO APARECE EN TMDB'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('ticket-title')), 'Sentido y');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ticket-hit-4584')));
    await tester.pumpAndSettle();
    expect(find.text('ENLAZADA CON TMDB'), findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(find.text('GUARDAR ENTRADA'));
      for (var i = 0; i < 20 && store.all.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    // Tras guardar quedan varios pasos de disco antes de abrir la entrada: en un equipo
    // lento no basta un tiempo fijo, así que se espera a que aparezca.
    for (var i = 0; i < 60 && find.byType(TicketScreen).evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    final t = store.all.single;
    expect(t.title, 'Sentido y sensibilidad');
    expect((t.tmdbId, t.year), (4584, 1995));
    expect(t.poster, endsWith('/a.jpg'));
    expect(t.cinema, 'Cines Princesa');
    expect(t.codes!.length, 2);

    // La entrada: el código en grande, de uno en uno; el archivo original, en una fila.
    expect(find.byType(TicketScreen), findsOneWidget);
    expect(find.byType(BarcodeWidget), findsOneWidget);
    expect(find.text('ENTRADA 1 DE 2 · DESLIZA PARA VER LA SIGUIENTE'), findsOneWidget);
    expect(find.byKey(const ValueKey('ticket-poster')), findsOneWidget);
    await tester.drag(find.byKey(const ValueKey('ticket-codes')), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(find.text('ENTRADA 2 DE 2 · DESLIZA PARA VER LA SIGUIENTE'), findsOneWidget);
    expect(find.text('LA ENTRADA, TAL COMO LLEGÓ'), findsNothing);
    expect(find.text('Ver documento original'), findsOneWidget);
    // El original no se amplía dentro de la lista: se abre a pantalla completa, con zoom.
    await tester.ensureVisible(find.byKey(const ValueKey('ticket-original')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ticket-original')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ticket-zoom')), findsOneWidget);
    await tester.tap(find.text('CERRAR'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ticket-zoom')), findsNothing);
    // Deja acabar los temporizadores de la caché de carteles.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  });
}
