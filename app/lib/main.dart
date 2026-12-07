import 'dart:io' show Platform;

import 'package:cupertino_native_better/cupertino_native_better.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'data/alerts.dart';
import 'data/repository.dart';
import 'ui/app_model.dart';
import 'ui/screens/film_screen.dart';
import 'ui/screens/home_screen.dart';
import 'ui/theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  _systemBars();
  // Android vuelve a enseñar las barras al volver de otra app (la web de un cine, el
  // instalador…): al regresar se vuelven a ocultar.
  AppLifecycleListener(onResume: _systemBars);
  final model = AppModel(CarteleraRepository());
  model.init(); // carga lo guardado y, si está viejo, actualiza sola
  runApp(CarteleraApp(model: model));
  if (AppModel.alertsSupported) _initAlerts(model);
}

/// Android: pantalla completa inmersiva. Sin barras del sistema, el asa de abajo se arrastra
/// sin chocar con el gesto de «inicio»; un deslizamiento desde el borde las enseña un momento.
/// iOS (y la vista previa de iPhone): de borde a borde, la app pinta bajo las barras.
void _systemBars() {
  final immersive = !kIsWeb && Platform.isAndroid && !forceIos;
  SystemChrome.setEnabledSystemUIMode(immersive ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
}

final _navigator = GlobalKey<NavigatorState>();

/// Notificaciones de pases nuevos: al pulsar una se abre la ficha de esa película.
Future<void> _initAlerts(AppModel model) async {
  final launchedWith = await AlertNotifier.init(onOpen: (k) => _openFilm(model, k));
  if (launchedWith != null) _openFilm(model, launchedWith);
}

void _openFilm(AppModel model, String filmKey) {
  if (!model.ready) {
    // Arranque en frío desde la notificación: espera a tener la cartelera cargada.
    void wait() {
      if (!model.ready) return;
      model.removeListener(wait);
      _openFilm(model, filmKey);
    }
    model.addListener(wait);
    return;
  }
  _navigator.currentState?.push(FilmScreen.route(model: model, filmKey: filmKey));
}

/// Vista previa del diseño de iPhone en un Android:
/// `flutter build apk --dart-define=FORCE_IOS=true --android-project-arg=iosPreview=true`.
/// Toda la interfaz decide la plataforma con `Theme.of(context).platform` (ver ui/adaptive.dart).
const forceIos = bool.fromEnvironment('FORCE_IOS');

class CarteleraApp extends StatelessWidget {
  const CarteleraApp({super.key, required this.model});

  final AppModel model;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Cartelera',
      debugShowCheckedModeBanner: false,
      navigatorKey: _navigator,
      theme: forceIos ? buildTheme().copyWith(platform: TargetPlatform.iOS) : buildTheme(),
      darkTheme: forceIos ? buildTheme().copyWith(platform: TargetPlatform.iOS) : buildTheme(),
      // En la vista previa, también el rebote del scroll al estilo iOS.
      scrollBehavior: forceIos ? const _IosScrollBehavior() : null,
      themeMode: ThemeMode.dark,
      locale: const Locale('es', 'ES'),
      supportedLocales: const [Locale('es', 'ES')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      // Exigido por cupertino_native_better: oculta los controles nativos bajo hojas y pantallas nuevas.
      navigatorObservers: [CNTabBarRouteObserver()],
      home: HomeScreen(model: model),
    );
  }
}

class _IosScrollBehavior extends MaterialScrollBehavior {
  const _IosScrollBehavior();

  @override
  TargetPlatform getPlatform(BuildContext context) => TargetPlatform.iOS;

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
}
