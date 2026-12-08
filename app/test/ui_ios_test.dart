// Recorrido en modo iPhone: el diseño propio también se usa allí, sin desbordes ni
// excepciones, y las pantallas secundarias siguen con sus barras de iOS.

import 'dart:convert';
import 'dart:io';

import 'package:cartelera/data/model.dart';
import 'package:cartelera/data/repository.dart';
import 'package:cartelera/data/sources/source.dart';
import 'package:cartelera/ui/app_model.dart';
import 'package:cartelera/ui/screens/home_screen.dart';
import 'package:cartelera/ui/theme.dart';
import 'package:cartelera/ui/home/film_cell.dart';
import 'package:cartelera/ui/screens/agenda_view.dart';
import 'package:cartelera/ui/widgets/glyphs.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeRepo extends CarteleraRepository {
  @override
  bool get isStale => false;

  @override
  Future<void> load() async {
    final base = Snapshot.fromJson(jsonDecode(File('assets/sample_snapshot.json').readAsStringSync()) as Map<String, dynamic>);
    final shift = DateTime.now().difference(DateTime(2026, 11, 17)).inDays;
    snapshot = Snapshot(
      generatedAt: DateTime.now(),
      sources: base.sources,
      sessions: [
        for (final s in base.sessions)
          Session.fromJson({
            ...s.toJson(),
            'start': DateTime(s.start.year, s.start.month, s.start.day + shift, s.start.hour, s.start.minute).toIso8601String(),
            'poster': null,
          }),
      ],
    );
    notifyListeners();
  }

  @override
  Future<void> refresh({List<Source>? sources, bool partial = false}) async {}
}

void main() {
  testWidgets('recorrido en iPhone', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    tester.view.physicalSize = const Size(390, 844); // iPhone 13/14/15
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});

    final model = AppModel(_FakeRepo());
    await tester.runAsync(model.init);

    await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: HomeScreen(model: model)));
    await tester.pumpAndSettle();
    expect(find.byType(FilmCell), findsWidgets);

    // Búsqueda en la cabecera.
    await tester.tap(find.byTooltip('Buscar'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    await tester.tap(find.byTooltip('Cerrar la búsqueda'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);

    // Agenda → ficha → favorita → volver.
    await tester.tap(find.text('AGENDA'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(AgendaRow).at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.byWidgetPredicate((w) => w is GlyphIcon && w.glyph == Glyph.heart));
    await tester.pumpAndSettle();
    expect(model.favorites, hasLength(1));
    await tester.tap(find.byTooltip('Atrás'));
    await tester.pumpAndSettle();

    // Favoritas.
    await tester.tap(find.text('FAVORITAS'));
    await tester.pumpAndSettle();
    expect(find.text('1 GUARDADA'), findsOneWidget);

    // Fuentes: pantalla secundaria con su barra de iOS.
    await tester.tap(find.byTooltip('Ajustes'));
    await tester.pumpAndSettle();
    expect(find.text('Ajustes'), findsWidgets);
    await tester.tap(find.byType(CupertinoNavigationBarBackButton));
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox());
    model.dispose();
    debugDefaultTargetPlatformOverride = null;
  });
}
