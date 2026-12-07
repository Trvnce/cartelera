// La ficha y Fuentes con datos de TMDB y Letterboxd: que se pinten y no desborden.
import 'dart:convert';
import 'dart:io';

import 'package:cartelera/data/meta/film_meta.dart';
import 'package:cartelera/data/meta/meta_store.dart';
import 'package:cartelera/data/model.dart';
import 'package:cartelera/data/repository.dart';
import 'package:cartelera/data/sources/source.dart';
import 'package:cartelera/ui/app_model.dart';
import 'package:cartelera/ui/home/catalog_list.dart';
import 'package:cartelera/ui/screens/film_screen.dart';
import 'package:cartelera/ui/screens/sources_screen.dart';
import 'package:cartelera/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Repo extends CarteleraRepository {
  @override
  Future<void> load() async {
    final base = Snapshot.fromJson(jsonDecode(File('assets/sample_snapshot.json').readAsStringSync()) as Map<String, dynamic>);
    final shift = DateTime.now().difference(DateTime(2026, 11, 17)).inDays;
    snapshot = Snapshot(generatedAt: DateTime.now(), sources: base.sources, sessions: [
      for (final s in base.sessions)
        Session.fromJson({
          ...s.toJson(),
          'start': DateTime(s.start.year, s.start.month, s.start.day + shift, s.start.hour, s.start.minute).toIso8601String(),
          'poster': null,
        }),
    ]);
    notifyListeners();
  }

  @override
  Future<void> refresh({List<Source>? sources, bool partial = false}) async {}
}

void main() {
  for (final (name, size, scale) in [
    ('móvil', const Size(392, 850), 1.0),
    ('móvil estrecho con letra grande', const Size(340, 700), 1.3),
  ]) {
    testWidgets('ficha con TMDB y Letterboxd ($name)', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final meta = MetaStore(apiKey: '', bridgeAvailable: () async => false);
      final model = AppModel(_Repo(), meta: meta);
      await tester.runAsync(model.init);
      addTearDown(model.dispose);
      final key = model.films.first.key;
      meta.debugSeed(
        meta: {
          key: FilmMeta(
            checkedAt: DateTime.now(),
            tmdbId: 1,
            originalTitle: 'Un título original bastante largo para ver si cabe',
            overview: 'Una sinopsis de prueba con unas cuantas palabras para ocupar varias líneas en la ficha.',
            genres: ['Drama', 'Ciencia ficción', 'Romance'],
            countries: ['Estados Unidos', 'Reino Unido'],
            cast: ['Persona Uno', 'Persona Dos', 'Persona Tres', 'Persona Cuatro'],
            tmdbRating: 7.64,
            confident: true,
            lbSlug: 'prueba',
            lbRating: 4.18,
            lbCheckedAt: DateTime.now(),
          ),
        },
        letterboxd: LetterboxdState(
          username: 'alguien',
          watchlistSlugs: const {'prueba'},
          watchedSlugs: const {'prueba'},
          syncedAt: DateTime.now(), // ya leída: sin red en el test
        ),
      );
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Builder(builder: (context) => const SizedBox()),
      ));
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      nav.push(FilmScreen.route(model: model, filmKey: key));
      await tester.pumpAndSettle();
      expect(find.text('EN TU WATCHLIST'), findsOneWidget);
      expect(find.text('VISTA'), findsOneWidget);
      expect(find.text('4,2'), findsOneWidget);
      expect(find.text('7,6'), findsOneWidget);
      expect(find.textContaining('Una sinopsis de prueba'), findsOneWidget);
      expect(find.text('REPARTO'), findsOneWidget);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -1500));
      await tester.pumpAndSettle();

      // Fuentes: la tarjeta de Letterboxd conectada.
      nav.pop();
      await tester.pumpAndSettle();
      nav.push(MaterialPageRoute<void>(builder: (_) => SourcesScreen(model: model)));
      await tester.pumpAndSettle();
      expect(find.textContaining('@alguien'), findsOneWidget);
      expect(find.text('Desconectar'), findsOneWidget);
      await tester.ensureVisible(find.text('Desconectar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Desconectar'));
      await tester.pumpAndSettle();
      expect(find.text('Conectar'), findsOneWidget);
      // El guardado en disco va diferido 2 s.
      await tester.pump(const Duration(seconds: 3));
    });
  }

  testWidgets('«Watchlist · ya hay sesión»: sale, se abre y se descarta', (tester) async {
    tester.view.physicalSize = const Size(340, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final meta = MetaStore(apiKey: '', bridgeAvailable: () async => false);
    final model = AppModel(_Repo(), meta: meta);
    await tester.runAsync(model.init);
    addTearDown(model.dispose);
    final films = model.films.take(3).toList();
    meta.debugSeed(
      meta: {
        for (var i = 0; i < films.length; i++)
          films[i].key: FilmMeta(checkedAt: DateTime.now(), tmdbId: i + 1, lbSlug: 'p$i', lbCheckedAt: DateTime.now()),
      },
      letterboxd: LetterboxdState(username: 'alguien', watchlistSlugs: const {'p0', 'p1'}, syncedAt: DateTime.now()),
    );
    expect(model.watchlistNew.map((f) => f.key), unorderedEquals([films[0].key, films[1].key]));

    Film? opened;
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: ListenableBuilder(
          listenable: model,
          builder: (context, _) => model.watchlistNew.isEmpty
              ? const SizedBox()
              : WatchlistBanner(
                  films: model.watchlistNew,
                  now: model.now,
                  onOpen: (f) {
                    model.markWatchlistSeen(f.key);
                    opened = f;
                  },
                  onDismiss: model.dismissWatchlistNew,
                ),
        ),
      ),
    ));
    expect(find.text('WATCHLIST · YA HAY SESIÓN · 1 DE 2'), findsOneWidget);
    await tester.tap(find.byType(InkWell).first);
    await tester.pump();
    expect(opened, isNotNull);
    expect(model.watchlistNew, hasLength(1));
    expect(find.text('WATCHLIST · YA HAY SESIÓN'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pump();
    expect(model.watchlistNew, isEmpty);
    expect(find.byType(WatchlistBanner), findsNothing);
    final p = await SharedPreferences.getInstance();
    expect(p.getStringList('watchlist.seen.v1'), hasLength(2));
    await tester.pump(const Duration(seconds: 3));
  });
}
