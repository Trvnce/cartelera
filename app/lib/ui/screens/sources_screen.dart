import 'package:flutter/material.dart';

import '../adaptive.dart';
import '../../data/engine.dart' show allSources;
import '../../data/model.dart';
import '../app_model.dart';
import '../format.dart';
import '../theme.dart';
import '../update_prompt.dart';
import '../../data/updater.dart';
import '../widgets/glyphs.dart';
import '../widgets/open_url.dart';

/// La política de privacidad (docs/privacidad.html, en GitHub Pages). Google Play pide
/// enlazarla también desde la app.
const privacyPolicyUrl = 'https://trvnce.github.io/cartelera/privacidad.html';

/// Ajustes: actualizar la cartelera, Letterboxd, las fuentes (cada web con su interruptor
/// —las desactivadas no se leen y sus pases no salen—, cómo fue su última lectura y un
/// botón para volver a leer solo esa) y la versión de la app con su actualización.
class SourcesScreen extends StatelessWidget {
  const SourcesScreen({super.key, required this.model});
  final AppModel model;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        final repo = model.repo;
        final snap = repo.snapshot;
        final p = repo.progress;
        final now = model.now;
        final finished = {for (final s in p?.finished ?? const <SourceStatus>[]) s.id: s};
        final known = {for (final s in snap?.sources ?? const <SourceStatus>[]) s.id: s};
        // Durante una actualización manda lo recién leído; el resto, lo anterior.
        final rows = [for (final src in allSources) (src: src, status: finished[src.id] ?? known[src.id])];
        final enabledCount = model.enabledSources.length;
        final failed = rows.where((r) => model.isSourceEnabled(r.src.id) && r.status != null && !r.status!.ok).length;
        return Scaffold(
          appBar: adaptiveBar(
            context,
            title: 'Ajustes',
            leading: isCupertino(context)
                ? null
                : IconButton(icon: const Icon(Icons.arrow_back), tooltip: 'Atrás', onPressed: () => Navigator.of(context).pop()),
          ),
          body: ListView(
            padding: EdgeInsets.only(bottom: 24 + MediaQuery.paddingOf(context).bottom),
            children: [
              const _Section('Cartelera'),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p != null
                              ? 'Actualizando… ${p.total > 1 ? '${p.done} de ${p.total}' : ''}'
                              : snap == null
                                  ? 'Todavía no se ha leído la cartelera'
                                  : 'Actualizada ${fmtUpdated(snap.generatedAt, now)}',
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'La app lee la web de cada cine desde este móvil. '
                          '${snap == null ? '' : '${plural(snap.sessions.length, 'pase leído', 'pases leídos')} de '
                              '${plural(enabledCount, 'fuente activada', 'fuentes activadas')}.'}',
                          style: const TextStyle(fontSize: 14, height: 1.35, color: AppColors.muted),
                        ),
                        if (p != null) ...[
                          const SizedBox(height: 12),
                          LinearProgressIndicator(value: p.done == 0 ? null : p.fraction, minHeight: 4),
                        ],
                        if (repo.lastError != null && p == null) ...[
                          const SizedBox(height: 12),
                          _Warning(icon: Icons.error_outline, color: AppColors.error, text: repo.lastError!),
                        ],
                        if (model.staleCount > 0) ...[
                          const SizedBox(height: 12),
                          _Warning(
                            icon: Icons.history,
                            color: AppColors.amber,
                            text: '${plural(model.staleCount, 'pase se muestra', 'pases se muestran')} con datos de la '
                                'última lectura buena porque su web ha fallado. Van marcados como «Sin confirmar hoy».',
                          ),
                        ] else if (failed > 0 && p == null) ...[
                          const SizedBox(height: 12),
                          _Warning(
                            icon: Icons.warning_amber_rounded,
                            color: AppColors.amber,
                            text: '${plural(failed, 'fuente ha fallado', 'fuentes han fallado')} en la última lectura.',
                          ),
                        ],
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          onPressed: repo.refreshing ? null : model.refresh,
                          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                          icon: const Icon(Icons.refresh),
                          label: Text(repo.refreshing ? 'Actualizando…' : 'Actualizar ahora'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const _Section('Letterboxd'),
              _LetterboxdCard(model: model),
              const _Section('Fuentes'),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  'Desactiva las que no te interesen: no se leen al actualizar y sus pases dejan de salir.',
                  style: TextStyle(fontSize: 13.5, height: 1.35, color: AppColors.muted),
                ),
              ),
              for (final r in rows)
                _SourceTile(
                  name: r.src.name,
                  url: r.src.url,
                  status: r.status,
                  enabled: model.isSourceEnabled(r.src.id),
                  // La última activada no se puede apagar: la cartelera se quedaría vacía.
                  locked: model.isSourceEnabled(r.src.id) && enabledCount <= 1,
                  onChanged: (v) => model.setSourceEnabled(r.src.id, v),
                  now: now,
                  running: p != null && p.running.contains(r.src.name),
                  pending: p != null && !finished.containsKey(r.src.id),
                  onRefresh: repo.refreshing ? null : () => model.refreshSource(r.src.id),
                ),
              if (Updater.android) ...[
                const _Section('App'),
                const _AppVersion(),
              ],
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _TileLink(
                    icon: Icons.privacy_tip_outlined,
                    label: 'Política de privacidad',
                    onTap: () => openUrl(context, privacyPolicyUrl),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Letterboxd: el perfil público (o la app del móvil, si está parcheada) para cruzar tu
/// watchlist y tus vistas con la cartelera. Y de dónde salen fichas, pósters y notas.
class _LetterboxdCard extends StatefulWidget {
  const _LetterboxdCard({required this.model});
  final AppModel model;

  @override
  State<_LetterboxdCard> createState() => _LetterboxdCardState();
}

class _LetterboxdCardState extends State<_LetterboxdCard> {
  final _user = TextEditingController();
  bool _working = false;
  String? _error;

  @override
  void dispose() {
    _user.dispose();
    super.dispose();
  }

  Future<void> _run(Future<String?> Function() action) async {
    setState(() {
      _working = true;
      _error = null;
    });
    final err = await action();
    if (!mounted) return;
    setState(() {
      _working = false;
      _error = err;
    });
  }

  @override
  Widget build(BuildContext context) {
    final meta = widget.model.meta;
    final lb = meta.letterboxd;
    final busy = _working || meta.syncingLetterboxd;
    const muted = TextStyle(fontSize: 14, height: 1.35, color: AppColors.muted);
    final err = _error ?? lb.error;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(children: [
                LetterboxdMark(size: 10),
                SizedBox(width: 10),
                Text('Letterboxd', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              ]),
              const SizedBox(height: 6),
              if (lb.connected) ...[
                Text(
                  [
                    if (lb.username != null) '@${lb.username}',
                    plural(lb.watchlistCount, 'película en la watchlist', 'películas en la watchlist'),
                    '${widget.model.watchlistFilmCount} en cartelera',
                  ].join(' · '),
                  style: const TextStyle(fontSize: 14.5, height: 1.35),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    lb.viaApp ? 'Leído desde la app de Letterboxd del móvil' : 'Leído de tu perfil público',
                    if (lb.syncedAt != null) fmtUpdated(lb.syncedAt!, widget.model.now),
                    if (busy) 'leyendo…',
                  ].join(' · '),
                  style: muted,
                ),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: busy ? null : () => _run(widget.model.resyncLetterboxd),
                      child: const Text('Volver a leer'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextButton(
                      onPressed: busy ? null : () => setState(meta.disconnect),
                      child: const Text('Desconectar'),
                    ),
                  ),
                ]),
              ] else ...[
                const Text(
                  'Conecta tu perfil para marcar las películas de tu watchlist que están en cartelera, '
                  'filtrar por ellas y ocultar las que ya has visto. Basta con el usuario: el perfil es público.',
                  style: muted,
                ),
                const SizedBox(height: 12),
                if (meta.bridge) ...[
                  FilledButton(
                    onPressed: busy ? null : () => _run(meta.connectApp),
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                    child: const Text('Usar la app de Letterboxd del móvil'),
                  ),
                  const SizedBox(height: 10),
                ],
                TextField(
                  controller: _user,
                  enabled: !busy,
                  autocorrect: false,
                  textInputAction: TextInputAction.go,
                  decoration: const InputDecoration(hintText: 'Usuario o enlace del perfil', prefixText: '@'),
                  onSubmitted: (v) => _run(() => meta.connect(v)),
                ),
                const SizedBox(height: 10),
                OutlinedButton(
                  onPressed: busy ? null : () => _run(() => meta.connect(_user.text)),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                  child: Text(busy ? 'Leyendo tu watchlist…' : 'Conectar'),
                ),
              ],
              if (err != null && !busy) ...[
                const SizedBox(height: 12),
                _Warning(icon: Icons.error_outline, color: AppColors.error, text: err),
              ],
              const SizedBox(height: 14),
              Text(
                meta.tmdbEnabled
                    ? 'Fichas, pósters y tráileres: TMDB. Notas: Letterboxd y TMDB. '
                        'Esta app usa la API de TMDB, pero TMDB no la respalda ni la certifica.'
                    : 'Notas: Letterboxd.',
                style: const TextStyle(fontSize: 12.5, height: 1.35, color: AppColors.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Pie de la lista: versión instalada y «Buscar actualizaciones» (GitHub Releases).
class _AppVersion extends StatelessWidget {
  const _AppVersion();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
      child: Row(
        children: [
          Expanded(
            child: FutureBuilder<String>(
              future: Updater.installedVersion(),
              builder: (_, v) => Text(
                v.hasData ? 'Cartelera ${v.data}' : 'Cartelera',
                style: const TextStyle(fontSize: 13, color: AppColors.muted),
              ),
            ),
          ),
          if (Updater.supported)
            TextButton.icon(
              onPressed: () => checkForUpdateNow(context),
              icon: const Icon(Icons.system_update_outlined, size: 18),
              label: const Text('Buscar actualizaciones'),
            ),
        ],
      ),
    );
  }
}

/// Rótulo de cada bloque de los ajustes.
class _Section extends StatelessWidget {
  const _Section(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 16, 8),
        child: Semantics(header: true, child: MonoText(title, color: AppColors.cream)),
      );
}

class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) => const SizedBox(
        width: 24,
        height: 24,
        child: Padding(padding: EdgeInsets.all(2), child: CircularProgressIndicator(strokeWidth: 2.4)),
      );
}

class _Warning extends StatelessWidget {
  const _Warning({required this.icon, required this.color, required this.text});
  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13.5, height: 1.35))),
        ],
      ),
    );
  }
}

class _SourceTile extends StatelessWidget {
  const _SourceTile({
    required this.name,
    required this.url,
    required this.status,
    required this.enabled,
    required this.locked,
    required this.onChanged,
    required this.now,
    required this.running,
    required this.pending,
    required this.onRefresh,
  });
  final String name;
  final String url;

  /// Última lectura de la fuente (null si no se ha leído nunca o se desactivó).
  final SourceStatus? status;
  final bool enabled;
  final bool locked;
  final ValueChanged<bool> onChanged;
  final DateTime now;
  final bool running;

  /// Hay una actualización en marcha y a esta fuente aún no le ha tocado:
  /// lo que se enseña es de la lectura anterior.
  final bool pending;

  /// Vuelve a leer solo esta fuente (null mientras se actualiza algo).
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final s = status;
    final Widget leading = running
        ? const _Spinner()
        : !enabled || s == null
            ? Icon(enabled ? Icons.radio_button_unchecked : Icons.do_not_disturb_on_outlined, color: AppColors.muted)
            : Icon(
                s.ok ? Icons.check_circle_rounded : Icons.error_rounded,
                color: (s.ok ? AppColors.ok : AppColors.error).withValues(alpha: pending ? 0.45 : 1),
              );
    final String line;
    if (!enabled) {
      line = 'Desactivada';
    } else if (running) {
      line = 'Leyendo…';
    } else if (s == null) {
      line = 'Sin leer todavía';
    } else {
      final when = 'leída ${fmtUpdated(s.at, now)}';
      line = !s.ok
          ? 'Ha fallado · $when'
          : s.count == 0
              ? 'Sin sesiones por ahora · $when'
              : '${plural(s.count, 'pase', 'pases')} · $when';
    }
    return Opacity(
      opacity: enabled ? 1 : 0.6,
      child: AdaptiveSwitchTile(
        secondary: leading,
        value: enabled,
        onChanged: (v) {
          if (!v && locked) {
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(const SnackBar(content: Text('Deja al menos una fuente activada')));
            return;
          }
          onChanged(v);
        },
        title: Text(name, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(line, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
            if (enabled && !running && s != null && !s.ok && s.error != null && s.error!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  s.error!,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, color: AppColors.error),
                ),
              ),
            Wrap(
              spacing: 18,
              children: [
                _TileLink(icon: Icons.open_in_new, label: 'Abrir la web', onTap: () => openUrl(context, url)),
                if (enabled && !running)
                  _TileLink(icon: Icons.refresh, label: 'Actualizar solo esta', onTap: onRefresh),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Enlace pequeño de una fuente («Abrir la web», «Actualizar solo esta»).
class _TileLink extends StatelessWidget {
  const _TileLink({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = onTap == null ? AppColors.muted : AppColors.amber;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text.rich(
          TextSpan(children: [
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Icon(icon, size: 15, color: color),
              ),
            ),
            TextSpan(text: label),
          ]),
          style: TextStyle(fontSize: 13, color: color, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}
