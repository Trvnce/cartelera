import 'package:cartelera/ui/splash.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget app(ValueNotifier<bool> ready) => MaterialApp(
        builder: (context, child) => SplashGate(listenable: ready, isReady: () => ready.value, child: child!),
        home: const Scaffold(body: Center(child: Text('CARTELERA'))),
      );

  testWidgets('con lo guardado ya cargado, la hoja se va sola y deja tocar la app', (tester) async {
    await tester.pumpWidget(app(ValueNotifier(true)));
    expect(find.byType(AbsorbPointer), findsWidgets);
    await tester.pump(const Duration(milliseconds: 160)); // instante quieto
    await tester.pump(const Duration(milliseconds: 800)); // tirón
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(SplashGate), matching: find.byType(CustomPaint)), findsNothing);
    expect(find.text('CARTELERA'), findsOneWidget);
  });

  testWidgets('si la carga tarda, espera con tironcitos y suelta al llegar', (tester) async {
    final ready = ValueNotifier(false);
    await tester.pumpWidget(app(ready));
    await tester.pump(const Duration(milliseconds: 160));
    await tester.pump(const Duration(seconds: 2));
    expect(find.descendant(of: find.byType(SplashGate), matching: find.byType(CustomPaint)), findsOneWidget);
    ready.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(SplashGate), matching: find.byType(CustomPaint)), findsNothing);
  });

  testWidgets('aunque la carga no llegue nunca, la hoja no se queda puesta', (tester) async {
    await tester.pumpWidget(app(ValueNotifier(false)));
    await tester.pump(const Duration(milliseconds: 160));
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(SplashGate), matching: find.byType(CustomPaint)), findsNothing);
  });
}
