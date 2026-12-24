// Lo que pasa bajo el dedo: el pase elegido no cambia solo, los pases sin confirmar se
// dicen, «Deshacer» deja todo como estaba y con la lista vacía se puede actualizar.

import 'package:cartelera/data/model.dart';
import 'package:cartelera/data/repository.dart';
import 'package:cartelera/data/sources/source.dart';
import 'package:cartelera/ui/app_model.dart';
import 'package:cartelera/ui/home/catalog_list.dart';
import 'package:cartelera/ui/home/filter_sheet.dart';
import 'package:cartelera/ui/screens/alerts_screen.dart';
import 'package:cartelera/ui/screens/catalog_view.dart';
import 'package:cartelera/ui/screens/film_screen.dart';
import 'package:cartelera/ui/screens/home_screen.dart';
import 'package:cartelera/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Session _s(int hours, {String cinema = 'Cine Doré', String? room = 'Sala 1', bool stale = false, String title = 'Perfect Days'}) {
  final d = DateTime.now().add(Duration(days: 1, hours: hours));
  return Session(
    source: 'dore',
    cinema: cinema,
    title: title,
    start: DateTime(d.year, d.month, d.day, d.hour),
    room: room,
    stale: stale,
    ticketUrl: 'https://example.com/$hours',
  );
}

class _Repo extends CarteleraRepository {
  _Repo(this.sessions);
  List<Session> sessions;
  int refreshes = 0;

  void put(List<Session> s) {
    sessions = s;
    snapshot = Snapshot(generatedAt: DateTime.now(), sources: const [], sessions: s);
    notifyListeners();
  }

  @override
  Future<void> load() async => put(sessions);

  @override
  Future<void> refresh({List<Source>? sources, bool partial = false}) async => refreshes++;
}

Future<(AppModel, _Repo)> _start(WidgetTester tester, List<Session> sessions, {Map<String, Object> prefs = const {}}) async {
  tester.view.physicalSize = const Size(392, 850);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(prefs);
  final repo = _Repo(sessions);
  final model = AppModel(repo);
  await tester.runAsync(model.init);
  addTearDown(model.dispose);
  return (model, repo);
}

Future<void> _pump(WidgetTester tester, Widget home) async {
  await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: home));
  await tester.pumpAndSettle();
}

Finder _tile({required bool on}) =>
    find.byWidgetPredicate((w) => w.runtimeType.toString() == '_SessionTile' && (w as dynamic).on == on);

void main() {
  final key = _s(1).filmKey;

  testWidgets('el pase elegido sigue siendo el mismo cuando caduca otro o llega uno nuevo', (tester) async {
    final (model, repo) = await _start(tester, [_s(1), _s(3), _s(5)]);
    final want = repo.sessions[1];
    await _pump(
      tester,
      FilmScreen(model: model, filmKey: key, animation: kAlwaysCompleteAnimation, session: want),
    );
    Session picked() => (tester.widget(_tile(on: true)) as dynamic).session as Session;
    expect(picked().start, want.start);

    // Se va el anterior: antes, el elegido pasaba a ser el siguiente.
    repo.put([_s(3), _s(5)]);
    await tester.pumpAndSettle();
    expect(picked().start, want.start);

    // Llega uno antes y al elegido le cambian la sala.
    repo.put([_s(1), _s(2), _s(3, room: 'Sala 2'), _s(5)]);
    await tester.pumpAndSettle();
    expect(picked().start, want.start);
    expect(picked().room, 'Sala 2');

    // Desaparece: no se elige otro por su cuenta.
    repo.put([_s(1), _s(5)]);
    await tester.pumpAndSettle();
    expect(_tile(on: true), findsNothing);
    expect(find.text('ELIGE UN PASE ↓'), findsOneWidget);
  });

  testWidgets('un pase de una lectura anterior lo dice', (tester) async {
    final (model, _) = await _start(tester, [_s(1, stale: true), _s(3)]);
    await _pump(tester, FilmScreen(model: model, filmKey: key, animation: kAlwaysCompleteAnimation));
    expect(find.text('SIN CONFIRMAR HOY'), findsOneWidget);
  });

  testWidgets('deshacer una favorita la deja como estaba, aunque se pulse tarde', (tester) async {
    final (model, _) = await _start(tester, [_s(1)]);
    late BuildContext ctx;
    await _pump(tester, Scaffold(body: Builder(builder: (c) {
      ctx = c;
      return const SizedBox.expand();
    })));
    toggleFavoriteWithFeedback(ctx, model, key, 'Perfect Days');
    await tester.pumpAndSettle();
    expect(model.isFavorite(key), isTrue);
    model.setFavorite(key, false); // se quita desde otro sitio
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(model.isFavorite(key), isFalse); // antes la volvía a poner
  });

  testWidgets('dejar de vigilar se puede deshacer y conserva los cines elegidos', (tester) async {
    final (model, _) = await _start(tester, [_s(1)], prefs: {
      'alerts.films.v1': '{"$key":"Perfect Days"}',
    });
    await tester.runAsync(() => model.setFilmAlertSources(key, {'dore'}));
    expect(model.alerts.cinemasOf(key), {'dore'});
    await _pump(tester, AlertsScreen(model: model));
    await tester.tap(find.byTooltip('Dejar de vigilar'));
    await tester.pumpAndSettle();
    expect(model.alerts.films, isEmpty);
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(model.alerts.cinemasOf(key), {'dore'});
  });

  testWidgets('con la cartelera vacía hay un botón para actualizar', (tester) async {
    final (model, repo) = await _start(tester, []);
    await _pump(tester, HomeScreen(model: model));
    await tester.tap(find.text('ACTUALIZAR LA CARTELERA').hitTestable());
    await tester.pumpAndSettle();
    expect(repo.refreshes, 1);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('tirar de la agenda hacia abajo vuelve a leer la cartelera', (tester) async {
    final (model, repo) = await _start(tester, [_s(1), _s(3)]);
    await _pump(tester, HomeScreen(model: model));
    await tester.tap(find.text('AGENDA'));
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(200, 300), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(repo.refreshes, 1);
    expect(find.textContaining('Cartelera al día'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('en un móvil bajito todas las secciones de la hoja se ven y se tocan', (tester) async {
    final (model, _) = await _start(tester, [_s(1), _s(3, cinema: 'Cine Paz')]);
    tester.view.physicalSize = const Size(340, 640);
    await _pump(tester, HomeScreen(model: model));
    await tester.tap(find.byType(FiltersRow));
    await tester.pumpAndSettle();
    final sheet = find.byType(FilterSheet);
    final paz = find.descendant(of: sheet, matching: find.text('CINE PAZ'));
    await tester.scrollUntilVisible(paz, 150, scrollable: find.descendant(of: sheet, matching: find.byType(Scrollable)).first);
    await tester.pumpAndSettle();
    await tester.drag(sheet, const Offset(0, -100));
    await tester.pumpAndSettle();
    await tester.tap(paz);
    await tester.pumpAndSettle();
    expect(model.filters.excludedCinemas, {'Cine Paz'});
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });
}
