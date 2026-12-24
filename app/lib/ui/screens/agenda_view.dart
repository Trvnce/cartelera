import 'package:flutter/material.dart';

import '../../data/model.dart';
import '../app_model.dart';
import '../format.dart';
import '../home/catalog_list.dart' show EmptyResults, filtersSummary;
import '../motion.dart';
import '../theme.dart';
import '../widgets/glyphs.dart';

/// Agenda: todos los pases por hora, con el día fijo arriba mientras se recorre.
class AgendaView extends StatelessWidget {
  const AgendaView({
    super.key,
    required this.model,
    required this.onOpenFilm,
    required this.onOpenFilters,
    required this.bottomPadding,
    this.controller,
    this.onRefresh,
  });

  final AppModel model;

  /// Tirar hacia abajo en lo alto vuelve a leer la cartelera.
  final Future<void> Function()? onRefresh;

  /// Para subir arriba del todo al volver a tocar la pestaña.
  final ScrollController? controller;
  /// Abre la ficha con ese pase ya elegido.
  final ValueChanged<Session> onOpenFilm;

  /// Lleva a Películas con la hoja de filtros abierta.
  final VoidCallback onOpenFilters;
  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    final days = model.days;
    final now = model.now;
    final active = model.active.length;
    return PullToRefresh(
      onRefresh: onRefresh,
      child: CustomScrollView(
        key: const PageStorageKey('agenda'),
        controller: controller,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          // Los filtros también recortan la agenda: si hay alguno, se dice.
          if (active > 0)
            SliverToBoxAdapter(
              child: InkWell(
                onTap: onOpenFilters,
                child: Container(
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: const BoxDecoration(border: Border(bottom: hairline)),
                  child: Row(
                    children: [
                      MonoText('Filtros · $active', color: AppColors.amber),
                      const SizedBox(width: 12),
                      Expanded(child: MonoText(filtersSummary(model))),
                      const SizedBox(width: 12),
                      const MonoText('→', color: AppColors.cream),
                    ],
                  ),
                ),
              ),
            ),
          if (days.isEmpty) SliverToBoxAdapter(child: EmptyResults(model: model, onRefresh: onRefresh)),
          for (final g in days)
            SliverMainAxisGroup(
              slivers: [
                PinnedHeaderSliver(
                  child: DayHeader(day: g.day, now: now, count: g.sessions.length),
                ),
                SliverList.builder(
                  itemCount: g.sessions.length,
                  itemBuilder: (context, i) {
                    final s = g.sessions[i];
                    return AgendaRow(session: s, onTap: () => onOpenFilm(s));
                  },
                ),
              ],
            ),
          SliverToBoxAdapter(child: SizedBox(height: bottomPadding)),
        ],
      ),
    );
  }
}

/// Cabecera de día de 40: «HOY · MIÉ 25» a la izquierda y el número de pases a la derecha.
class DayHeader extends StatelessWidget {
  const DayHeader({super.key, required this.day, required this.now, this.count});

  final DateTime day;
  final DateTime now;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final diff = daysBetween(now, day);
    final rel = diff == 0
        ? 'Hoy · '
        : diff == 1
        ? 'Mañana · '
        : '';
    final date = day.month == now.month ? '${weekdayShort(day)} ${day.day}' : fmtDate(day);
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: const BoxDecoration(
        color: AppColors.bg,
        border: Border(bottom: hairline),
      ),
      child: Row(
        children: [
          if (rel.isNotEmpty) MonoText(rel, color: AppColors.amber),
          Expanded(child: MonoText(date, color: AppColors.cream)),
          if (count != null) MonoText(plural(count!, 'pase', 'pases')),
        ],
      ),
    );
  }
}

/// Fila de la agenda: hora grande, título, cine · versión · sala y la etiqueta especial.
class AgendaRow extends StatelessWidget {
  const AgendaRow({super.key, required this.session, required this.onTap});
  final Session session;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = session;
    final sub = [
      s.cinema,
      ?versionLabel(s.version),
      if (s.room != null && s.room!.trim().isNotEmpty) s.room!.trim(),
      ?fmtPrice(s.priceEur),
      if (s.stale) 'sin confirmar hoy',
    ].join(' · ');
    final tag = s.tags.where(Session.specialTags.contains).firstOrNull ?? '';
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2);
    return Semantics(
      button: true,
      onTap: onTap,
      label: '${fmtTime(s.start)}, ${s.title}. $sub${tag.isEmpty ? '' : '. $tag'}',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        splashFactory: NoSplash.splashFactory,
        highlightColor: const Color(0x14FFFFFF),
        child: Container(
          constraints: const BoxConstraints(minHeight: 60),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: const BoxDecoration(border: Border(bottom: hairline)),
          child: Row(
            children: [
              SizedBox(
                width: 72,
                child: Text(
                  fmtTime(s.start),
                  textScaler: scaler,
                  style: AppType.tight(
                    26,
                    weight: 600,
                    tracking: -0.035,
                    color: s.isSpecial ? AppColors.amber : AppColors.cream,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.title.toUpperCase(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textScaler: scaler,
                      style: AppType.tight(16, weight: 600, tracking: -0.015, height: 1.05),
                    ),
                    const SizedBox(height: 5),
                    MonoText(sub, maxLines: 2),
                  ],
                ),
              ),
              if (tag.isNotEmpty) ...[
                const SizedBox(width: 10),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 90),
                  child: MonoText(tag, color: AppColors.amber, align: TextAlign.right),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
