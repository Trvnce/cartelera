// Recorre las pantallas con los datos reales de ejemplo para cazar
// desbordamientos y excepciones de maquetación.

import 'dart:convert';
import 'dart:io';

import 'package:cartelera/data/meta/film_meta.dart';
import 'package:cartelera/data/model.dart';
import 'package:cartelera/data/repository.dart';
import 'package:cartelera/data/sources/source.dart';
import 'package:cartelera/ui/app_model.dart';
import 'package:cartelera/ui/screens/alerts_screen.dart';
import 'package:cartelera/ui/screens/home_screen.dart';
import 'package:cartelera/ui/theme.dart';
import 'package:cartelera/ui/home/catalog_list.dart' show FiltersRow;
import 'package:cartelera/ui/home/film_cell.dart';
import 'package:cartelera/ui/home/filter_sheet.dart';
import 'package:cartelera/ui/screens/agenda_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Repositorio de prueba: el ejemplo del paquete, movido a «hoy» y sin pósters
/// (para no tocar la red), y sin disco.
class _FakeRepo extends CarteleraRepository {
  @override
  Future<void> load() async {
    final raw = jsonDecode(File('assets/sample_snapshot.json').readAsStringSync()) as Map<String, dynamic>;
    final base = Snapshot.fromJson(raw);
    final shift = DateTime.now().difference(DateTime(2026, 11, 17)).inDays;
    snapshot = Snapshot(
      generatedAt: DateTime.now(),
      sources: [
        ...base.sources,
        SourceStatus(id: 'casamerica', name: 'Casa de América', url: 'https://example.com', ok: false, count: 0,
            error: 'Tiempo de espera agotado', at: DateTime.now()),
      ],
      sessions: [
        for (final s in base.sessions)
          Session.fromJson({
            ...s.toJson(),
            'start': DateTime(s.start.year, s.start.month, s.start.day + shift, s.start.hour, s.start.minute)
                .toIso8601String(),
            'poster': null,
            'stale': s.cinema == 'Golem Madrid',
          }),
      ],
    );
    notifyListeners();
  }

  @override
  Future<void> refresh({List<Source>? sources, bool partial = false}) async {}
}

/// El botón de filtros enseña el número de activos (se lee por accesibilidad).
Future<void> expectFilters2(WidgetTester tester) async {
  final h = tester.ensureSemantics();
  await tester.pump();
  expect(find.bySemanticsLabel('Filtros, 2 activos'), findsOneWidget);
  h.dispose();
}

void main() {
  for (final (name, size, scale) in [
    ('móvil', const Size(392, 850), 1.0),
    ('móvil estrecho con letra grande', const Size(340, 700), 1.3),
  ]) {
    testWidgets('pantalla de avisos ($name)', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({
        'alerts.films.v1': '{"perfect days":"Perfect Days","una pelicula con un titulo larguisimo de verdad":"Una película con un título larguísimo de verdad"}',
        'alerts.sources.v1': ['academia'],
        'alerts.lastRun.v1': DateTime.now().subtract(const Duration(minutes: 20)).toIso8601String(),
        'alerts.lastResult.v1': '2 pases nuevos · 12 de 17 webs leídas',
      });
      final model = AppModel(_FakeRepo());
      await tester.runAsync(model.init);
      addTearDown(model.dispose);
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: AlertsScreen(model: model),
      ));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.text('Vigilando 2 películas y 1 cine'), findsOneWidget);
      expect(find.textContaining('Última comprobación'), findsOneWidget);
      await tester.ensureVisible(find.text('30 min'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('30 min'));
      await tester.pumpAndSettle();
      expect(model.alerts.interval, const Duration(minutes: 30));
      await tester.ensureVisible(find.byTooltip('Dejar de vigilar').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Dejar de vigilar').first);
      await tester.pumpAndSettle();
      expect(model.alerts.films.length, 1);
      await tester.drag(find.byType(ListView), const Offset(0, -2000));
      await tester.pumpAndSettle();
    });
  }

  // Con Letterboxd conectado, watchlist, vistas y académicos van encima de los cines;
  // sin él, los académicos siguen debajo, en «Más».
  for (final lb in [true, false]) {
    testWidgets('orden de la hoja de filtros (Letterboxd ${lb ? 'conectado' : 'sin conectar'})', (tester) async {
      tester.view.physicalSize = const Size(392, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final model = AppModel(_FakeRepo());
      await tester.runAsync(model.init);
      addTearDown(model.dispose);
      if (lb) model.meta.letterboxd = const LetterboxdState(username: 'prueba');
      await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: HomeScreen(model: model)));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FiltersRow));
      await tester.pumpAndSettle();
      final sheet = find.byType(FilterSheet);
      Finder t(String s) => find.descendant(of: sheet, matching: find.text(s), skipOffstage: false);
      double y(String s) => tester.getTopLeft(t(s)).dy;
      expect(t('SOLO MI WATCHLIST DE LETTERBOXD'), lb ? findsOneWidget : findsNothing);
      expect(t('QUÉ MOSTRAR'), lb ? findsOneWidget : findsNothing);
      final academics = y('PASES SOLO PARA ACADÉMICOS');
      final cinemas = y('CINES');
      if (lb) {
        expect(y('SOLO MI WATCHLIST DE LETTERBOXD'), lessThan(cinemas));
        expect(y('OCULTAR LAS QUE YA HE VISTO'), lessThan(cinemas));
        expect(academics, lessThan(cinemas));
      } else {
        expect(academics, greaterThan(cinemas));
      }
      expect(y('PRECIO MÁXIMO'), greaterThan(cinemas));
      // Deja correr los temporizadores del arranque (pósters, comprobaciones) antes de acabar.
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    });
  }

  for (final (name, size, scale) in [
    ('móvil', const Size(392, 850), 1.0),
    ('móvil estrecho con letra grande', const Size(340, 700), 1.3),
  ]) {
    testWidgets('recorrido por las pantallas ($name)', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});

      final model = AppModel(_FakeRepo());
      await tester.runAsync(model.init);
      addTearDown(model.dispose);

      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: HomeScreen(model: model),
      ));
      await tester.pumpAndSettle();
      expect(find.text('CARTELERA'), findsOneWidget);
      expect(find.byType(FilmCell), findsWidgets);
      expect(find.textContaining('LECTURA ANTERIOR'), findsOneWidget); // aviso de pases sin confirmar

      // Películas: bajar un buen trecho (la cabecera se esconde, la barra se queda) y volver
      // arriba sin tirón (un tirón de más en lo alto abriría el carrete).
      await tester.drag(find.byType(FilmCell).hitTestable().first, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Buscar').hitTestable(), findsNothing);
      expect(find.text('PELÍCULAS').hitTestable(), findsOneWidget);
      final listPos = tester
          .state<ScrollableState>(find.ancestor(of: find.byType(FilmCell).first, matching: find.byType(Scrollable)).first)
          .position;
      await tester.drag(find.byType(FilmCell).hitTestable().first, const Offset(0, 200));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Buscar').hitTestable(), findsOneWidget); // al subir, vuelve
      listPos.jumpTo(0);
      await tester.pumpAndSettle();

      // Ficha desde una tarjeta (vuelo del cartel) y vuelta.
      await tester.tap(find.byType(FilmCell).hitTestable().first);
      await tester.pumpAndSettle();
      expect(find.text('SESIONES'), findsOneWidget);
      await tester.drag(find.byType(SingleChildScrollView).last, const Offset(0, -1500));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Atrás'));
      await tester.pumpAndSettle();
      expect(find.text('SESIONES'), findsNothing);

      // Agenda.
      await tester.tap(find.text('AGENDA'));
      await tester.pumpAndSettle();
      expect(find.byType(AgendaRow), findsWidgets);
      await tester.drag(find.byType(AgendaRow).first, const Offset(0, -4000));
      await tester.pumpAndSettle();

      // Ficha de película desde la agenda: llega con ese pase ya elegido.
      await tester.tap(find.byType(AgendaRow).at(2));
      await tester.pumpAndSettle();
      expect(find.text('SESIONES'), findsOneWidget);
      expect(find.text('COMPRAR ENTRADAS →'), findsOneWidget);
      expect(find.text('ELIGE UN PASE ↓'), findsNothing);
      // Tocar el pase elegido lo quita y la píldora vuelve a llevar a las sesiones.
      final tile = find.byWidgetPredicate((w) => w.runtimeType.toString() == '_SessionTile' && (w as dynamic).on == true);
      expect(tile, findsOneWidget);
      // En el centro: pegado arriba quedaría bajo la barra de la ficha.
      await Scrollable.ensureVisible(tester.element(tile), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.text('ELIGE UN PASE ↓'), findsOneWidget);
      await tester.tap(find.byTooltip('Atrás'));
      await tester.pumpAndSettle();

      // Filtros: la fila «Filtros» abre la hoja entera.
      await tester.tap(find.text('PELÍCULAS'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FiltersRow));
      await tester.pumpAndSettle();
      final sheet = find.byType(FilterSheet);
      await tester.tap(find.descendant(of: sheet, matching: find.text('HOY')));
      await tester.pumpAndSettle();
      // En un móvil bajito esta fila queda bajo la barra: se llega recorriendo la hoja.
      final special = find.descendant(of: sheet, matching: find.text('SOLO PASES ESPECIALES'));
      await tester.drag(find.descendant(of: sheet, matching: find.text('MAÑANA')).first, const Offset(0, -120));
      await tester.pumpAndSettle();
      await tester.tap(special);
      await tester.pumpAndSettle();
      expect(model.filters.onlySpecial, isTrue);
      final cinemas = find.descendant(of: sheet, matching: find.text('FILMOTECAS Y SALAS DE AUTOR'));
      await tester.scrollUntilVisible(cinemas, 200, scrollable: find.descendant(of: sheet, matching: find.byType(Scrollable)).first);
      await tester.pumpAndSettle();
      // Tocar el asa cierra la hoja.
      await tester.tap(find.byKey(const ValueKey('stage-handle')));
      await tester.pumpAndSettle();
      await expectFilters2(tester);
      expect(model.active.map((a) => a.label), ['Hoy', 'Solo especiales']);

      // Arrastrar el asa un poco hacia arriba: primera parada (orden y versión).
      await tester.drag(find.byKey(const ValueKey('stage-handle')), const Offset(0, -260));
      await tester.pumpAndSettle();
      expect(find.text('ORDEN Y VERSIÓN'), findsOneWidget);
      await tester.tap(find.descendant(of: find.byType(FilterSheet), matching: find.text('RESTABLECER')));
      await tester.pumpAndSettle();
      expect(model.active, isEmpty);
      await tester.tap(find.byKey(const ValueKey('stage-handle')));
      await tester.pumpAndSettle();

      // El asa ya no baja al carrete: vuelve a su sitio.
      await tester.drag(find.byKey(const ValueKey('stage-handle')), const Offset(0, 120));
      await tester.pumpAndSettle();
      expect(find.text('INICIO DEL CARRETE').hitTestable(), findsNothing);

      // Un tirón corto en lo alto de la lista tampoco; uno largo abre el carrete.
      final list = find.byType(FilmCell).first;
      await tester.drag(list, const Offset(0, 40));
      await tester.pumpAndSettle();
      expect(find.text('INICIO DEL CARRETE').hitTestable(), findsNothing);
      await tester.drag(list, const Offset(0, 260));
      await tester.pumpAndSettle();
      expect(find.text('INICIO DEL CARRETE'), findsOneWidget);
      await tester.drag(find.text('INICIO DEL CARRETE'), const Offset(0, -2500));
      await tester.pumpAndSettle();
      await tester.drag(find.byKey(const ValueKey('stage-handle')), const Offset(0, -120));
      await tester.pumpAndSettle();
      expect(find.byType(FilmCell).hitTestable(), findsWidgets);

      // Volver a tocar la pestaña en la que se está sube arriba del todo.
      Scrollable listOf(Finder f) =>
          tester.widget<Scrollable>(find.ancestor(of: f.first, matching: find.byType(Scrollable)).first);
      await tester.drag(find.byType(FilmCell).hitTestable().first, const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(listOf(find.byType(FilmCell)).controller!.offset, greaterThan(0));
      await tester.tap(find.text('PELÍCULAS'));
      await tester.pumpAndSettle();
      expect(listOf(find.byType(FilmCell)).controller!.offset, 0);
      expect(find.text('INICIO DEL CARRETE').hitTestable(), findsNothing);

      // Deslizar de lado cambia de pestaña (y en los extremos no hace nada).
      await tester.fling(find.byType(FilmCell).hitTestable().first, const Offset(-200, 0), 1200);
      await tester.pumpAndSettle();
      expect(model.tab, 1);
      expect(find.byType(AgendaRow).hitTestable(), findsWidgets);
      await tester.drag(find.byType(AgendaRow).hitTestable().first, const Offset(0, -2500));
      await tester.pumpAndSettle();
      expect(listOf(find.byType(AgendaRow)).controller!.offset, greaterThan(0));
      await tester.tap(find.text('AGENDA'));
      await tester.pumpAndSettle();
      expect(listOf(find.byType(AgendaRow)).controller!.offset, 0);
      await tester.fling(find.byType(AgendaRow).hitTestable().first, const Offset(-200, 0), 1200);
      await tester.pumpAndSettle();
      expect(model.tab, 2);
      await tester.flingFrom(const Offset(200, 400), const Offset(-200, 0), 1200);
      await tester.pumpAndSettle();
      expect(model.tab, 2);
      await tester.flingFrom(const Offset(100, 400), const Offset(200, 0), 1200);
      await tester.pumpAndSettle();
      expect(model.tab, 1);
      // Un movimiento corto y lento de lado no cambia nada.
      await tester.dragFrom(const Offset(100, 400), const Offset(40, 0));
      await tester.pumpAndSettle();
      expect(model.tab, 1);
      await tester.tap(find.text('PELÍCULAS'));
      await tester.pumpAndSettle();

      // Fuentes.
      await tester.tap(find.byTooltip('Ajustes'));
      await tester.pumpAndSettle();
      // La lista sale de las fuentes reales; la que falló enseña su error.
      await tester.scrollUntilVisible(find.text('Tiempo de espera agotado'), 300, scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last);
      expect(find.text('Tiempo de espera agotado'), findsOneWidget);

      // Desactivar una fuente la quita de la cartelera y se recuerda.
      final kinepolis = find.text('Kinépolis Ciudad de la Imagen (vía eCartelera)');
      await tester.scrollUntilVisible(kinepolis, 300, scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last);
      await tester.ensureVisible(kinepolis);
      await tester.pumpAndSettle();
      await tester.tap(kinepolis);
      await tester.pumpAndSettle();
      expect(model.isSourceEnabled('ecartelera:kinepolis'), isFalse);
      expect(find.text('Desactivada'), findsOneWidget);
    });
  }
}
