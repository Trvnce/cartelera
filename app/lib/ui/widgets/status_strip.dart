import 'package:flutter/material.dart';

import '../app_model.dart';
import '../format.dart';
import '../theme.dart';
import 'glyphs.dart';

/// Franja de arriba de la lista: progreso mientras se actualiza y, si no, avisos (error de
/// la última actualización, datos sin confirmar). Sin nada de eso no ocupa sitio.
class StatusStrip extends StatelessWidget {
  const StatusStrip({super.key, required this.model, required this.onOpenSources});

  final AppModel model;
  final VoidCallback onOpenSources;

  @override
  Widget build(BuildContext context) {
    final repo = model.repo;
    final p = repo.progress;
    Widget child;
    if (p != null) {
      final running = p.running.isEmpty ? 'Leyendo las webs de los cines…' : 'Leyendo ${p.running.join(', ')}…';
      child = Column(
        key: const ValueKey('progress'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LinearProgressIndicator(
            value: p.done == 0 ? null : p.fraction,
            minHeight: 2,
            color: AppColors.amber,
            backgroundColor: AppColors.bg,
          ),
          Container(
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: const BoxDecoration(border: Border(bottom: hairline)),
            child: Row(
              children: [
                Expanded(child: MonoText(running)),
                if (p.total > 1) MonoText('${p.done} de ${p.total}'),
              ],
            ),
          ),
        ],
      );
    } else if (repo.lastError != null) {
      child = _Notice(key: const ValueKey('error'), color: AppColors.error, text: repo.lastError!, onTap: onOpenSources);
    } else if (model.staleCount > 0) {
      child = _Notice(
        key: const ValueKey('stale'),
        color: AppColors.amber,
        text: '${plural(model.staleCount, 'pase viene', 'pases vienen')} de una lectura anterior: '
            'alguna web ha fallado hoy.',
        onTap: onOpenSources,
      );
    } else {
      // Sin nada que contar, la franja no existe: nada de una caja vacía que tenga que
      // encogerse. Antes, si la animación de encoger se quedaba a medias (por ejemplo, con
      // la app en segundo plano cuando se iba el aviso), quedaba un hueco negro bajo la
      // cabecera.
      return const SizedBox.shrink();
    }
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      alignment: Alignment.topCenter,
      child: child,
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({super.key, required this.color, required this.text, required this.onTap});
  final Color color;
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: const BoxDecoration(border: Border(bottom: hairline)),
        child: Row(
          children: [
            Expanded(child: MonoText(text, color: color, maxLines: 3)),
            const SizedBox(width: 12),
            const MonoText('Fuentes →', color: AppColors.cream),
          ],
        ),
      ),
    );
  }
}
