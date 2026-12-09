import 'package:flutter/material.dart';

import '../../data/model.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/glyphs.dart';

/// Lo que se elige en «¿Cuál es tu película?»: un pase de la cartelera o guardar sin enlazar.
class TicketChoice {
  const TicketChoice.session(Session this.session);
  const TicketChoice.unlinked() : session = null;
  final Session? session;
}

/// «¿Cuál es tu película?»: cuando la entrada encaja con varios pases de la cartelera, se
/// enseñan para elegir; la última opción la guarda sin enlazar.
class TicketChooseScreen extends StatelessWidget {
  const TicketChooseScreen({
    super.key,
    required this.candidates,
    required this.now,
    this.readLine,
  });

  final List<Session> candidates;
  final DateTime now;

  /// Lo leído de la entrada, en una línea («MAR 15 DIC 20:30 · CINE DORÉ»).
  final String? readLine;

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            decoration: const BoxDecoration(border: Border(bottom: hairline)),
            padding: EdgeInsets.only(top: pad.top, left: 16, right: 6),
            height: pad.top + 56,
            child: Row(
              children: [
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '¿CUÁL ES TU PELÍCULA?',
                      style: AppType.tight(22, weight: 600, tracking: -0.025),
                    ),
                  ),
                ),
                Semantics(
                  button: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => Navigator.of(context).maybePop(),
                    child: const SizedBox(
                      height: 48,
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 10),
                        child: Center(
                          child: MonoText('Cancelar', color: AppColors.cream),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.only(bottom: pad.bottom + 16),
              children: [
                Container(
                  decoration: const BoxDecoration(
                    border: Border(bottom: hairline),
                  ),
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (readLine != null) ...[
                        MonoText(
                          'En la entrada: $readLine',
                          color: AppColors.amber,
                          maxLines: 2,
                        ),
                        const SizedBox(height: 6),
                      ],
                      const MonoText(
                        'Encaja con varios pases. Elige el tuyo.',
                        maxLines: 2,
                      ),
                    ],
                  ),
                ),
                for (final s in candidates)
                  _Row(
                    key: ValueKey(
                      'choose-${s.filmKey}-${s.cinema}-${s.start.toIso8601String()}',
                    ),
                    session: s,
                    now: now,
                    onTap: () =>
                        Navigator.of(context).pop(TicketChoice.session(s)),
                  ),
                Semantics(
                  button: true,
                  child: InkWell(
                    key: const ValueKey('choose-unlinked'),
                    onTap: () =>
                        Navigator.of(context)
                            .pop(const TicketChoice.unlinked()),
                    splashFactory: NoSplash.splashFactory,
                    highlightColor: const Color(0x14FFFFFF),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 64),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      decoration: const BoxDecoration(
                        border: Border(bottom: hairline),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            'NINGUNA DE ESTAS',
                            style: AppType.tight(
                              15,
                              weight: 600,
                              tracking: -0.01,
                            ),
                          ),
                          const SizedBox(height: 5),
                          const MonoText('Guardar la entrada sin enlazar'),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.session,
    required this.now,
    required this.onTap,
  });
  final Session session;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = session;
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15);
    final day = fmtDayShort(s.start, now);
    return Semantics(
      button: true,
      label: '${s.title}. $day ${fmtTime(s.start)}. ${s.cinema}',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        splashFactory: NoSplash.splashFactory,
        highlightColor: const Color(0x14FFFFFF),
        child: Container(
          constraints: const BoxConstraints(minHeight: 72),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: const BoxDecoration(border: Border(bottom: hairline)),
          child: Row(
            children: [
              SizedBox(
                width: 84,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MonoText(day, color: AppColors.amber),
                    const SizedBox(height: 6),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        fmtTime(s.start),
                        textScaler: scaler,
                        style: AppType.tight(
                          29,
                          weight: 600,
                          tracking: -0.035,
                          height: 0.85,
                        ),
                      ),
                    ),
                  ],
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
                      style: AppType.tight(
                        17,
                        weight: 600,
                        tracking: -0.02,
                        height: 1.0,
                      ),
                    ),
                    const SizedBox(height: 6),
                    MonoText(
                      [s.cinema, ?versionLabel(s.version)].join(' · '),
                      maxLines: 2,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
