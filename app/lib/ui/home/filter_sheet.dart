import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../app_model.dart';
import '../filters/catalog.dart';
import '../filters/cinema_groups.dart';
import '../filters/filter_state.dart';
import '../format.dart';
import '../motion.dart';
import '../theme.dart';
import '../widgets/glyphs.dart';

/// Alto de las cuatro primeras secciones (Orden y versión · Día · Franja · Pase). Cines y
/// Más van después, con su alto natural.
const kSheetSections = [250.0, 146.0, 100.0, 206.0];

/// Alto de la fila del rótulo de cada sección (con sus botones) y de cada opción: lo justo
/// para acertar con el dedo sin apuntar.
const _labelH = 40.0;
const _rowH = 40.0;

/// Lo que cada parada deja ver de la sección siguiente. Cero: la hoja se para justo al
/// final de la sección abierta, sin asomar el rótulo de la siguiente.
const kSheetPeek = 0.0;

/// Rótulos del asa para cada nivel de la hoja.
const kSheetLevels = ['', 'Orden y versión', '+ Día', '+ Franja', '+ Pase', 'Todos'];

Set<T> _toggle<T>(Set<T> set, T v) => set.contains(v) ? ({...set}..remove(v)) : {...set, v};

/// La hoja de filtros pegada al asa. [revealed] es cuánto se ha destapado (px): de ahí sale
/// la opacidad de cada sección, que aparece al destapar 44 px de ella y termina al 40 %.
class FilterSheet extends StatelessWidget {
  const FilterSheet({
    super.key,
    required this.model,
    required this.revealed,
    required this.maxReveal,
    required this.controller,
    required this.full,
  });

  final AppModel model;
  final ValueListenable<double> revealed;
  final ScrollController controller;

  /// Lo destapado con la hoja abierta del todo. Ahí se ven y se tocan todas las secciones:
  /// en un móvil bajito las últimas solo asoman recorriendo la hoja y se quedaban apagadas.
  final double maxReveal;

  /// Hoja abierta del todo: se puede recorrer con el dedo.
  final bool full;

  @override
  Widget build(BuildContext context) {
    final f = model.filters;
    final up = model.upcoming.where((s) => f.showAcademics || !s.academicsOnly).toList();
    final lb = model.meta.letterboxd.connected;
    return ColoredBox(
      color: AppColors.bg,
      child: SingleChildScrollView(
        controller: controller,
        physics: full ? const ClampingScrollPhysics() : const NeverScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Section(
              index: 0,
              revealed: revealed,
              maxReveal: maxReveal,
              height: kSheetSections[0],
              label: const Row(
                children: [
                  Expanded(child: MonoText('Orden')),
                  SizedBox(width: 16),
                  Expanded(child: MonoText('Versión')),
                ],
              ),
              trailing: model.active.isEmpty
                  ? null
                  : _MonoButton('Restablecer', onTap: () => model.setFilters(f.cleared())),
              child: _SortAndVersion(model: model, sessions: up),
            ),
            _Section(
              index: 1,
              revealed: revealed,
              maxReveal: maxReveal,
              height: kSheetSections[1],
              label: const MonoText('Día'),
              trailing: MonoText(_whenSummary(f), color: AppColors.dim),
              child: _Days(model: model),
            ),
            _Section(
              index: 2,
              revealed: revealed,
              maxReveal: maxReveal,
              height: kSheetSections[2],
              label: const MonoText('Franja'),
              trailing: MonoText(
                f.bands.isEmpty ? 'Todo el día' : TimeBand.values.where(f.bands.contains).map(bandLabel).join(' · '),
                color: AppColors.dim,
              ),
              child: _Bands(model: model),
            ),
            _Section(
              index: 3,
              revealed: revealed,
              maxReveal: maxReveal,
              height: kSheetSections[3],
              label: const MonoText('Pase'),
              trailing: MonoText(_passSummary(f), color: AppColors.dim),
              child: _Passes(model: model, sessions: up),
            ),
            // Con Letterboxd conectado, la watchlist, las vistas y los académicos suben por
            // encima de los cines; sin él, los académicos siguen abajo, en «Más».
            if (lb)
              _Section(
                index: 4,
                revealed: revealed,
                maxReveal: maxReveal,
                label: const MonoText('Qué mostrar'),
                trailing: MonoText(_showSummary(f), color: AppColors.dim),
                child: _Toggles(model: model),
              ),
            _Section(
              index: lb ? 5 : 4,
              revealed: revealed,
              maxReveal: maxReveal,
              label: const MonoText('Cines'),
              trailing: _CinemaActions(model: model),
              child: _Cinemas(model: model),
            ),
            _Section(
              index: lb ? 6 : 5,
              revealed: revealed,
              maxReveal: maxReveal,
              bottom: 26,
              label: const MonoText('Más'),
              trailing: MonoText(lb ? 'Precio' : 'Académicos · precio', color: AppColors.dim),
              child: _More(model: model, withToggles: !lb),
            ),
          ],
        ),
      ),
    );
  }

  static String _whenSummary(FilterState f) => switch (f.when) {
    WhenFilter.all => 'Todo',
    WhenFilter.date => f.date == null ? 'Un día' : capitalize(fmtDate(f.date!)),
    WhenFilter.weekend => 'Este fin de semana',
    _ => whenLabel(f.when),
  };

  static String _showSummary(FilterState f) {
    final parts = [
      if (f.onlyWatchlist) 'mi watchlist',
      if (f.hideWatched) 'sin vistas',
      if (f.showAcademics) 'con académicos',
    ];
    return parts.isEmpty ? 'Todo' : capitalize(parts.join(' · '));
  }

  static String _passSummary(FilterState f) {
    final parts = [if (f.onlySpecial) 'solo especiales', ...sortTags(f.tags)];
    return parts.isEmpty ? 'Cualquiera' : parts.join(' · ');
  }
}

/// Una sección: filete arriba, rótulo con su valor a la derecha (lo que se ve como vista
/// previa antes de llegar a ella) y el contenido, que se despliega al destaparla.
class _Section extends StatelessWidget {
  const _Section({
    required this.index,
    required this.revealed,
    required this.maxReveal,
    required this.label,
    required this.child,
    this.trailing,
    this.height,
    this.bottom = 14,
  });

  final int index;
  final ValueListenable<double> revealed;
  final double maxReveal;
  final Widget label;
  final Widget? trailing;
  final Widget child;
  final double? height;
  final double bottom;

  double _opacity(double rev) => math.max(_byStep(rev), ((rev - maxReveal) / 60 + 1).clamp(0.0, 1.0));

  double _byStep(double rev) {
    var cum = 0.0;
    for (var i = 0; i < index && i < kSheetSections.length; i++) {
      cum += kSheetSections[i];
    }
    if (index < kSheetSections.length) {
      return ((rev - cum - 44) / (kSheetSections[index] * 0.4)).clamp(0.0, 1.0);
    }
    return ((rev - cum - 44) / 40).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // El resumen cede antes que el rótulo: como mucho, el 60 % de la fila, y encoge si no cabe.
        LayoutBuilder(
          builder: (context, c) => SizedBox(
            height: _labelH,
            child: Row(
              children: [
                Expanded(child: label),
                if (trailing != null) ...[
                  const SizedBox(width: 12),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: c.maxWidth * 0.6),
                    child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: trailing!),
                  ),
                ],
              ],
            ),
          ),
        ),
        ValueListenableBuilder<double>(
          valueListenable: revealed,
          builder: (context, rev, child) {
            final o = _opacity(rev);
            return Opacity(
              opacity: o,
              child: Transform.translate(
                offset: Offset(0, (1 - o) * 14),
                child: IgnorePointer(ignoring: o < 0.5, child: child),
              ),
            );
          },
          // Mientras aparece solo cambian la opacidad y el desplazamiento: el contenido
          // (chips, cines…) se pinta una vez y no en cada fotograma.
          child: RepaintBoundary(child: child),
        ),
      ],
    );
    return Container(
      height: height,
      decoration: const BoxDecoration(border: Border(top: hairline)),
      padding: EdgeInsets.fromLTRB(16, 0, 16, height == null ? bottom : 0),
      clipBehavior: height == null ? Clip.none : Clip.hardEdge,
      child: height == null
          ? body
          : OverflowBox(alignment: Alignment.topCenter, maxHeight: double.infinity, child: body),
    );
  }
}

class _MonoButton extends StatelessWidget {
  const _MonoButton(this.text, {required this.onTap});
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      child: SizedBox(
        height: _labelH,
        child: Padding(
          padding: const EdgeInsets.only(left: 14),
          child: Center(widthFactor: 1, child: MonoText(text)),
        ),
      ),
    );
  }
}

/// Fila de lista de la hoja: un punto amarillo delante si está elegida.
class _Li extends StatelessWidget {
  const _Li(this.text, {required this.on, required this.onTap, this.available = true, this.count, this.struck = false});

  final String text;
  final bool on;
  final bool available;
  final bool struck;
  final String? count;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = on
        ? AppColors.amber
        : !available || struck
        ? AppColors.dim
        : AppColors.option;
    return Pressable(
      selected: on,
      onTap: available ? onTap : null,
      child: SizedBox(
        height: _rowH,
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: on ? 6 : 0,
              height: 6,
              margin: EdgeInsets.only(right: on ? 8 : 0),
              decoration: const BoxDecoration(color: AppColors.amber, shape: BoxShape.circle),
            ),
            Expanded(
              child: Text(
                text.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15),
                style: AppType.tight(
                  15,
                  weight: 600,
                  tracking: -0.005,
                  color: color,
                  height: 1.1,
                ).copyWith(decoration: struck ? TextDecoration.lineThrough : null, decorationColor: AppColors.dim),
              ),
            ),
            if (count != null) MonoText(count!, color: AppColors.dim),
          ],
        ),
      ),
    );
  }
}

/// Opción en línea (días rápidos, etiquetas, precio).
class _Op extends StatelessWidget {
  const _Op(this.text, {required this.on, required this.onTap});

  final String text;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      selected: on,
      onTap: onTap,
      child: SizedBox(
        height: _rowH,
        child: Center(
          widthFactor: 1,
          child: Text(
            text.toUpperCase(),
            maxLines: 1,
            textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15),
            style: AppType.tight(
              14,
              weight: 600,
              tracking: -0.005,
              height: 1.1,
              color: on ? AppColors.amber : AppColors.option,
            ),
          ),
        ),
      ),
    );
  }
}

class _OpRow extends StatelessWidget {
  const _OpRow({required this.children, this.scroll = false});
  final List<Widget> children;
  final bool scroll;

  @override
  Widget build(BuildContext context) {
    if (scroll) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(width: 15), children[i]],
          ],
        ),
      );
    }
    return Wrap(spacing: 15, children: children);
  }
}

// ───────────────────────── Orden y versión ─────────────────────────

class _SortAndVersion extends StatelessWidget {
  const _SortAndVersion({required this.model, required this.sessions});
  final AppModel model;
  final List sessions;

  @override
  Widget build(BuildContext context) {
    final f = model.filters;
    final counts = <VersionFilter, int>{};
    for (final s in model.upcoming) {
      final v = versionOf(s);
      counts[v] = (counts[v] ?? 0) + 1;
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            children: [
              for (final s in CatalogSort.values)
                _Li(
                  sortLabel(s),
                  on: f.sort == s,
                  onTap: () => model.setFilters(f.copyWith(sort: s)),
                ),
            ],
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            children: [
              for (final v in VersionFilter.values)
                _Li(
                  versionFilterLabel(v),
                  on: f.versions.contains(v),
                  available: (counts[v] ?? 0) > 0 || f.versions.contains(v),
                  onTap: () => model.setFilters(f.copyWith(versions: _toggle(f.versions, v))),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

// ───────────────────────── Día ─────────────────────────

const _letters = ['L', 'M', 'X', 'J', 'V', 'S', 'D'];

class _Days extends StatelessWidget {
  const _Days({required this.model});
  final AppModel model;

  @override
  Widget build(BuildContext context) {
    final f = model.filters;
    final now = model.now;
    final today = dayOf(now);
    final withSessions = {for (final s in model.upcoming) dayOf(s.start)};
    final range = f.when == WhenFilter.all || f.when == WhenFilter.date ? null : whenRange(f, now);
    const quick = [WhenFilter.all, WhenFilter.today, WhenFilter.tomorrow, WhenFilter.weekend, WhenFilter.next7];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _OpRow(
          scroll: true,
          children: [
            for (final w in quick)
              _Op(
                w == WhenFilter.next7 ? '7 días' : whenLabel(w),
                on: f.when == w,
                onTap: () => model.setFilters(f.copyWith(when: w, date: null)),
              ),
          ],
        ),
        const SizedBox(height: 2),
        Transform.translate(
          offset: const Offset(-6, 0),
          child: SizedBox(
            height: 56,
            child: Row(
              children: [
                for (var i = 0; i < 9; i++)
                  Expanded(
                    child: Builder(
                      builder: (context) {
                        final d = addDays(today, i);
                        final on = f.when == WhenFilter.date && f.date == d;
                        final inRange = !on && range != null && !d.isBefore(range.$1) && d.isBefore(range.$2);
                        final has = withSessions.contains(d);
                        final color = on
                            ? AppColors.amber
                            : inRange
                            ? AppColors.cream
                            : has
                            ? AppColors.option
                            : AppColors.dim;
                        return Pressable(
                          selected: on,
                          label: capitalize(fmtDate(d)),
                          onTap: () => model.setFilters(
                            on
                                ? f.copyWith(when: WhenFilter.all, date: null)
                                : f.copyWith(when: WhenFilter.date, date: d),
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                MonoText(
                                  _letters[d.weekday - 1],
                                  color: on
                                      ? AppColors.amber
                                      : has
                                      ? AppColors.muted
                                      : AppColors.dim,
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  '${d.day}',
                                  textScaler: TextScaler.noScaling,
                                  style: AppType.tight(21, weight: 600, tracking: -0.03, color: color),
                                ),
                                const SizedBox(height: 5),
                                AnimatedScale(
                                  scale: on || inRange ? 1 : 0,
                                  duration: const Duration(milliseconds: 200),
                                  child: Container(
                                    width: 14,
                                    height: 2,
                                    color: on ? AppColors.amber : AppColors.cream,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ───────────────────────── Franja ─────────────────────────

class _Bands extends StatelessWidget {
  const _Bands({required this.model});
  final AppModel model;

  @override
  Widget build(BuildContext context) {
    final f = model.filters;
    return Row(
      children: [
        for (final b in TimeBand.values)
          Expanded(
            child: Pressable(
              selected: f.bands.contains(b),
              onTap: () => model.setFilters(f.copyWith(bands: _toggle(f.bands, b))),
              child: SizedBox(
                height: 52,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        bandLabel(b).toUpperCase(),
                        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15),
                        style: AppType.tight(
                          17,
                          weight: 600,
                          tracking: -0.015,
                          color: f.bands.contains(b) ? AppColors.amber : AppColors.option,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        bandHint(b),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textScaler: TextScaler.noScaling,
                        style: AppType.label(10, color: AppColors.dim, tracking: 0.02),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

// ───────────────────────── Pase ─────────────────────────

class _Passes extends StatelessWidget {
  const _Passes({required this.model, required this.sessions});
  final AppModel model;
  final List sessions;

  @override
  Widget build(BuildContext context) {
    final f = model.filters;
    final counts = <String, int>{};
    var special = 0;
    for (final s in model.upcoming) {
      if (!f.showAcademics && s.academicsOnly) continue;
      if (s.isSpecial) special++;
      for (final t in s.tags) {
        counts[t] = (counts[t] ?? 0) + 1;
      }
    }
    final tags = sortTags({...counts.keys, ...f.tags});
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Li(
          'Solo pases especiales',
          on: f.onlySpecial,
          count: '$special',
          onTap: () => model.setFilters(f.copyWith(onlySpecial: !f.onlySpecial)),
        ),
        _OpRow(
          children: [
            for (final t in tags)
              _Op(
                t,
                on: f.tags.contains(t),
                onTap: () => model.setFilters(f.copyWith(tags: _toggle(f.tags, t))),
              ),
          ],
        ),
      ],
    );
  }
}

// ───────────────────────── Cines ─────────────────────────

class _CinemaActions extends StatelessWidget {
  const _CinemaActions({required this.model});
  final AppModel model;

  @override
  Widget build(BuildContext context) {
    final f = model.filters;
    final all = model.cinemas;
    final off = f.excludedCinemas.intersection(all.toSet());
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        MonoText(
          off.isEmpty ? 'Todos (${all.length})' : '${all.length - off.length} de ${all.length}',
          color: AppColors.dim,
        ),
        _MonoButton('Todos', onTap: () => model.setFilters(f.copyWith(excludedCinemas: const {}))),
        _MonoButton('Ninguno', onTap: () => model.setFilters(f.copyWith(excludedCinemas: all.toSet()))),
      ],
    );
  }
}

class _Cinemas extends StatelessWidget {
  const _Cinemas({required this.model});
  final AppModel model;

  @override
  Widget build(BuildContext context) {
    final f = model.filters;
    final groups = groupCinemas(model.cinemas);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final g in groups.entries) ...[
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 2),
            child: MonoText(cinemaGroupLabel(g.key), color: AppColors.dim),
          ),
          for (final c in g.value)
            _Li(
              c,
              on: false,
              struck: f.excludedCinemas.contains(c),
              onTap: () => model.setFilters(f.copyWith(excludedCinemas: _toggle(f.excludedCinemas, c))),
            ),
        ],
      ],
    );
  }
}

// ───────────────────────── Más ─────────────────────────

/// Watchlist y vistas de Letterboxd (si está conectado) y pases de académicos.
class _Toggles extends StatelessWidget {
  const _Toggles({required this.model});
  final AppModel model;

  @override
  Widget build(BuildContext context) {
    final f = model.filters;
    final academics = model.upcoming.where((s) => s.academicsOnly).length;
    final lb = model.meta.letterboxd.connected;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (lb) ...[
          _Li(
            'Solo mi watchlist de Letterboxd',
            on: f.onlyWatchlist,
            count: '${model.watchlistFilmCount}',
            onTap: () => model.setFilters(f.copyWith(onlyWatchlist: !f.onlyWatchlist)),
          ),
          _Li(
            'Ocultar las que ya he visto',
            on: f.hideWatched,
            count: '${model.watchedFilmCount}',
            onTap: () => model.setFilters(f.copyWith(hideWatched: !f.hideWatched)),
          ),
        ],
        _Li(
          'Pases solo para académicos',
          on: f.showAcademics,
          count: '$academics',
          onTap: () => model.setFilters(f.copyWith(showAcademics: !f.showAcademics)),
        ),
      ],
    );
  }
}

class _More extends StatelessWidget {
  const _More({required this.model, this.withToggles = true});
  final AppModel model;

  /// Si van aquí los interruptores (académicos y, si hay Letterboxd, watchlist y vistas).
  /// Con Letterboxd conectado van en su propia sección, encima de los cines.
  final bool withToggles;

  static const _prices = <(double?, String)>[
    (null, 'Sin límite'),
    (0, 'Gratis'),
    (5, 'Hasta 5 €'),
    (6, '6 €'),
    (8, '8 €'),
  ];

  @override
  Widget build(BuildContext context) {
    final f = model.filters;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (withToggles) ...[
          _Toggles(model: model),
          const SizedBox(height: 14),
        ],
        const MonoText('Precio máximo'),
        const SizedBox(height: 6),
        _OpRow(
          children: [
            for (final (p, label) in _prices)
              _Op(
                label,
                on: f.maxPrice == p,
                onTap: () => model.setFilters(f.copyWith(maxPrice: p)),
              ),
          ],
        ),
        const SizedBox(height: 8),
        const MonoText('Los pases sin precio publicado se muestran siempre.', color: AppColors.dim, maxLines: 2),
      ],
    );
  }
}
