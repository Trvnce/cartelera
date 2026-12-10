// Lectura del texto de una entrada (formatos genéricos) y enlace con la cartelera.

import 'package:cartelera/data/model.dart';

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:cartelera/data/ticket_pass.dart';

import 'package:cartelera/data/ticket_ocr.dart';
import 'package:cartelera/data/ticket_reader.dart';
import 'package:flutter_test/flutter_test.dart';

Session _s(String title, DateTime start, String cinema, {String? room}) =>
    Session(
      source: 'test',
      cinema: cinema,
      title: title,
      start: start,
      room: room,
    );

void main() {
  final now = DateTime(2026, 12, 9, 16, 30);

  test('entrada con rótulos: fecha, hora, sala, fila y butacas', () {
    final r = parseTicketText('''
GOLEM MADRID
Película: Fatherland (VOSE)
Fecha de compra: 08/12/2026 21:14
Fecha: 09/12/2026   Hora: 19:00
Sala 2
Fila 7 Butaca 8
Fila 7 Butaca 9
Localizador: K7Q2-4418
''', now);
    expect(r.title, 'Fatherland (VOSE)');
    expect(r.date, DateTime(2026, 12, 9));
    expect((r.hour, r.minute), (19, 0));
    expect(r.room, 'Sala 2');
    expect(r.seats, 'Fila 7 · 8 y 9');
    expect(r.count, 2);
  });

  test('fecha escrita con el mes, sin año, y hora con «h»', () {
    final r = parseTicketText('''
Cines Embajadores
FALLEN ANGELS
Sábado 12 de diciembre · 22.30 h
SALA 1 · FILA 4 · BUTACAS 11, 12 y 13
3 entradas
Pedido realizado el 9 dic 2026 a las 10:02
''', now);
    expect(r.date, DateTime(2026, 12, 12));
    expect((r.hour, r.minute), (22, 30));
    expect(r.room, 'Sala 1');
    expect(r.seats, 'Fila 4 · 11, 12 y 13');
    expect(r.count, 3);
  });

  test('sin año, en enero: la fecha es del año que viene', () {
    final r = parseTicketText(
      'Sesión: 3 ene 20:15\nSala Azcona\nAsiento 5',
      now,
    );
    expect(r.date, DateTime(2027, 1, 3));
    expect(r.room, 'Sala Azcona');
    expect(r.seats, 'Butaca 5');
    expect(r.count, 1);
  });

  test('varias filas, forma corta y número de entradas sin butaca', () {
    expect(
      parseTicketText('F7 B8\nF7 B9\nF8 B1', now).seats,
      'Fila 7 · 8 y 9 / Fila 8 · 1',
    );
    final r = parseTicketText(
      'Entrada general\n2 entradas\n10/12/2026 18:00',
      now,
    );
    expect(r.seats, isNull);
    expect(r.count, 2);
  });

  test('texto sin nada reconocible', () {
    expect(parseTicketText('Gracias por su visita', now).isEmpty, isTrue);
  });

  group('enlace con la cartelera', () {
    final sessions = [
      _s(
        'Fatherland',
        DateTime(2026, 12, 9, 19),
        'Golem Madrid',
        room: 'Sala 2',
      ),
      _s('Fatherland', DateTime(2026, 12, 9, 21, 30), 'Golem Madrid'),
      _s('Fatherland', DateTime(2026, 12, 10, 16, 45), 'Cines Embajadores'),
      _s(
        'Cold War',
        DateTime(2026, 12, 9, 19),
        'Cine Estudio · Círculo de Bellas Artes',
      ),
      _s('Ordet', DateTime(2026, 12, 9, 19), 'Golem Madrid'),
    ];

    test('día, hora, cine y título: un solo pase', () {
      final r = parseTicketText(
        'GOLEM MADRID\nFATHERLAND\n09/12/2026 19:00\nSala 2 Fila 7 Butaca 8',
        now,
      );
      final m = matchTicket(r, sessions)!;
      expect(m.session, same(sessions[0]));
      expect(m.score, 14);
    });

    test('si hay varios posibles se ofrecen para elegir, el más probable primero', () {
      final r = parseTicketText('Golem Madrid\n09/12/2026 19:00', now);
      final c = ticketCandidates(r, sessions);
      // Los dos de Golem a esa hora (empatados) y después el del otro cine.
      expect(c.take(2).map((s) => s.title).toSet(), {'Fatherland', 'Ordet'});
      expect(c.length, 3);
      expect(readCinema(r, sessions.map((s) => s.cinema)), 'Golem Madrid');
      // Sin nada reconocible no se ofrece nada.
      expect(ticketCandidates(parseTicketText('Gracias por su compra', now), sessions), isEmpty);
    });

    test('reconoce la película por su título original de TMDB', () {
      final r = parseTicketText('Golem Madrid\nLa palabra\n09/12/2026 19:00', now);
      expect(matchTicket(r, sessions), isNull);
      final m = matchTicket(r, sessions, titles: (key) => key == sessions.last.filmKey ? ['La palabra'] : const []);
      expect(m?.session.title, 'Ordet');
    });

    test(
      'con el título cortado decide el cine… y si dos pases empatan no elige',
      () {
        // Mismo cine, día y hora para Fatherland y Ordet: sin título no se puede saber.
        expect(
          matchTicket(
            parseTicketText('Golem Madrid\n09/12/2026 19:00', now),
            sessions,
          ),
          isNull,
        );
        // Con el cine de Cold War sí hay uno solo.
        final m = matchTicket(
          parseTicketText(
            'Círculo de Bellas Artes - Cine Estudio\n9 dic 2026 19:00h',
            now,
          ),
          sessions,
        );
        expect(m?.session.title, 'Cold War');
      },
    );

    test('sin cine ni título no enlaza aunque coincidan día y hora', () {
      expect(
        matchTicket(parseTicketText('10/12/2026 16:45', now), sessions),
        isNull,
      );
    });

    test('desde la ficha basta el día y la hora, o que solo haya un pase', () {
      final film = sessions.where((s) => s.title == 'Fatherland').toList();
      final r = parseTicketText('Fecha 09/12/2026 Hora 21:30', now);
      expect(matchTicket(r, film, sameFilm: true)?.session, same(sessions[1]));
      expect(
        matchTicket(parseTicketText('sin datos', now), [
          sessions[3],
        ], sameFilm: true)?.session,
        same(sessions[3]),
      );
      expect(
        matchTicket(parseTicketText('sin datos', now), film, sameFilm: true),
        isNull,
      );
    });
  });

  test(
    'una entrada en imagen se lee con el lector de texto del móvil',
    () async {
      final old = TicketOcr.scan;
      addTearDown(() => TicketOcr.scan = old);
      String? seen;
      TicketOcr.scan = (path) async {
        seen = path;
        return ImageScan(
          lines: [
            for (final l in 'CINE DORÉ\nPelícula\nEl verdugo\nSala\n1\nFila\n4\nButaca\n12\nHora\n20:30'.split('\n')) ScanLine(l),
          ],
          codes: const [TicketCode('ABC123')],
        );
      };
      final read = await readTicketImage(
        Uint8List.fromList([1, 2, 3]),
        'captura.PNG',
        DateTime(2026, 12, 9),
      );
      expect(seen, endsWith('.png'));
      expect(read?.room, 'Sala 1');
      expect(read?.title, 'El verdugo');
      expect(read?.seats, 'Fila 4 · 12');
      expect(read?.hour, 20);
      expect(read?.codes.single.value, 'ABC123');

      TicketOcr.scan = (_) async => const ImageScan(lines: [ScanLine('  ')]);
      expect(
        await readTicketImage(Uint8List(3), 'foto.jpg', DateTime(2026, 12, 9)),
        isNull,
      );
    },
  );

  test('un pase de Wallet: código, campos y la fecha que declara', () {
    final json = jsonEncode({
      'organizationName': 'Cine Doré',
      'relevantDate': '2026-12-15T20:30:00+01:00',
      'barcodes': [
        {'format': 'PKBarcodeFormatPDF417', 'message': 'ABC-123', 'altText': 'Localizador ABC-123'},
      ],
      'eventTicket': {
        'primaryFields': [
          {'key': 'film', 'label': 'Película', 'value': 'Ordet'},
        ],
        'secondaryFields': [
          {'key': 'room', 'label': 'Sala', 'value': 1},
          {'key': 'seat', 'label': 'Fila', 'value': '7'},
          {'key': 'seat2', 'label': 'Butaca', 'value': '8'},
        ],
        'backFields': [
          {'key': 'terms', 'label': 'Condiciones', 'value': 'x' * 200},
        ],
      },
    });
    final zip = Archive()..addFile(ArchiveFile.bytes('pass.json', utf8.encode(json)));
    final bytes = Uint8List.fromList(ZipEncoder().encode(zip));
    final pass = readWalletPass(bytes)!;
    expect(pass.code, 'ABC-123');
    expect(pass.format, 'pdf417');
    expect(pass.altText, 'Localizador ABC-123');
    expect(pass.text, isNot(contains('Condiciones')));
    final expected = DateTime.parse('2026-12-15T20:30:00+01:00').toLocal();
    final read = readTicketPass(bytes, DateTime(2026, 12, 9))!;
    expect(read.title, 'Ordet');
    expect(read.room, 'Sala 1');
    expect(read.seats, 'Fila 7 · 8');
    expect(read.date, DateTime(expected.year, expected.month, expected.day));
    expect(read.hour, expected.hour);
    expect(matchTicket(read, [Session(source: 'x', cinema: 'Cine Doré', title: 'Ordet', start: expected)])?.score, 14);
    // Un archivo cualquiera no es un pase.
    expect(readWalletPass(Uint8List.fromList([1, 2, 3])), isNull);
  });

  test('un pase de Kinépolis: cine en el rótulo, un código para varias entradas', () {
    // Con la forma del pase de Kinépolis (Google Wallet), con datos cambiados.
    final json = jsonEncode({
      'organizationName': 'Kinepolis Group N.V.',
      'description': 'Ticket',
      'relevantDate': '2026-12-19T22:30+01:00',
      'barcodes': [
        {'format': 'PKBarcodeFormatPDF417', 'message': 'ABC1234', 'altText': 'ABC1234'},
        {'format': 'PKBarcodeFormatQR', 'message': 'ABC1234', 'altText': 'ABC1234'},
      ],
      'generic': {
        'headerFields': [
          {'key': 'BookingNumber', 'label': 'Reserva', 'value': 'ABC1234'},
        ],
        'primaryFields': [
          {'key': 'LocationMovie', 'label': 'Kinépolis Madrid Ciudad de la Imagen', 'value': 'VOSE Dune: Parte Tres'},
        ],
        'secondaryFields': [
          {'key': 'Date', 'label': 'Día de la sesión', 'value': '2026-12-19T22:30+01:00', 'dateStyle': 'PKDateStyleMedium', 'ignoresTimeZone': true},
          {'key': 'Time', 'label': 'Hora', 'value': '2026-12-19T22:30+01:00', 'timeStyle': 'PKDateStyleShort', 'ignoresTimeZone': true},
          {'key': 'Sale', 'label': 'Sala', 'value': '8'},
          {'key': 'NumberOfTickets', 'label': 'Entradas', 'value': 3.0},
          {'key': 'NumberOfTicketsRefunded', 'value': 0.0},
        ],
        'auxiliaryFields': [
          {'key': 'Seats', 'label': 'Fila/Butaca', 'value': '14/08, 14/09, 14/10'},
        ],
      },
    });
    final zip = Archive()..addFile(ArchiveFile.bytes('pass.json', utf8.encode(json)));
    final bytes = Uint8List.fromList(ZipEncoder().encode(zip));
    final read = readTicketPass(bytes, DateTime(2026, 12, 10))!;
    expect(read.title, 'Dune: Parte Tres');
    expect(read.cinema, 'Kinépolis Madrid Ciudad de la Imagen');
    // `ignoresTimeZone`: las 22:30 que pone, esté donde esté el móvil.
    expect(read.date, DateTime(2026, 12, 19));
    expect((read.hour, read.minute), (22, 30));
    expect(read.room, 'Sala 8');
    expect(read.count, 3);
    expect(read.seats, 'Fila 14 · 8, 9 y 10');
    // Trae PDF417 y QR: se pinta el primero, el que enseña el cine.
    expect(read.codes, [const TicketCode('ABC1234', 'pdf417')]);
    expect(read.codes.single.text, 'ABC1234');
    // Sin ese cine en la cartelera, se guarda con el nombre que trae el pase.
    expect(ticketCinema(read, ['Cine Doré']), 'Kinépolis Madrid Ciudad de la Imagen');
    expect(ticketCinema(read, ['Kinépolis Ciudad de la Imagen']), 'Kinépolis Ciudad de la Imagen');
    // Mismo día, hora y película en otro cine: no es su pase (antes se unía a mk2).
    final at = DateTime(2026, 12, 19, 22, 30);
    final other = Session(source: 'x', cinema: 'mk2 Palacio de Hielo', title: 'Dune: Parte Tres', start: at);
    expect(sameCinema(read, other), isFalse);
    expect(matchTicket(read, [other]), isNull);
    expect(matchTicket(read, [other], sameFilm: true), isNull);
    expect(ticketCandidates(read, [other]), isEmpty);
    final mine = Session(source: 'x', cinema: 'Kinépolis Ciudad de la Imagen', title: 'Dune: Parte Tres', start: at);
    expect(matchTicket(read, [other, mine])?.session, mine);
  });
}
