import 'package:flutter/material.dart';

import '../../data/alerts.dart';
import '../../data/engine.dart' show allSources;
import '../../data/sources/source.dart' show Source;
import '../../data/ticket_reminder.dart' show TicketReminders;
import '../adaptive.dart';
import '../app_model.dart';
import '../format.dart';
import '../motion.dart';
import '../theme.dart';
import '../widgets/glyphs.dart' show LetterboxdMark;

/// Avisos de pases nuevos (Android): qué películas y qué cines se vigilan, cada cuánto se
/// mira y qué encontró la última comprobación.
class AlertsScreen extends StatefulWidget {
  const AlertsScreen({super.key, required this.model, this.onOpenFilm});
  final AppModel model;
  final ValueChanged<String>? onOpenFilm;

  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> {
  ({DateTime? at, String? result})? _last;

  @override
  void initState() {
    super.initState();
    _loadLast();
  }

  Future<void> _loadLast() async {
    final l = await widget.model.lastAlertRun();
    if (mounted) setState(() => _last = l);
  }

  Future<void> _toggleWatchlist(bool on) async {
    final ok = await widget.model.setWatchlistAlert(on);
    if (!ok && mounted) showPermissionDenied(context);
  }

  Future<void> _toggleSource(String id) async {
    final ok = await widget.model.toggleSourceAlert(id);
    if (!ok && mounted) showPermissionDenied(context);
  }

  /// Deja de vigilar una película; «Deshacer» la devuelve con los cines que tenía elegidos.
  Future<void> _stopWatching(String key, String title) async {
    final before = widget.model.alerts;
    final messenger = ScaffoldMessenger.of(context);
    await widget.model.toggleFilmAlert(key, title);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Ya no te avisaremos de $title', maxLines: 2, overflow: TextOverflow.ellipsis),
          persist: false,
          action: SnackBarAction(label: 'Deshacer', onPressed: () => widget.model.restoreAlerts(before)),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        final a = model.alerts;
        final films = a.films.entries.toList()..sort((x, y) => x.value.toLowerCase().compareTo(y.value.toLowerCase()));
        final sources = [for (final s in allSources) if (model.isSourceEnabled(s.id)) s];
        final now = model.now;
        return Scaffold(
          appBar: adaptiveBar(
            context,
            title: 'Avisos',
            leading: IconButton(icon: const Icon(Icons.arrow_back), tooltip: 'Atrás', onPressed: () => Navigator.of(context).maybePop()),
          ),
          body: ListView(
            padding: EdgeInsets.only(bottom: 24 + MediaQuery.paddingOf(context).bottom),
            children: [
              if (!model.notificationsAllowed && !a.isEmpty) const _Muted(),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.notifications_active_outlined, color: AppColors.amber),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                a.isEmpty ? 'No vigilas nada todavía' : _summary(a, model),
                                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'El móvil vuelve a mirar las webs cada cierto tiempo, aunque la app esté cerrada, '
                          'y te avisa de lo que no estaba antes. Mira como mucho cada 30 minutos y, con la '
                          'batería baja o el móvil en reposo, puede tardar más.',
                          style: TextStyle(fontSize: 13.5, height: 1.35, color: AppColors.muted),
                        ),
                        const SizedBox(height: 14),
                        const Text('Mirar cada', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final d in AlertPrefs.intervals)
                              ChoiceChip(
                                label: Text(_intervalLabel(d)),
                                selected: a.interval == d,
                                showCheckmark: false,
                                materialTapTargetSize: MaterialTapTargetSize.padded,
                                onSelected: (_) => model.setAlertInterval(d),
                              ),
                          ],
                        ),
                        if (!a.isEmpty) ...[
                          const SizedBox(height: 12),
                          AnimatedSwitcher(
                            duration: Motion.medium,
                            child: Text(
                              key: ValueKey(_last?.at),
                              _last?.at == null
                                  ? 'Aún no se ha hecho ninguna comprobación en segundo plano.'
                                  : 'Última comprobación ${fmtUpdated(_last!.at!, now)}: ${_last!.result ?? '—'}',
                              style: const TextStyle(fontSize: 13, color: AppColors.muted),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              if (model.meta.letterboxd.connected || a.watchlist) ...[
                const _Section('Letterboxd'),
                AdaptiveSwitchTile(
                  secondary: const SizedBox(width: 24, child: Center(child: LetterboxdMark(size: 9))),
                  title: const Text('Películas de mi watchlist', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
                  subtitle: const Text(
                    'Te avisa cuando una película de tu watchlist llega a algún cine.',
                    style: TextStyle(fontSize: 13, color: AppColors.muted),
                  ),
                  value: a.watchlist,
                  onChanged: _toggleWatchlist,
                ),
                const SizedBox(height: 8),
              ],
              const _Section('Películas'),
              if (films.isEmpty)
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(
                    'Toca la campana en la ficha de una película para que te avise cuando llegue a un cine, '
                    'con un solo aviso por cine. Sigue vigilando aunque ahora no esté en cartel.',
                    style: TextStyle(fontSize: 13.5, height: 1.35, color: AppColors.muted),
                  ),
                ),
              for (final f in films)
                ListTile(
                  leading: const Icon(Icons.movie_outlined),
                  title: Text(f.value, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    '${_filmLine(model, f.key)}\n${_cinemasLine(a, f.key, model)}',
                    style: const TextStyle(fontSize: 13, color: AppColors.muted),
                  ),
                  isThreeLine: true,
                  onTap: model.sessionsOfFilm(f.key).isEmpty || widget.onOpenFilm == null ? null : () => widget.onOpenFilm!(f.key),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Elegir cines',
                        icon: Icon(Icons.tune, color: a.cinemasOf(f.key).isEmpty ? null : AppColors.amber),
                        onPressed: () => _pickCinemas(f.key, f.value, sources),
                      ),
                      IconButton(
                        tooltip: 'Dejar de vigilar',
                        icon: const Icon(Icons.notifications_off_outlined),
                        onPressed: () => _stopWatching(f.key, f.value),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              const _Section('Cines'),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 4),
                child: Text(
                  'Cualquier pase nuevo en ese cine, sea de la película que sea.',
                  style: TextStyle(fontSize: 13.5, height: 1.35, color: AppColors.muted),
                ),
              ),
              for (final s in sources)
                AdaptiveSwitchTile(
                  secondary: Icon(
                    model.isSourceWatched(s.id) ? Icons.notifications_active : Icons.notifications_none,
                    color: model.isSourceWatched(s.id) ? AppColors.amber : AppColors.muted,
                  ),
                  title: Text(s.name, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
                  value: model.isSourceWatched(s.id),
                  onChanged: (_) => _toggleSource(s.id),
                ),
            ],
          ),
        );
      },
    );
  }

  static String _summary(AlertPrefs a, AppModel model) {
    // Un cine desactivado en Ajustes no se lee: no se está vigilando.
    final cinemas = a.sources.where(model.isSourceEnabled).length;
    final parts = [
      if (a.films.isNotEmpty) plural(a.films.length, 'película', 'películas'),
      if (cinemas > 0) plural(cinemas, 'cine', 'cines'),
      if (a.watchlist) 'tu watchlist',
    ];
    if (parts.isEmpty) return 'Los cines que vigilas están desactivados';
    if (parts.length == 1) return 'Vigilando ${parts.single}';
    return 'Vigilando ${parts.take(parts.length - 1).join(', ')} y ${parts.last}';
  }

  static String _intervalLabel(Duration d) => d.inMinutes < 60 ? '${d.inMinutes} min' : '${d.inHours} h';

  /// Hoja para elegir en qué cines avisa una película. Sin ninguno marcado, en cualquiera.
  Future<void> _pickCinemas(String filmKey, String title, List<Source> sources) async {
    var picked = {...widget.model.alerts.cinemasOf(filmKey)};
    final result = await showModalBottomSheet<Set<String>>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
                  child: Text('¿En qué cines te interesa $title?', style: Theme.of(ctx).textTheme.titleMedium),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
                  child: Text(
                    'Te avisará la primera vez que salga en cada uno de los que marques.',
                    style: TextStyle(fontSize: 13.5, height: 1.35, color: AppColors.muted),
                  ),
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      CheckboxListTile(
                        title: const Text('Cualquier cine', style: TextStyle(fontWeight: FontWeight.w600)),
                        value: picked.isEmpty,
                        activeColor: AppColors.amber,
                        onChanged: (_) => setSheet(() => picked = {}),
                      ),
                      for (final s in sources)
                        CheckboxListTile(
                          title: Text(s.name),
                          value: picked.contains(s.id),
                          activeColor: AppColors.amber,
                          onChanged: (on) => setSheet(() => on == true ? picked.add(s.id) : picked.remove(s.id)),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(onPressed: () => Navigator.of(ctx).pop(picked), child: const Text('Listo')),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (result != null) await widget.model.setFilmAlertSources(filmKey, result);
  }

  static String _cinemasLine(AlertPrefs a, String key, AppModel model) {
    final ids = a.cinemasOf(key);
    if (ids.isEmpty) return 'Avisa en cualquier cine';
    final names = [for (final s in allSources) if (ids.contains(s.id) && model.isSourceEnabled(s.id)) s.name];
    if (names.isEmpty) return 'No avisará: sus cines están desactivados en Ajustes';
    if (names.length <= 2) return 'Avisa en ${names.join(' y ')}';
    return 'Avisa en ${names.take(2).join(', ')} y ${names.length - 2} más';
  }

  static String _filmLine(AppModel model, String key) {
    final n = model.sessionsOfFilm(key).length;
    return n == 0 ? 'Sin pases ahora mismo' : 'En cartel · ${plural(n, 'pase', 'pases')}';
  }
}

class _Section extends StatelessWidget {
  const _Section(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
        child: Text(text.toUpperCase(),
            style: const TextStyle(fontSize: 12.5, letterSpacing: 0.8, fontWeight: FontWeight.w700, color: AppColors.amber)),
      );
}

/// Los avisos están puestos, pero Android los tiene callados: se dice arriba del todo.
class _Muted extends StatelessWidget {
  const _Muted();

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Card(
          color: AppColors.amberContainer,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Las notificaciones están apagadas',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Android no deja que Cartelera te avise de nada. Actívalas en los ajustes del móvil.',
                  style: TextStyle(fontSize: 14, height: 1.35),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: TicketReminders.openNotificationSettings,
                  child: const Text('Abrir los ajustes'),
                ),
              ],
            ),
          ),
        ),
      );
}

/// Aviso de que, sin permiso de notificaciones, los avisos se guardan pero no suenan.
void showPermissionDenied(BuildContext context) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(const SnackBar(
      content: Text('Sin permiso de notificaciones no podrás recibir los avisos.'),
      duration: Duration(seconds: 6),
      persist: false,
      action: SnackBarAction(label: 'Ajustes', onPressed: TicketReminders.openNotificationSettings),
    ));
}
