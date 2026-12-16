// Entradas guardadas: el almacén en disco y las pantallas que las enseñan.

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:barcode_widget/barcode_widget.dart';
import 'package:cartelera/data/model.dart';
import 'package:cartelera/data/repository.dart';
import 'package:cartelera/data/sources/source.dart';
import 'package:cartelera/data/ticket_calendar.dart';
import 'package:cartelera/data/ticket_reader.dart';
import 'package:cartelera/data/ticket_reminder.dart';
import 'package:cartelera/data/tickets.dart';
import 'package:cartelera/ui/app_model.dart';
import 'package:cartelera/ui/screens/catalog_view.dart';
import 'package:cartelera/ui/screens/film_screen.dart';
import 'package:cartelera/ui/theme.dart';
import 'package:cartelera/ui/tickets/ticket_choose_screen.dart';
import 'package:cartelera/ui/tickets/ticket_edit_screen.dart';
import 'package:cartelera/ui/tickets/pdf417.dart';
import 'package:cartelera/ui/tickets/ticket_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// PNG de 1 × 1.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

class _FakeRepo extends CarteleraRepository {
  _FakeRepo(this._sessions);
  final List<Session> _sessions;

  @override
  bool get isStale => false;

  @override
  Future<void> load() async {
    snapshot = Snapshot(
      generatedAt: DateTime.now(),
      sources: const [],
      sessions: _sessions,
    );
    notifyListeners();
  }

  @override
  Future<void> refresh({List<Source>? sources, bool partial = false}) async {}
}

Session _s(
  String title,
  Duration from, {
  String cinema = 'Golem Madrid',
  String? room,
}) => Session(
  source: 'test',
  cinema: cinema,
  title: title,
  room: room,
  version: 'VOSE',
  start: DateTime.now().add(from),
);

/// Borra la carpeta de la prueba. La pantalla de la entrada lee su archivo de verdad, y esa
/// lectura solo avanza dejando pasar tiempo real ([WidgetTester.runAsync]) y pintando; hasta
/// que termina, Windows no deja borrar un archivo abierto.
Future<void> _deleteWhenFree(WidgetTester tester, Directory dir) async {
  await tester.pumpWidget(const SizedBox());
  for (var i = 0; ; i++) {
    try {
      dir.deleteSync(recursive: true);
      return;
    } on FileSystemException {
      if (i == 100) rethrow;
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('guarda la entrada con su archivo, la recupera al volver a abrir y la borra sin residuos', () async {
    final dir = Directory.systemTemp.createTempSync('tickets');
    addTearDown(() => dir.deleteSync(recursive: true));
    final session = _s('Fatherland', const Duration(hours: 3), room: 'Sala 2');
    final store = TicketStore(dir: () async => dir);
    await store.load();
    expect(store.isEmpty, isTrue);

    final t = await store.add(
      session: session,
      title: 'Fatherland',
      bytes: _png,
      fileName: 'Captura.PNG',
      seats: ' Fila 7 · 8 y 9 ',
      count: 2,
    );
    expect(t.file, endsWith('.png'));
    expect(t.seats, 'Fila 7 · 8 y 9');
    expect(store.fileOf(t)!.readAsBytesSync(), _png);
    expect(store.forSession(session)?.id, t.id);
    expect(
      store.forSession(_s('Fatherland', const Duration(hours: 5))),
      isNull,
    );

    // Otra instancia (la app al reabrirse) lee lo mismo del disco.
    final again = TicketStore(dir: () async => dir);
    await again.load();
    expect(again.all.single.title, 'Fatherland');
    expect(again.all.single.count, 2);
    expect(again.all.single.matches(session), isTrue);

    // Una segunda entrada para el mismo pase sustituye a la primera y borra su archivo.
    final t2 = await again.add(
      session: session,
      title: 'Fatherland',
      bytes: _png,
      fileName: 'entradas.pdf',
      now: DateTime.now().add(const Duration(seconds: 1)),
    );
    expect(again.all.single.id, t2.id);
    expect(t2.isPdf, isTrue);
    expect(File('${dir.path}/${t.file}').existsSync(), isFalse);

    await again.remove(t2.id);
    expect(again.isEmpty, isTrue);
    expect(dir.listSync().map((e) => e.uri.pathSegments.last), [
      'tickets.json',
    ]);
  });

  test('avisos: solo las entradas con aviso cuyo pase no ha terminado', () {
    final now = DateTime(2026, 12, 9, 18);
    Ticket t(String id, DateTime start, {bool remind = true, String cinema = 'Cine Doré'}) => Ticket(
      id: id,
      filmKey: 'ordet',
      title: 'Ordet',
      cinema: cinema,
      start: start,
      room: 'Sala 1',
      seats: 'Fila 7 · 8 y 9',
      file: '$id.pdf',
      addedAt: now,
      remind: remind,
    );
    final soon = t('a', DateTime(2026, 12, 9, 20, 5));
    final p = TicketReminders.payload(
      [
        soon.copyWith(runtime: 126),
        t('b', DateTime(2026, 12, 10, 20), remind: false),
        t('c', DateTime(2026, 12, 9, 12)),
        t('d', DateTime(2026, 12, 9, 17, 30), cinema: ''),
      ],
      now,
    );
    expect(p.map((e) => e['id']), ['a', 'd']);
    expect(p.first['time'], '20:05');
    expect(p.first['place'], 'Cine Doré · Sala 1');
    // Acaba cuando acaba la película.
    expect(p.first['end'], soon.start.add(const Duration(minutes: 126)).millisecondsSinceEpoch);
    // Sin duración: hora y media; sin cine, solo la sala.
    expect(p.last['end'], DateTime(2026, 12, 9, 19).millisecondsSinceEpoch);
    expect(p.last['place'], 'Sala 1');
    // El aviso se guarda con la entrada.
    expect(Ticket.fromJson(t('b', now, remind: false).toJson()).remind, isFalse);
  });

  test('el evento del calendario: película, cine, duración del pase y la sala en la nota', () {
    final now = DateTime(2026, 12, 9, 18);
    Ticket t(String filmKey, {String? room, String? seats, int count = 1}) => Ticket(
      id: filmKey,
      filmKey: filmKey,
      title: 'Ordet',
      cinema: 'Cine Doré',
      start: DateTime(2026, 12, 9, 20, 5),
      room: room,
      seats: seats,
      count: count,
      file: '$filmKey.pdf',
      addedAt: now,
    );
    final sessions = [
      Session(source: 'x', cinema: 'Cine Doré', title: 'Ordet', start: DateTime(2026, 12, 9, 20, 5), durationMin: 126),
    ];
    final linked = TicketCalendar.event(t(sessions.first.filmKey, room: 'Sala 1', seats: 'Fila 7 · 8 y 9', count: 2), sessions);
    expect(linked['title'], 'Ordet');
    expect(linked['location'], 'Cine Doré');
    expect(linked['start'], DateTime(2026, 12, 9, 20, 5).millisecondsSinceEpoch);
    expect(linked['end'], DateTime(2026, 12, 9, 22, 11).millisecondsSinceEpoch);
    expect(linked['notes'], 'Sala 1 · Fila 7 · 8 y 9 · 2 entradas\nEntrada guardada en Cartelera');
    // Sin pase en la cartelera: dos horas.
    final loose = TicketCalendar.event(t('otra'), sessions);
    expect(loose['end'], DateTime(2026, 12, 9, 22, 5).millisecondsSinceEpoch);
    expect(loose['notes'], 'Entrada guardada en Cartelera');
  });

  test('una entrada pasa a «pasadas» cuando acaba la película', () {
    final now = DateTime(2026, 12, 9, 20);
    Ticket at(DateTime start, [int? runtime]) => Ticket(
      id: 'x',
      filmKey: 'a',
      title: 'A',
      cinema: 'C',
      start: start,
      file: 'x.pdf',
      addedAt: now,
      runtime: runtime,
    );
    // Sin duración: hora y media desde la hora de la entrada.
    expect(at(DateTime(2026, 12, 9, 18, 31)).isPast(now), isFalse);
    expect(at(DateTime(2026, 12, 9, 18, 30)).isPast(now), isTrue);
    // Con la duración de la película, justo hasta que acaba.
    expect(at(DateTime(2026, 12, 9, 18), 121).isPast(now), isFalse);
    expect(at(DateTime(2026, 12, 9, 18), 120).isPast(now), isTrue);
    // La duración se guarda con la entrada.
    expect(Ticket.fromJson(at(now, 95).toJson()).runtime, 95);
  });

  test('la entrada guarda la duración de la película', () async {
    final dir = await Directory.systemTemp.createTemp('tickets');
    addTearDown(() => dir.delete(recursive: true));
    final store = TicketStore(dir: () async => dir);
    final s = Session(source: 'x', cinema: 'Cine Doré', title: 'Ordet', start: DateTime(2026, 12, 9, 20), durationMin: 126);
    final t = await store.add(session: s, title: 'Ordet', bytes: [1], fileName: 'a.pdf');
    expect(t.runtime, 126);
    await store.setRuntimes({t.id: 140});
    expect(store.byId(t.id)!.runtime, 140);
    // Un dato absurdo no se apunta.
    await store.setRuntimes({t.id: 5000});
    expect(store.byId(t.id)!.runtime, 140);
    final again = TicketStore(dir: () async => dir);
    await again.load();
    expect(again.byId(t.id)!.runtime, 140);
  });

  for (final (name, size, scale) in [
    ('móvil', const Size(392, 850), 1.0),
    ('móvil estrecho con letra grande', const Size(340, 700), 1.3),
  ]) {
    testWidgets('entradas en Favoritas, en la ficha y hoja de añadir ($name)', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final dir = Directory.systemTemp.createTempSync('tickets');
      final mine = _s(
        'Una película con un título larguísimo de verdad',
        const Duration(hours: 3),
        room: 'Sala 2',
      );
      final sessions = [
        mine,
        _s(
          'Una película con un título larguísimo de verdad',
          const Duration(hours: 6),
        ),
        _s(
          'Una película con un título larguísimo de verdad',
          const Duration(days: 1),
          cinema: 'Cine Estudio · Círculo de Bellas Artes',
        ),
        _s('Ordet', const Duration(hours: 4)),
      ];
      final store = TicketStore(dir: () async => dir);
      final model = AppModel(_FakeRepo(sessions), tickets: store);
      await tester.runAsync(() async {
        await model.init();
        await store.add(
          session: mine,
          title: mine.title,
          bytes: _png,
          fileName: 'captura.png',
          room: 'Sala 2',
          seats: 'Fila 7 · butacas 8 y 9',
          count: 2,
        );
      });
      addTearDown(model.dispose);
      Widget app(Widget home) => MaterialApp(
        key: UniqueKey(),
        theme: buildTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: home,
      );

      // Favoritas: la sección aparece con la entrada y abre su pantalla.
      await tester.pumpWidget(
        app(
          Scaffold(
            body: FavoritesView(
              model: model,
              onOpenFilm: (_) {},
              bottomPadding: 0,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('MIS ENTRADAS · 1'), findsOneWidget);
      expect(find.text('+ AÑADIR'), findsOneWidget);
      expect(find.textContaining('2 ENTRADAS'), findsOneWidget);
      await tester.tap(find.byType(TicketRow));
      await tester.pumpAndSettle();
      expect(find.text('MI ENTRADA'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Borrar entrada'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Borrar entrada'), findsOneWidget);
      expect(find.text('Ver la película en la cartelera'), findsOneWidget);

      // Ficha: el pase lleva su marca, el + abre la hoja y el pase con entrada la enseña.
      await tester.pumpWidget(
        app(
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Navigator.of(
                    context,
                  ).push(FilmScreen.route(model: model, filmKey: mine.filmKey)),
                  child: const Text('abrir'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.text('TIENES ENTRADA'), findsOneWidget);
      expect(find.text('ELEGIR ARCHIVO').hitTestable(), findsNothing);
      await tester.tap(find.byKey(const ValueKey('ticket-add')));
      await tester.pumpAndSettle();
      expect(find.text('ELEGIR ARCHIVO').hitTestable(), findsOneWidget);
      expect(find.text('CON ENTRADA'), findsOneWidget);
      // El asa la cierra.
      await tester.tap(find.byKey(const ValueKey('ticket-handle')));
      await tester.pumpAndSettle();
      expect(find.text('ELEGIR ARCHIVO').hitTestable(), findsNothing);
      // Arrastrar el asa hacia arriba la abre.
      await tester.drag(
        find.byKey(const ValueKey('ticket-handle')),
        const Offset(0, -220),
      );
      await tester.pumpAndSettle();
      expect(find.text('ELEGIR ARCHIVO').hitTestable(), findsOneWidget);

      // Revisar: lo leído del PDF llega ya escrito y marcado.
      await tester.pumpWidget(app(TicketEditScreen(
        model: model,
        title: mine.title,
        session: mine,
        bytes: _png,
        fileName: 'entradas.pdf',
        read: parseTicketText('Sala 3\nFila 7 Butaca 8\nFila 7 Butaca 10', DateTime.now()),
        found: true,
      )));
      await tester.pumpAndSettle();
      expect(find.text('PASE ENCONTRADO EN LA CARTELERA'), findsOneWidget);
      expect(find.text('Sala 3'), findsOneWidget);
      expect(find.text('Fila 7 · 8 y 10'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('LEÍDO'), findsNWidgets(3));

      // Un pase de Wallet se enseña pintando su código.
      final zip = Archive()
        ..addFile(ArchiveFile.bytes(
          'pass.json',
          utf8.encode(jsonEncode({
            'barcode': {'format': 'PKBarcodeFormatQR', 'message': 'LOCALIZADOR-1', 'altText': 'LOC 1'},
          })),
        ));
      late Ticket pass;
      await tester.runAsync(() async {
        pass = await store.add(
          session: sessions.last,
          title: 'Ordet',
          bytes: ZipEncoder().encode(zip),
          fileName: 'entrada.pkpass',
        );
      });
      await tester.pumpWidget(app(TicketScreen(model: model, ticketId: pass.id)));
      await tester.pumpAndSettle();
      expect(find.byType(BarcodeWidget), findsOneWidget);
      expect(find.textContaining('LOC 1'), findsOneWidget);
      await tester.runAsync(() => store.remove(pass.id));

      // ¿Cuál es tu película?: varios pases posibles y, al final, guardar sin enlazar.
      TicketChoice? choice;
      await tester.pumpWidget(app(Builder(
        builder: (context) => Center(
          child: TextButton(
            onPressed: () async => choice = await Navigator.of(context).push(
              MaterialPageRoute<TicketChoice>(
                builder: (_) => TicketChooseScreen(
                  candidates: sessions,
                  now: model.now,
                  readLine: 'MAR 15 DIC · 20:30',
                ),
              ),
            ),
            child: const Text('abrir'),
          ),
        ),
      )));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.text('¿CUÁL ES TU PELÍCULA?'), findsOneWidget);
      expect(find.text('ORDET'), findsOneWidget);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('choose-unlinked')), 200);
      await tester.tap(find.byKey(const ValueKey('choose-unlinked')));
      await tester.pumpAndSettle();
      expect(choice, isNotNull);
      expect(choice!.session, isNull);

      // Sin enlazar: película, cine, día y hora a mano; no se guarda sin título.
      await tester.pumpWidget(app(TicketEditScreen(
        model: model,
        title: '',
        session: Session(source: 'entrada', cinema: 'Cine Doré', title: '', start: DateTime(2027, 1, 15, 20, 30)),
        bytes: _png,
        fileName: 'foto.jpg',
        manual: true,
      )));
      await tester.pumpAndSettle();
      expect(find.text('SIN ENLAZAR CON LA CARTELERA'), findsOneWidget);
      expect(find.text('20:30'), findsOneWidget);
      await tester.tap(find.text('GUARDAR ENTRADA'));
      await tester.pump();
      expect(find.text('Escribe el título de la película'), findsOneWidget);
      expect(store.all.length, 1);
      await tester.tap(find.byKey(const ValueKey('ticket-time')));
      await tester.pumpAndSettle();
      expect(find.byType(TimePickerDialog), findsOneWidget);
      await _deleteWhenFree(tester, dir);
    });
  }

  testWidgets('deslizar una entrada la borra, «Deshacer» la devuelve y el QR sale en miniatura', (tester) async {
    tester.view.physicalSize = const Size(392, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final dir = Directory.systemTemp.createTempSync('tickets');
    addTearDown(() => dir.deleteSync(recursive: true));
    final mine = _s('Ordet', const Duration(hours: 3));
    final store = TicketStore(dir: () async => dir);
    final model = AppModel(_FakeRepo([mine]), tickets: store);
    late Ticket t;
    await tester.runAsync(() async {
      await model.init();
      t = await store.add(
        session: mine,
        title: mine.title,
        bytes: _png,
        fileName: 'captura.png',
        codes: const [TicketCode('ABC123456', 'qr')],
      );
    });
    addTearDown(model.dispose);
    final file = File('${dir.path}/${t.file}');
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: ListenableBuilder(
            listenable: model,
            builder: (_, _) => FavoritesView(model: model, onOpenFilm: (_) {}, bottomPadding: 0),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Sin flecha: a la derecha, la miniatura del código.
    expect(find.descendant(of: find.byType(TicketRow), matching: find.byType(BarcodeWidget)), findsOneWidget);
    expect(find.descendant(of: find.byType(TicketRow), matching: find.text('→')), findsNothing);

    Future<void> io() async {
      // Cada paso de disco necesita una vuelta real y otra del reloj de la prueba.
      for (var k = 0; k < 30; k++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }
    }

    // Se desliza a la izquierda: se va, y el archivo sigue mientras se puede deshacer.
    await tester.drag(find.byType(TicketRow), const Offset(-380, 0));
    await tester.pumpAndSettle();
    await io();
    expect(store.all, isEmpty);
    expect(find.byType(TicketRow), findsNothing);
    expect(file.existsSync(), isTrue);
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    await io();
    expect(store.all.single.id, t.id);
    expect(find.byType(TicketRow), findsOneWidget);

    // A la derecha también; sin deshacer, el archivo se borra al irse el aviso.
    await tester.drag(find.byType(TicketRow), const Offset(380, 0));
    await tester.pumpAndSettle();
    await io();
    expect(store.all, isEmpty);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await io();
    expect(file.existsSync(), isFalse);
  });

  testWidgets('un pase de Wallet guardado antes recupera su código: miniatura y un código para varias entradas', (tester) async {
    tester.view.physicalSize = const Size(392, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final dir = Directory.systemTemp.createTempSync('tickets');
    addTearDown(() => dir.deleteSync(recursive: true));
    final mine = _s('Dune: Parte Tres', const Duration(hours: 3));
    final zip = Archive()
      ..addFile(ArchiveFile.bytes(
        'pass.json',
        utf8.encode(jsonEncode({
          'barcodes': [
            {'format': 'PKBarcodeFormatPDF417', 'message': 'ABC1234', 'altText': 'ABC1234'},
          ],
        })),
      ));
    // Guardada como lo hacía la versión anterior: sin el código copiado.
    await tester.runAsync(() async {
      await TicketStore(dir: () async => dir).add(
        session: mine,
        title: mine.title,
        bytes: ZipEncoder().encode(zip),
        fileName: 'entrada.pkpass',
        count: 8,
        codes: const [],
      );
    });
    final store = TicketStore(dir: () async => dir);
    final model = AppModel(_FakeRepo([mine]), tickets: store);
    await tester.runAsync(model.init);
    addTearDown(model.dispose);
    expect(store.all.single.codes, [const TicketCode('ABC1234', 'pdf417')]);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: ListenableBuilder(
            listenable: model,
            builder: (_, _) => FavoritesView(model: model, onOpenFilm: (_) {}, bottomPadding: 0),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(TicketRow), matching: find.byType(BarcodeWidget)), findsOneWidget);

    await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: TicketScreen(model: model, ticketId: store.all.single.id)));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ticket-codes')), findsOneWidget);
    expect(find.text('UN CÓDIGO PARA LAS 8 ENTRADAS · ABC1234'), findsOneWidget);
  });

  test('el PDF417 sale siempre con 3, 6, 9… filas (con otras, el paquete lo hace mal)', () {
    for (var n = 1; n <= 200; n += 7) {
      final data = utf8.encode('ABC1234;' * n).sublist(0, n + 4);
      final barcode = barcodeOf('pdf417');
      expect(barcode, isA<SafePdf417>());
      final rows = barcode.makeBytes(data, width: 1000, height: 1000).whereType<BarcodeBar>().map((e) => e.top.toStringAsFixed(2)).toSet().length;
      expect(rows % 3, 0, reason: '$n caracteres: $rows filas');
    }
  });
}
