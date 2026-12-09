import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/model.dart';
import '../../data/ticket_reader.dart';
import '../app_model.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/glyphs.dart';
import 'ticket_screen.dart';

/// «Revisa la entrada»: la película y el pase vienen de la ficha; la sala, las butacas
/// y cuántas entradas son se escriben a mano si no se han podido leer de la entrada.
class TicketEditScreen extends StatefulWidget {
  const TicketEditScreen({
    super.key,
    required this.model,
    required this.title,
    required this.session,
    required this.bytes,
    required this.fileName,
    this.read,
    this.image = false,
    this.found = false,
  });

  final AppModel model;

  /// Título de la película, como sale en la cartelera.
  final String title;

  /// Lo leído de la entrada (PDF): rellena la sala, las butacas y cuántas son.
  final TicketRead? read;

  /// La entrada es una imagen: lo leído puede traer algún error, se avisa de que se repase.
  final bool image;

  /// El pase lo ha encontrado la app en la cartelera (no viene de una ficha).
  final bool found;
  final Session session;
  final Uint8List bytes;
  final String fileName;

  @override
  State<TicketEditScreen> createState() => _TicketEditScreenState();
}

class _TicketEditScreenState extends State<TicketEditScreen> {
  late final _room = TextEditingController(
    text: widget.read?.room ?? widget.session.room?.trim() ?? '',
  );
  late final _seats = TextEditingController(text: widget.read?.seats ?? '');
  late final _count = TextEditingController(text: '${widget.read?.count ?? 1}');
  bool _saving = false;

  @override
  void dispose() {
    _room.dispose();
    _seats.dispose();
    _count.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      final t = await widget.model.tickets.add(
        session: widget.session,
        title: widget.title,
        bytes: widget.bytes,
        fileName: widget.fileName,
        room: _room.text,
        seats: _seats.text,
        count: int.tryParse(_count.text.trim()) ?? 1,
      );
      HapticFeedback.lightImpact();
      navigator.pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => TicketScreen(model: widget.model, ticketId: t.id),
        ),
      );
    } catch (_) {
      if (mounted) setState(() => _saving = false);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('No se ha podido guardar la entrada')),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final s = widget.session;
    final now = widget.model.now;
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
                  child: Text(
                    'REVISA LA ENTRADA',
                    style: AppType.tight(22, weight: 600, tracking: -0.025),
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
              padding: EdgeInsets.zero,
              children: [
                Container(
                  decoration: const BoxDecoration(
                    border: Border(bottom: hairline),
                  ),
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      MonoText(
                        widget.found
                            ? 'Pase encontrado en la cartelera'
                            : 'Enlazada con este pase',
                        color: AppColors.amber,
                      ),
                      const SizedBox(height: 7),
                      Text(
                        widget.title.toUpperCase(),
                        style: AppType.tight(
                          24,
                          weight: 600,
                          tracking: -0.025,
                          height: 0.95,
                        ),
                      ),
                      const SizedBox(height: 7),
                      MonoText(
                        [
                          '${fmtDayShort(s.start, now)} ${fmtTime(s.start)}',
                          s.cinema,
                          ?versionLabel(s.version),
                        ].join(' · '),
                        maxLines: 2,
                      ),
                    ],
                  ),
                ),
                Container(
                  decoration: const BoxDecoration(
                    border: Border(bottom: hairline),
                  ),
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  child: MonoText(
                    widget.read == null || widget.read!.isEmpty
                        ? 'Escribe la sala y las butacas tal como salen en la entrada.'
                        : (widget.image
                              ? 'Leído de la imagen. Puede haber algún error: repasa los datos.'
                              : 'Leído del PDF. Revisa los datos y corrige lo que haga falta.'),
                    maxLines: 3,
                  ),
                ),
                _Field(
                  label: 'Sala',
                  controller: _room,
                  hint: 'Sala 2',
                  read: widget.read?.room != null,
                ),
                _Field(
                  label: 'Butacas',
                  controller: _seats,
                  hint: 'Fila 7 · 8 y 9',
                  read: widget.read?.seats != null,
                ),
                _Field(
                  label: 'Entradas',
                  controller: _count,
                  hint: '1',
                  number: true,
                  read: widget.read?.count != null,
                ),
                Container(
                  decoration: const BoxDecoration(
                    border: Border(bottom: hairline),
                  ),
                  constraints: const BoxConstraints(minHeight: 52),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      const SizedBox(width: 78, child: MonoText('Archivo')),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          widget.fileName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.body(15, weight: 500, height: 1.2),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Container(
            decoration: const BoxDecoration(border: Border(top: hairline)),
            padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + pad.bottom),
            child: Semantics(
              button: true,
              label: 'Guardar entrada',
              excludeSemantics: true,
              child: GestureDetector(
                onTap: _save,
                child: Container(
                  height: 56,
                  alignment: Alignment.center,
                  decoration: const ShapeDecoration(
                    color: AppColors.amber,
                    shape: StadiumBorder(),
                  ),
                  child: Text(
                    _saving ? 'GUARDANDO…' : 'GUARDAR ENTRADA',
                    textScaler: TextScaler.noScaling,
                    style: AppType.tight(
                      18,
                      weight: 700,
                      tracking: -0.02,
                      color: AppColors.onAmber,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.controller,
    required this.hint,
    this.number = false,
    this.read = false,
  });
  final String label;
  final TextEditingController controller;
  final String hint;
  final bool number;

  /// El valor viene leído de la entrada.
  final bool read;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(border: Border(bottom: hairline)),
      constraints: const BoxConstraints(minHeight: 52),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          SizedBox(width: 78, child: MonoText(label)),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: controller,
              keyboardType: number ? TextInputType.number : TextInputType.text,
              inputFormatters: number
                  ? [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(2),
                    ]
                  : null,
              textCapitalization: TextCapitalization.sentences,
              cursorColor: AppColors.amber,
              style: AppType.tight(
                17,
                weight: 600,
                tracking: -0.01,
                height: 1.2,
              ),
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: AppType.tight(
                  17,
                  weight: 500,
                  tracking: -0.01,
                  color: AppColors.dim,
                  height: 1.2,
                ),
                border: InputBorder.none,
                isDense: true,
                semanticCounterText: label,
              ),
            ),
          ),
          if (read) ...[const SizedBox(width: 10), const MonoText('Leído')],
        ],
      ),
    );
  }
}
