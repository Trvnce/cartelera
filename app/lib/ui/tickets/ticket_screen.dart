import 'package:barcode_widget/barcode_widget.dart';

import '../../data/ticket_pass.dart';
import '../../data/ticket_reader.dart';
import '../../data/ticket_calendar.dart';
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
import '../widgets/poster.dart';
import 'pdf417.dart';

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
    _findCodes();
  }

  /// Las entradas guardadas con una versión anterior no traen su código leído: se busca
  /// la primera vez que se abren y se guarda.
  Future<void> _findCodes() async {
    final store = widget.model.tickets;
    final t = store.byId(widget.ticketId);
    if (t == null || (t.codes != null && !(t.isPass && t.codes!.isEmpty))) return;
    try {
      final file = store.fileOf(t);
      if (file == null || !file.existsSync()) return;
      // Un pase de Wallet trae su código escrito: no hace falta buscarlo en una imagen.
      final codes = t.isPass
          ? [?readWalletPass(await file.readAsBytes())?.ticketCode]
          : await scanTicketCodes(await file.readAsBytes(), t.file);
      if (codes != null && store.byId(t.id) != null) {
        await store.setCodes(t.id, codes);
      }
    } catch (_) {}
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
        final codes = [
          for (final c in t.codes ?? const <TicketCode>[])
            if (c.drawable) c,
        ];
        final hasFile = file != null && file.existsSync();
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
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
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
                                  crossAxisAlignment:
                                      CrossAxisAlignment.baseline,
                                  textBaseline: TextBaseline.alphabetic,
                                  children: [
                                    Flexible(
                                      child: MonoText(
                                        t.isPast(now)
                                            ? fmtDate(t.start)
                                            : fmtDayShort(t.start, now),
                                        color: AppColors.amber,
                                      ),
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
                          if (t.poster != null &&
                              t.poster!.startsWith('http')) ...[
                            const SizedBox(width: 14),
                            SizedBox(
                              key: const ValueKey('ticket-poster'),
                              width: 76,
                              height: 108,
                              child: ColoredBox(
                                color: AppColors.surfaceHigh,
                                child: Poster(
                                  url: t.poster,
                                  title: t.title,
                                  cacheWidth: PosterSize.thumb.cache,
                                  tmdbWidth: PosterSize.thumb.tmdb,
                                  compact: true,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    // El código, solo y en grande: es lo que hay que enseñar en la puerta.
                    if (codes.isNotEmpty)
                      _Codes(key: const ValueKey('ticket-codes'), codes: codes, count: t.count)
                    else ...[
                      // Sin código leído, lo que se enseña es la entrada tal cual.
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: ColoredBox(
                            color: Colors.white,
                            child: Padding(
                              padding: const EdgeInsets.all(10),
                              child: !hasFile
                                  ? const _Missing()
                                  : t.isPass
                                  ? _Pass(file: file)
                                  : _Original(file: file, pdf: t.isPdf),
                            ),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                        child: MonoText(
                          t.isPass
                              ? 'Enseña el código en la puerta'
                              : 'Enseña el código en la puerta · toca la entrada para ampliarla',
                          maxLines: 2,
                        ),
                      ),
                    ],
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
                    // Con el código ya en grande, el archivo tal como llegó queda a un toque.
                    if (codes.isNotEmpty && hasFile)
                      _Row(
                        'Ver documento original',
                        key: const ValueKey('ticket-original'),
                        trailing: '→',
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            fullscreenDialog: true,
                            builder: (_) => _FullScreen(file: file, pdf: t.isPdf),
                          ),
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
                    if (TicketCalendar.supported && !t.isPast(model.now))
                      _Row(
                        'Añadir al calendario',
                        trailing: '→',
                        onTap: () async {
                          HapticFeedback.selectionClick();
                          final messenger = ScaffoldMessenger.of(context);
                          if (await TicketCalendar.add(t, model.upcoming)) return;
                          messenger
                            ..hideCurrentSnackBar()
                            ..showSnackBar(
                              const SnackBar(
                                content: Text('No se ha encontrado una app de calendario'),
                              ),
                            );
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
    super.key,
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
  const _Original({required this.file, required this.pdf, this.full = false});
  final File file;
  final bool pdf;

  /// A pantalla completa (ya dentro del visor que amplía).
  final bool full;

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
    if (full) return child;
    // Dentro de la lista no se amplía (pellizcar se pelea con el desplazamiento): al
    // tocarla se abre a pantalla completa, y allí sí.
    return Semantics(
      button: true,
      label: 'Ver la entrada a pantalla completa',
      child: GestureDetector(
        key: const ValueKey('ticket-original'),
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            fullscreenDialog: true,
            builder: (_) => _FullScreen(file: file, pdf: pdf),
          ),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: 48,
            minWidth: double.infinity,
          ),
          child: AbsorbPointer(child: child),
        ),
      ),
    );
  }
}

/// La entrada original a pantalla completa, sobre blanco: se amplía con dos dedos o con
/// un doble toque y se mueve con uno. Nada más se desplaza en esta pantalla, así que el
/// zoom no compite con nadie.
class _FullScreen extends StatefulWidget {
  const _FullScreen({required this.file, required this.pdf});
  final File file;
  final bool pdf;

  @override
  State<_FullScreen> createState() => _FullScreenState();
}

class _FullScreenState extends State<_FullScreen>
    with SingleTickerProviderStateMixin {
  final _view = TransformationController();
  late final _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );
  Animation<Matrix4>? _tween;
  Offset _tap = Offset.zero;

  @override
  void initState() {
    super.initState();
    _anim.addListener(() {
      if (_tween != null) _view.value = _tween!.value;
    });
  }

  @override
  void dispose() {
    _anim.dispose();
    _view.dispose();
    super.dispose();
  }

  /// Doble toque: amplía ×3 donde se ha tocado; otro, vuelve al tamaño entero.
  void _toggle() {
    final zoomed = _view.value.getMaxScaleOnAxis() > 1.05;
    final Matrix4 end;
    if (zoomed) {
      end = Matrix4.identity();
    } else {
      final at = _view.toScene(_tap);
      end = Matrix4.identity()
        ..translateByDouble(_tap.dx - at.dx * 3, _tap.dy - at.dy * 3, 0, 1)
        ..scaleByDouble(3, 3, 1, 1);
    }
    _tween = Matrix4Tween(
      begin: _view.value,
      end: end,
    ).animate(CurvedAnimation(parent: _anim, curve: Curves.easeOutCubic));
    _anim.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final width = MediaQuery.sizeOf(context).width;
    return Scaffold(
      backgroundColor: Colors.white,
      body: Stack(
        children: [
          Positioned.fill(
            top: pad.top,
            child: GestureDetector(
              onDoubleTapDown: (d) => _tap = d.localPosition,
              onDoubleTap: _toggle,
              child: InteractiveViewer(
                key: const ValueKey('ticket-zoom'),
                transformationController: _view,
                constrained: false,
                minScale: 1,
                maxScale: 8,
                child: SizedBox(
                  width: width,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(8, 56, 8, 24 + pad.bottom),
                    child: _Original(
                      file: widget.file,
                      pdf: widget.pdf,
                      full: true,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: pad.top + 4,
            right: 6,
            child: Semantics(
              button: true,
              label: 'Cerrar',
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.of(context).maybePop(),
                child: Container(
                  height: 40,
                  margin: const EdgeInsets.all(4),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  alignment: Alignment.center,
                  decoration: const ShapeDecoration(
                    color: Colors.black,
                    shape: StadiumBorder(),
                  ),
                  child: const MonoText('Cerrar', color: Colors.white),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// El dibujo de un código a partir de su contenido, en negro sobre blanco.
Barcode barcodeOf(String format) => switch (format) {
  // Filas más altas que las de serie (muy planas), como lo pinta Wallet; y siempre un
  // código que se pueda leer (ver `SafePdf417`).
  'pdf417' => const SafePdf417(),
  'aztec' => Barcode.aztec(),
  'datamatrix' => Barcode.dataMatrix(),
  'code128' => Barcode.code128(),
  'code39' => Barcode.code39(),
  'code93' => Barcode.code93(),
  'ean13' => Barcode.ean13(),
  'ean8' => Barcode.ean8(),
  'itf' => Barcode.itf(),
  'upca' => Barcode.upcA(),
  'upce' => Barcode.upcE(),
  'codabar' => Barcode.codabar(),
  _ => Barcode.qrCode(),
};

bool _squareCode(String format) =>
    format == 'qr' || format == 'aztec' || format == 'datamatrix';

/// Los códigos de la entrada, uno por pantalla (si el archivo trae varias entradas, se
/// pasa de uno a otro deslizando): solo así el lector de la puerta no se confunde.
class _Codes extends StatefulWidget {
  const _Codes({super.key, required this.codes, this.count = 1});
  final List<TicketCode> codes;

  /// Entradas que tiene el pase: un solo código puede valer para todas.
  final int count;

  @override
  State<_Codes> createState() => _CodesState();
}

class _CodesState extends State<_Codes> {
  final _pages = PageController();
  int _page = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final codes = widget.codes;
    final square = codes.any((c) => _squareCode(c.format));
    final shown = codes.length == 1 ? (codes.single.text ?? (codes.single.value.length <= 28 ? codes.single.value : null)) : null;
    final caption = codes.length > 1
        ? 'Entrada ${_page + 1} de ${codes.length} · desliza para ver la siguiente'
        : [
            widget.count > 1 ? 'Un código para las ${widget.count} entradas' : 'Enseña el código en la puerta',
            ?shown,
          ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: ColoredBox(
              color: Colors.white,
              // El mismo margen blanco arriba, abajo y a los lados del código.
              child: LayoutBuilder(
                builder: (context, box) {
                  final inner = box.maxWidth - 2 * _codeMargin;
                  final height =
                      (square ? inner : inner / 2.6) + 2 * _codeMargin;
                  return SizedBox(
                    height: height,
                    child: PageView.builder(
                      controller: _pages,
                      itemCount: codes.length,
                      onPageChanged: (i) => setState(() => _page = i),
                      itemBuilder: (context, i) {
                        final c = codes[i];
                        return Semantics(
                          label:
                              '${codeName(c.format)}${codes.length > 1 ? ' ${i + 1} de ${codes.length}' : ''}',
                          child: Padding(
                            padding: const EdgeInsets.all(_codeMargin),
                            child: Center(
                              child: AspectRatio(
                                aspectRatio: _squareCode(c.format) ? 1 : 2.6,
                                child: BarcodeWidget(
                                  barcode: barcodeOf(c.format),
                                  data: c.value,
                                  drawText: false,
                                  color: Colors.black,
                                  backgroundColor: Colors.white,
                                  errorBuilder: (_, _) => const _Missing(),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          child: MonoText(caption, maxLines: 2),
        ),
      ],
    );
  }
}

/// Margen blanco alrededor del código, igual por los cuatro lados.
const double _codeMargin = 28;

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
    final barcode = barcodeOf(pass.format);
    return Padding(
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
              style: AppType.body(
                14,
                weight: 600,
                height: 1.2,
              ).copyWith(color: Colors.black),
            ),
          ],
        ],
      ),
    );
  }
}
