import 'package:barcode_widget/barcode_widget.dart';

import '../../data/ticket_pass.dart';
import '../../data/ticket_reminder.dart';

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:screen_brightness/screen_brightness.dart';

import '../../data/tickets.dart';
import '../app_model.dart';
import '../format.dart';
import '../screens/film_screen.dart';
import '../theme.dart';
import '../widgets/glyphs.dart';

/// Una entrada guardada: la película, el día y la hora en grande y, en una tarjeta
/// blanca, el archivo original con su código tal cual lo emitió el cine (nunca
/// invertido ni redibujado: así lo lee cualquier lector de la puerta). Al abrirla, el
/// brillo de la pantalla sube al máximo y vuelve a su sitio al salir.
class TicketScreen extends StatefulWidget {
  const TicketScreen({
    super.key,
    required this.model,
    required this.ticketId,
    this.linkToFilm = true,
  });

  final AppModel model;
  final String ticketId;

  /// Enseña «Ver la película en la cartelera» (no cuando ya se viene de su ficha).
  final bool linkToFilm;

  @override
  State<TicketScreen> createState() => _TicketScreenState();
}

class _TicketScreenState extends State<TicketScreen> {
  @override
  void initState() {
    super.initState();
    _brightness(1);
  }

  @override
  void dispose() {
    _brightness(null);
    super.dispose();
  }

  /// Brillo al máximo mientras se enseña la entrada; `null` lo devuelve al del sistema.
  static Future<void> _brightness(double? v) async {
    try {
      final b = ScreenBrightness.instance;
      v == null
          ? await b.resetApplicationScreenBrightness()
          : await b.setApplicationScreenBrightness(v);
    } catch (_) {
      // Plataforma sin control de brillo: se queda como esté.
    }
  }

  Future<void> _delete(Ticket t) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog.adaptive(
        title: const Text('¿Borrar esta entrada?'),
        content: const Text(
          'Se borra también la copia del archivo guardada en la app.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Borrar'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final navigator = Navigator.of(context);
    await widget.model.tickets.remove(t.id);
    navigator.maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final pad = MediaQuery.paddingOf(context);
    return ListenableBuilder(
      listenable: model.tickets,
      builder: (context, _) {
        final t = model.tickets.byId(widget.ticketId);
        if (t == null) {
          return const Scaffold(
            backgroundColor: AppColors.bg,
            body: SizedBox.shrink(),
          );
        }
        final now = model.now;
        final file = model.tickets.fileOf(t);
        final inCartelera = model.sessionsOfFilm(t.filmKey).isNotEmpty;
        final cells = [
          if (t.room != null) ('Sala', t.room!),
          if (t.seats != null) ('Butacas', t.seats!),
          ('Entradas', '${t.count}'),
          if (versionLabel(t.version) != null)
            ('Versión', versionLabel(t.version)!),
        ];
        return Scaffold(
          backgroundColor: AppColors.bg,
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                decoration: const BoxDecoration(
                  border: Border(bottom: hairline),
                ),
                padding: EdgeInsets.only(top: pad.top, left: 6),
                height: pad.top + 56,
                child: Row(
                  children: [
                    Semantics(
                      button: true,
                      label: 'Atrás',
                      excludeSemantics: true,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => Navigator.of(context).maybePop(),
                        child: const SizedBox(
                          width: 48,
                          height: 48,
                          child: Center(
                            child: GlyphIcon(
                              Glyph.chevronLeft,
                              size: 18,
                              stroke: 1.9,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const Expanded(
                      child: MonoText('Mi entrada', color: AppColors.cream),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.only(bottom: 24 + pad.bottom),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            t.title.toUpperCase(),
                            textScaler: MediaQuery.textScalerOf(context)
                                .clamp(maxScaleFactor: 1.15),
                            style: AppType.tight(
                              32,
                              weight: 600,
                              tracking: -0.03,
                              height: 0.95,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              MonoText(
                                t.isPast(now)
                                    ? fmtDate(t.start)
                                    : fmtDayShort(t.start, now),
                                color: AppColors.amber,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                fmtTime(t.start),
                                textScaler: TextScaler.noScaling,
                                style: AppType.tight(
                                  44,
                                  weight: 600,
                                  tracking: -0.04,
                                  height: 0.85,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 9),
                          MonoText(
                            [
                              if (t.cinema.isNotEmpty) t.cinema,
                              ?t.room,
                            ].join(' · '),
                            maxLines: 2,
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: ColoredBox(
                          color: Colors.white,
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: file == null || !file.existsSync()
                                ? const _Missing()
                                : t.isPass
                                ? _Pass(file: file)
                                : _Original(file: file, pdf: t.isPdf),
                          ),
                        ),
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.fromLTRB(16, 10, 16, 16),
                      child: MonoText(
                        'Enseña el código en la puerta · pellizca para ampliar',
                        maxLines: 2,
                      ),
                    ),
                    Container(
                      decoration: const BoxDecoration(
                        border: Border(top: hairline, bottom: hairline),
                      ),
                      child: Wrap(
                        children: [
                          for (final c in cells)
                            FractionallySizedBox(
                              widthFactor: 0.5,
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  11,
                                  16,
                                  11,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    MonoText(c.$1),
                                    const SizedBox(height: 6),
                                    Text(
                                      c.$2,
                                      style: AppType.tight(
                                        20,
                                        weight: 600,
                                        tracking: -0.02,
                                        height: 1.05,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (TicketReminders.supported && !t.isPast(model.now))
                      _Row(
                        'Avisarme antes del pase',
                        trailing: t.remind ? 'SÍ' : 'NO',
                        onTap: () async {
                          HapticFeedback.selectionClick();
                          if (!t.remind) await model.askTicketReminders();
                          await model.tickets.setRemind(t.id, !t.remind);
                        },
                      ),
                    if (widget.linkToFilm && inCartelera)
                      _Row(
                        'Ver la película en la cartelera',
                        trailing: '→',
                        onTap: () => Navigator.of(context).push(
                          FilmScreen.route(model: model, filmKey: t.filmKey),
                        ),
                      ),
                    _Row(
                      'Borrar entrada',
                      color: AppColors.error,
                      onTap: () => _delete(t),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(
    this.text, {
    required this.onTap,
    this.trailing,
    this.color = AppColors.cream,
  });
  final String text;
  final String? trailing;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        splashFactory: NoSplash.splashFactory,
        highlightColor: const Color(0x14FFFFFF),
        child: Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: const BoxDecoration(border: Border(bottom: hairline)),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  text,
                  style: AppType.tight(
                    17,
                    weight: 600,
                    tracking: -0.01,
                    color: color,
                    height: 1.2,
                  ),
                ),
              ),
              if (trailing != null) MonoText(trailing!, color: AppColors.amber),
            ],
          ),
        ),
      ),
    );
  }
}

class _Missing extends StatelessWidget {
  const _Missing();

  @override
  Widget build(BuildContext context) => const SizedBox(
    height: 160,
    child: Center(
      child: Text(
        'No se encuentra el archivo de esta entrada',
        style: TextStyle(color: Colors.black87, fontSize: 14),
      ),
    ),
  );
}

/// El archivo original sobre blanco, ampliable con dos dedos: la imagen tal cual o las
/// páginas del PDF una debajo de otra.
class _Original extends StatelessWidget {
  const _Original({required this.file, required this.pdf});
  final File file;
  final bool pdf;

  @override
  Widget build(BuildContext context) {
    final Widget child;
    if (!pdf) {
      child = Image.file(
        file,
        fit: BoxFit.fitWidth,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => const _Missing(),
      );
    } else {
      child = PdfDocumentViewBuilder.file(
        file.path,
        loadingBuilder: (_) => const SizedBox(height: 240),
        errorBuilder: (_, _, _) => const _Missing(),
        builder: (context, document) {
          if (document == null) return const SizedBox(height: 240);
          final pages = document.pages.length.clamp(1, 6);
          return Column(
            children: [
              for (var i = 1; i <= pages; i++)
                AspectRatio(
                  aspectRatio:
                      document.pages[i - 1].width /
                      document.pages[i - 1].height,
                  child: PdfPageView(
                    document: document,
                    pageNumber: i,
                    backgroundColor: Colors.white,
                  ),
                ),
            ],
          );
        },
      );
    }
    return InteractiveViewer(
      maxScale: 6,
      clipBehavior: Clip.hardEdge,
      child: child,
    );
  }
}

/// Un pase de Wallet: el código se pinta a partir de su contenido, en negro sobre blanco.
class _Pass extends StatefulWidget {
  const _Pass({required this.file});
  final File file;

  @override
  State<_Pass> createState() => _PassState();
}

class _PassState extends State<_Pass> {
  late final WalletPass? _pass = _read();

  WalletPass? _read() {
    try {
      return readWalletPass(widget.file.readAsBytesSync());
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final pass = _pass;
    final code = pass?.code;
    if (pass == null || code == null) return const _Missing();
    final square = pass.format == 'qr' || pass.format == 'aztec';
    final barcode = switch (pass.format) {
      'pdf417' => Barcode.pdf417(),
      'aztec' => Barcode.aztec(),
      'code128' => Barcode.code128(),
      _ => Barcode.qrCode(),
    };
    return InteractiveViewer(
      maxScale: 6,
      clipBehavior: Clip.hardEdge,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            AspectRatio(
              aspectRatio: square ? 1 : 2.6,
              child: BarcodeWidget(
                barcode: barcode,
                data: code,
                drawText: false,
                color: Colors.black,
                backgroundColor: Colors.white,
                errorBuilder: (_, _) => const _Missing(),
              ),
            ),
            if (pass.altText != null && pass.altText!.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                pass.altText!.trim(),
                textAlign: TextAlign.center,
                style: AppType.body(14, weight: 600, height: 1.2).copyWith(color: Colors.black),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
