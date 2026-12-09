import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/model.dart';
import '../../data/tickets.dart';
import '../app_model.dart';
import '../flight.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/glyphs.dart';
import 'ticket_edit_screen.dart';

/// Hoja «Entrada» de la ficha: un asa blanca sobre el pie que, al arrastrarla hacia
/// arriba (o al pulsar el + de la barra), destapa las secciones para añadir la entrada
/// de esta película. Mismo patrón que la hoja de filtros de Películas: asa con rótulos,
/// secciones con filete, rótulo pequeño con su resumen y opciones en texto.
class TicketDrawer extends StatefulWidget {
  const TicketDrawer({
    super.key,
    required this.model,
    required this.film,
    required this.preselected,
    required this.maxHeight,
  });

  final AppModel model;
  final Film film;

  /// Pase elegido en la ficha (si lo hay): la hoja lo trae ya marcado.
  final Session? preselected;

  /// Alto máximo de la hoja destapada.
  final double maxHeight;

  static const handleH = 44.0;

  @override
  State<TicketDrawer> createState() => TicketDrawerState();
}

class TicketDrawerState extends State<TicketDrawer>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  final _contentKey = GlobalKey();
  Session? _picked;
  bool _busy = false;

  bool get isOpen => _c.value > 0.5;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void open() {
    HapticFeedback.selectionClick();
    _c.animateTo(1, curve: Curves2.spring);
  }

  void close() => _c.animateTo(
    0,
    duration: const Duration(milliseconds: 260),
    curve: Curves.easeInCubic,
  );

  void toggle() => isOpen ? close() : open();

  double get _contentH =>
      (_contentKey.currentContext?.findRenderObject() as RenderBox?)
          ?.size
          .height ??
      widget.maxHeight;

  void _drag(DragUpdateDetails d) =>
      _c.value = (_c.value - d.delta.dy / _contentH).clamp(0.0, 1.0);

  void _dragEnd(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    final up = v.abs() > 250 ? v < 0 : _c.value > 0.4;
    up ? open() : close();
  }

  /// El pase para el que se añade la entrada: el marcado aquí, el elegido en la ficha o,
  /// si no hay ninguno, el próximo.
  Session get _session {
    final list = widget.film.sessions;
    final p = _picked ?? widget.preselected;
    if (p != null) {
      for (final s in list) {
        if (s.key == p.key) return s;
      }
    }
    return list.first;
  }

  Future<void> _pick({required bool gallery}) async {
    if (_busy) return;
    _busy = true;
    final session = _session;
    final film = widget.film;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      final f = gallery
          ? await FilePicker.pickFile(type: FileType.image)
          : await FilePicker.pickFile(
              type: FileType.custom,
              allowedExtensions: ticketExtensions,
            );
      if (f == null || !mounted) return;
      final bytes = await f.xFile.readAsBytes();
      if (!mounted) return;
      close();
      await navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => TicketEditScreen(
            model: widget.model,
            film: film,
            session: session,
            bytes: bytes,
            fileName: f.name,
          ),
        ),
      );
    } catch (_) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('No se ha podido abrir ese archivo')),
        );
    } finally {
      _busy = false;
    }
  }

  String _passLabel(Session s, DateTime now) =>
      '${fmtDayShort(s.start, now)} ${fmtTime(s.start)} · ${s.cinema}';

  @override
  Widget build(BuildContext context) {
    final now = widget.model.now;
    final sessions = widget.film.sessions;
    final current = _session;
    final content = ColoredBox(
      color: AppColors.bg,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: widget.maxHeight),
        child: SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          child: Column(
            key: _contentKey,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              SheetSection(
                label: 'Película',
                trailing: 'Enlazada desde la ficha',
                child: SheetRow(widget.film.title, on: true, onTap: null),
              ),
              SheetSection(
                label: 'Pase',
                trailing: plural(sessions.length, 'pase', 'pases'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final s in sessions)
                      SheetRow(
                        _passLabel(s, now),
                        on: s.key == current.key,
                        count: widget.model.tickets.forSession(s) != null
                            ? 'Con entrada'
                            : null,
                        onTap: () => setState(() => _picked = s),
                      ),
                  ],
                ),
              ),
              SheetSection(
                label: 'Subir',
                trailing: 'El original, tal cual',
                bottom: 18,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SheetRow(
                      'Elegir archivo',
                      on: false,
                      count: 'PDF · imagen',
                      onTap: () => _pick(gallery: false),
                    ),
                    SheetRow(
                      'Elegir de la galería',
                      on: false,
                      count: 'Captura',
                      onTap: () => _pick(gallery: true),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          label: 'Asa. Arrastra hacia arriba para añadir tu entrada de esta película',
          excludeSemantics: true,
          onTap: toggle,
          child: GestureDetector(
            key: const ValueKey('ticket-handle'),
            behavior: HitTestBehavior.opaque,
            onVerticalDragUpdate: _drag,
            onVerticalDragEnd: _dragEnd,
            onTap: toggle,
            child: SizedBox(
              height: TicketDrawer.handleH,
              child: AnimatedBuilder(
                animation: _c,
                builder: (context, _) {
                  final t = _c.value.clamp(0.0, 1.0);
                  return Stack(
                    children: [
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                const Color(0x00000000),
                                Color.fromRGBO(0, 0, 0, 0.55 + 0.35 * t),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 9,
                        child: Center(
                          child: Container(
                            width: 80,
                            height: 4,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(2),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x40000000),
                                  spreadRadius: 1,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 16,
                        bottom: 6,
                        child: Opacity(
                          opacity: (t * 4).clamp(0.0, 1.0),
                          child: const MonoText('Entrada', color: Colors.white),
                        ),
                      ),
                      Positioned(
                        right: 16,
                        bottom: 6,
                        child: Opacity(
                          opacity: (t * 4).clamp(0.0, 1.0),
                          child: const MonoText('Añadir', color: Colors.white),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
        AnimatedBuilder(
          animation: _c,
          builder: (context, child) => ClipRect(
            child: Align(
              alignment: Alignment.topCenter,
              heightFactor: _c.value.clamp(0.0, 1.0),
              child: IgnorePointer(ignoring: _c.value < 0.5, child: child),
            ),
          ),
          child: content,
        ),
      ],
    );
  }
}

/// Sección de la hoja: filete arriba, rótulo pequeño a la izquierda y su resumen a la
/// derecha, como las de la hoja de filtros.
class SheetSection extends StatelessWidget {
  const SheetSection({
    super.key,
    required this.label,
    required this.child,
    this.trailing,
    this.bottom = 10,
  });
  final String label;
  final String? trailing;
  final Widget child;
  final double bottom;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(border: Border(top: hairline)),
      padding: EdgeInsets.fromLTRB(16, 14, 16, bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(child: MonoText(label)),
              if (trailing != null) ...[
                const SizedBox(width: 12),
                MonoText(trailing!, color: AppColors.dim),
              ],
            ],
          ),
          const SizedBox(height: 6),
          child,
        ],
      ),
    );
  }
}

/// Fila de la hoja: texto en mayúsculas y un punto amarillo delante si está elegida.
class SheetRow extends StatelessWidget {
  const SheetRow(
    this.text, {
    super.key,
    required this.on,
    required this.onTap,
    this.count,
  });
  final String text;
  final bool on;
  final String? count;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: onTap != null,
      selected: on,
      child: InkWell(
        onTap: onTap,
        splashFactory: NoSplash.splashFactory,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 36),
          child: Row(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: on ? 6 : 0,
                height: 6,
                margin: EdgeInsets.only(right: on ? 8 : 0),
                decoration: const BoxDecoration(
                  color: AppColors.amber,
                  shape: BoxShape.circle,
                ),
              ),
              Expanded(
                child: Text(
                  text.toUpperCase(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textScaler: MediaQuery.textScalerOf(context)
                      .clamp(maxScaleFactor: 1.15),
                  style: AppType.tight(
                    15,
                    weight: 600,
                    tracking: -0.005,
                    color: on ? AppColors.amber : AppColors.option,
                    height: 1.1,
                  ),
                ),
              ),
              if (count != null) ...[
                const SizedBox(width: 10),
                MonoText(count!, color: AppColors.dim),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
