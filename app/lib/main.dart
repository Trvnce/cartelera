import 'dart:io';

import 'package:cupertino_native_better/cupertino_native_better.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'data/alerts.dart';
import 'data/repository.dart';
import 'data/ticket_reminder.dart';
import 'ui/app_model.dart';
import 'ui/screens/film_screen.dart';
import 'ui/screens/home_screen.dart';
import 'ui/splash.dart';
import 'ui/slide_route.dart';
import 'ui/theme.dart';
import 'ui/tickets/ticket_add.dart';
import 'ui/tickets/ticket_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // De borde a borde: la app pinta bajo las barras del sistema.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  final model = AppModel(CarteleraRepository());
  model.init(); // carga lo guardado y, si está viejo, actualiza sola
  runApp(CarteleraApp(model: model));
  if (AppModel.alertsSupported) _initAlerts(model);
  _initTicketReminders(model);
}

final _navigator = GlobalKey<NavigatorState>();

/// Abre una pantalla desde un aviso. Si ya es la que se está viendo no se apila otra igual
/// (tocar varias veces el aviso de una entrada dejaba varias, una encima de otra).
void _openNamed(String name, Route<void> Function(RouteSettings) build) {
  final nav = _navigator.currentState;
  if (nav == null) return;
  String? top;
  nav.popUntil((r) {
    top = r.settings.name;
    return true;
  });
  if (top != name) nav.push(build(RouteSettings(name: name)));
}

/// Notificaciones de pases nuevos: al pulsar una se abre la ficha de esa película (o la
/// cartelera de ese cine, si es un resumen).
Future<void> _initAlerts(AppModel model) async {
  final launchedWith = await AlertNotifier.init(onOpen: (k) => _openFilm(model, k));
  if (launchedWith != null) _openFilm(model, launchedWith);
}

/// Aviso de una entrada: al tocarlo se abre la entrada, para enseñarla en la puerta.
Future<void> _initTicketReminders(AppModel model) async {
  final launchedWith = await TicketReminders.init(
    onOpen: (id) => _openTicket(model, id),
    onFile: (path, name) => _addSharedTicket(model, path, name),
  );
  if (launchedWith != null) _openTicket(model, launchedWith);
}

/// Entrada compartida desde otra app: sigue como si se hubiera elegido el archivo.
Future<void> _addSharedTicket(AppModel model, String path, String name) async {
  if (!model.ready) {
    void wait() {
      if (!model.ready) return;
      model.removeListener(wait);
      _addSharedTicket(model, path, name);
    }
    model.addListener(wait);
    return;
  }
  final file = File(path);
  try {
    final bytes = await file.readAsBytes();
    final context = _navigator.currentContext;
    if (context == null || !context.mounted) return;
    await addTicketFile(context, model, bytes: bytes, name: name);
  } catch (_) {
    // Archivo ilegible: no se añade nada.
  } finally {
    try {
      await file.delete();
    } catch (_) {}
  }
}

void _openTicket(AppModel model, String id) {
  if (!model.ready) {
    void wait() {
      if (!model.ready) return;
      model.removeListener(wait);
      _openTicket(model, id);
    }
    model.addListener(wait);
    return;
  }
  if (model.tickets.byId(id) == null) return;
  _openNamed('ticket:$id', (s) => SlidePageRoute<void>(settings: s, builder: (_) => TicketScreen(model: model, ticketId: id)));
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
  if (filmKey.startsWith(AlertNote.cinemaPayload)) {
    // Resumen de un cine: la cartelera, solo con lo suyo.
    _navigator.currentState?.popUntil((r) => r.isFirst);
    model.showCinema(filmKey.substring(AlertNote.cinemaPayload.length));
    return;
  }
  _openNamed('film:$filmKey', (_) => FilmScreen.route(model: model, filmKey: filmKey));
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
      // Arranque: la hoja amarilla del logo, que el asa se lleva cuando lo guardado está cargado.
      builder: (context, child) => SplashGate(listenable: model, isReady: () => model.ready, child: child!),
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
