import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/meta/tmdb.dart';
import '../../data/model.dart';
import '../../data/ticket_calendar.dart';
import '../../data/ticket_ocr.dart';
import '../../data/ticket_reader.dart';
import '../app_model.dart';
import '../format.dart';
import '../slide_route.dart';
import '../theme.dart';
import '../widgets/glyphs.dart';
import '../widgets/poster.dart';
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
    this.manual = false,
    this.found = false,
  });

  final AppModel model;

  /// Título de la película, como sale en la cartelera.
  final String title;

  /// Lo leído de la entrada (PDF): rellena la sala, las butacas y cuántas son.
  final TicketRead? read;

  /// La entrada es una imagen: lo leído puede traer algún error, se avisa de que se repase.
  final bool image;

  /// Sin enlazar: el pase no está en la cartelera y la película, el cine, el día y la hora
  /// se escriben a mano ([title] y [session] traen lo que se haya leído).
  final bool manual;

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
  late final _title = TextEditingController(text: widget.title);
  late final _cinema = TextEditingController(text: widget.session.cinema);
  late DateTime _start = widget.session.start;
  bool _saving = false;
  late bool _calendar = widget.model.ticketCalendar;

  /// La película elegida en TMDB (solo sin enlazar con la cartelera).
  TmdbHit? _hit;

  /// Lo que TMDB propone para el título escrito (o para lo leído de la entrada).
  List<TmdbHit> _hits = const [];
  bool _searching = false;
  Timer? _debounce;
  int _searchId = 0;

  @override
  void initState() {
    super.initState();
    if (!widget.manual) return;
    // Sin rótulo de «Película»: de entrada, la línea que más parece el título.
    final guesses = widget.read?.titleGuesses ?? const <String>[];
    if (_title.text.trim().isEmpty && guesses.isNotEmpty) {
      final g = guesses.first;
      _title.text = g == g.toUpperCase() ? titleCase(g) : g;
      _guessed = true;
    }
    if (widget.model.meta.tmdbEnabled) unawaited(_firstSearch(guesses));
  }

  /// El título puesto al abrir es una suposición (no venía rotulado en la entrada).
  bool _guessed = false;

  /// Al abrir: se busca en TMDB el título leído o, si la entrada no lo rotula, las líneas
  /// que podrían serlo. Una película que se llama exactamente así se da por buena (se
  /// puede cambiar): de varias con el mismo título, la del año de la entrada.
  Future<void> _firstSearch(List<String> guesses) async {
    final meta = widget.model.meta;
    final typed = _title.text.trim();
    if (typed.isEmpty) return;
    final id = ++_searchId;
    setState(() => _searching = true);
    var hits = await meta.searchFilms(typed);
    var exact = [for (final h in hits) if (h.named(typed)) h];
    if (exact.isEmpty && _guessed && guesses.length > 1) {
      final other = await meta.confirmTitle(guesses.sublist(1));
      if (other.isNotEmpty) {
        hits = other;
        exact = other;
      }
    }
    if (!mounted || id != _searchId) return;
    final year = _start.year;
    TmdbHit? pick;
    for (final h in exact) {
      if (h.year != null && (h.year! - year).abs() <= 1) {
        pick = h;
        break;
      }
    }
    pick ??= exact.isEmpty ? null : exact.first;
    setState(() {
      _searching = false;
      _hits = hits;
      if (pick != null && _title.text.trim() == typed) _choose(pick);
    });
  }

  void _choose(TmdbHit h) {
    _hit = h;
    if (_title.text != h.title) _title.text = h.title;
  }

  /// Al escribir el título: se busca en TMDB cuando se deja de teclear un momento.
  void _titleChanged(String text) {
    if (!widget.model.meta.tmdbEnabled) return;
    if (_hit != null && text == _hit!.title) return;
    _debounce?.cancel();
    final id = ++_searchId;
    setState(() {
      _hit = null;
      _guessed = false;
      _searching = text.trim().length >= 2;
      if (!_searching) _hits = const [];
    });
    if (!_searching) return;
    _debounce = Timer(const Duration(milliseconds: 450), () async {
      final hits = await widget.model.meta.searchFilms(text);
      if (!mounted || id != _searchId) return;
      setState(() {
        _searching = false;
        _hits = hits;
      });
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _room.dispose();
    _seats.dispose();
    _count.dispose();
    _title.dispose();
    _cinema.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final messenger = ScaffoldMessenger.of(context);
    if (widget.manual && _title.text.trim().isEmpty) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Escribe el título de la película')),
        );
      return;
    }
    setState(() => _saving = true);
    final navigator = Navigator.of(context);
    final meta = widget.model.meta;
    final hit = widget.manual ? _hit : null;
    // Enlazada con la cartelera: el cartel y la ficha de TMDB que ya tiene esa película.
    final known = widget.manual ? null : meta.of(widget.session.filmKey);
    try {
      final t = await widget.model.tickets.add(
        session: widget.manual
            ? Session(
                source: 'entrada',
                cinema: _cinema.text.trim(),
                title: _title.text.trim(),
                start: _start,
              )
            : widget.session,
        title: widget.manual ? _title.text.trim() : widget.title,
        bytes: widget.bytes,
        fileName: widget.fileName,
        room: _room.text,
        seats: _seats.text,
        count: int.tryParse(_count.text.trim()) ?? 1,
        codes: widget.read?.codes ?? const [],
        // Si esa película está ahora en la cartelera, la entrada queda unida a su ficha.
        filmKey: hit == null ? null : meta.filmKeyOfTmdb(hit.id),
        tmdbId: hit?.id ?? known?.tmdbId,
        poster: hit?.posterUrl ?? (known != null && known.confident ? known.posterUrl : null),
        year: hit?.year ?? known?.year,
      );
      HapticFeedback.lightImpact();
      final calendar = TicketCalendar.supported && _calendar;
      widget.model.setTicketCalendar(_calendar);
      // Con el calendario, el permiso de avisos se pide después, al volver de él.
      if (!calendar) unawaited(widget.model.askTicketReminders());
      unawaited(
        navigator.pushReplacement(
          SlidePageRoute<void>(
            builder: (_) => TicketScreen(model: widget.model, ticketId: t.id),
          ),
        ),
      );
      if (calendar) {
        await TicketCalendar.add(t, widget.model.upcoming);
        unawaited(widget.model.askTicketReminders());
      }
    } catch (_) {
      if (mounted) setState(() => _saving = false);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('No se ha podido guardar la entrada')),
        );
    }
  }

  Future<void> _pickDay() async {
    final now = widget.model.now;
    final first = DateTime(now.year - 1, now.month, now.day);
    final d = await showDatePicker(
      context: context,
      initialDate: _start.isBefore(first) ? now : _start,
      firstDate: first,
      lastDate: DateTime(now.year + 2, now.month, now.day),
    );
    if (d != null && mounted) {
      setState(
        () => _start = DateTime(
          d.year,
          d.month,
          d.day,
          _start.hour,
          _start.minute,
        ),
      );
    }
  }

  Future<void> _pickTime() async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_start),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (t != null && mounted) {
      setState(
        () => _start = DateTime(
          _start.year,
          _start.month,
          _start.day,
          t.hour,
          t.minute,
        ),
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
                if (widget.manual) ...[
                  Container(
                    decoration: const BoxDecoration(
                      border: Border(bottom: hairline),
                    ),
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                    child: const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        MonoText(
                          'Sin enlazar con la cartelera',
                          color: AppColors.amber,
                        ),
                        SizedBox(height: 6),
                        MonoText(
                          'Ese pase no está en la cartelera. Se guarda con estos datos.',
                          maxLines: 3,
                        ),
                      ],
                    ),
                  ),
                  _Field(
                    key: const ValueKey('ticket-title'),
                    label: 'Película',
                    controller: _title,
                    hint: 'Título',
                    read: (widget.read?.title != null || _guessed) && _hit == null,
                    onChanged: _titleChanged,
                  ),
                  if (_hit != null)
                    _FilmHit(
                      key: const ValueKey('ticket-film'),
                      hit: _hit!,
                      chosen: true,
                      onTap: () => setState(() => _hit = null),
                    )
                  else ...[
                    for (final h in _hits.take(5))
                      _FilmHit(
                        key: ValueKey('ticket-hit-${h.id}'),
                        hit: h,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          FocusScope.of(context).unfocus();
                          setState(() => _choose(h));
                        },
                      ),
                    if (_searching && _hits.isEmpty)
                      const _Note('Buscando la película…')
                    else if (_hits.isEmpty && _title.text.trim().length >= 2 && widget.model.meta.tmdbEnabled)
                      const _Note('No aparece en TMDB con ese título. Se guarda igual, sin cartel.'),
                  ],
                  _Field(
                    label: 'Cine',
                    controller: _cinema,
                    hint: 'Cine',
                    read: widget.session.cinema.isNotEmpty,
                  ),
                  _Pick(
                    key: const ValueKey('ticket-day'),
                    label: 'Día',
                    value: fmtDate(_start),
                    read: widget.read?.date != null,
                    onTap: _pickDay,
                  ),
                  _Pick(
                    key: const ValueKey('ticket-time'),
                    label: 'Hora',
                    value: fmtTime(_start),
                    read: widget.read?.hour != null,
                    onTap: _pickTime,
                  ),
                ] else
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
                        ? (widget.image && TicketOcr.lastProblem != null
                              ? 'El lector de texto del móvil no ha respondido (${TicketOcr.lastProblem}). Escribe los datos a mano.'
                              : 'Escribe la sala y las butacas tal como salen en la entrada.')
                        : (widget.image
                              ? 'Leído de la imagen. Puede haber algún error: repasa los datos.'
                              : widget.fileName.toLowerCase().endsWith('.pkpass')
                              ? 'Leído del pase de Wallet. Revisa los datos y corrige lo que haga falta.'
                              : 'Leído del PDF. Revisa los datos y corrige lo que haga falta.'),
                    maxLines: 6,
                  ),
                ),
                _Info(
                  key: const ValueKey('ticket-code'),
                  label: 'Código',
                  value: _codeLabel(widget.read?.codes ?? const [], pass: widget.fileName.toLowerCase().endsWith('.pkpass')),
                  read: widget.read?.codes.isNotEmpty ?? false,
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
          if (TicketCalendar.supported)
            _Toggle(
              key: const ValueKey('ticket-calendar'),
              label: 'Añadir al calendario',
              value: _calendar,
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() => _calendar = !_calendar);
              },
            ),
          Container(
            // Con el interruptor del calendario encima, su filete ya separa de la lista.
            decoration: TicketCalendar.supported
                ? null
                : const BoxDecoration(border: Border(top: hairline)),
            padding: EdgeInsets.fromLTRB(16, TicketCalendar.supported ? 4 : 12, 16, 16 + pad.bottom),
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

/// «QR», «2 códigos QR», «Código de barras»… o que no se ha encontrado.
String _codeLabel(List<TicketCode> codes, {bool pass = false}) {
  if (codes.isEmpty) return pass ? 'El del pase' : 'No encontrado: se enseña la entrada entera';
  final name = codeName(codes.first.format);
  return codes.length == 1 ? name : '${codes.length} · $name';
}

/// Una película de TMDB: propuesta para el título escrito o, [chosen], la ya elegida.
class _FilmHit extends StatelessWidget {
  const _FilmHit({super.key, required this.hit, required this.onTap, this.chosen = false});
  final TmdbHit hit;
  final VoidCallback onTap;
  final bool chosen;

  @override
  Widget build(BuildContext context) {
    final h = hit;
    final original = h.originalTitle != null && normTitle(h.originalTitle!) != normTitle(h.title) ? h.originalTitle : null;
    final sub = [if (h.year != null) '${h.year}', ?original].join(' · ');
    return Semantics(
      button: true,
      label: chosen ? 'Película: ${h.title}. Cambiar' : 'Es ${h.title}${h.year == null ? '' : ' de ${h.year}'}',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        splashFactory: NoSplash.splashFactory,
        highlightColor: const Color(0x14FFFFFF),
        child: Container(
          decoration: const BoxDecoration(border: Border(bottom: hairline)),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(
            children: [
              SizedBox(
                width: 78,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SizedBox(
                    width: 40,
                    height: 58,
                    child: Poster(
                      url: h.posterUrl,
                      title: h.title,
                      cacheWidth: PosterSize.thumb.cache,
                      tmdbWidth: PosterSize.thumb.tmdb,
                      compact: true,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (chosen) ...[const MonoText('Enlazada con TMDB', color: AppColors.amber), const SizedBox(height: 5)],
                    Text(
                      h.title.toUpperCase(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.tight(16, weight: 600, tracking: -0.02, height: 1.0),
                    ),
                    if (sub.isNotEmpty) ...[const SizedBox(height: 5), MonoText(sub)],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              MonoText(chosen ? 'Cambiar' : 'Es esta', color: chosen ? AppColors.muted : AppColors.amber),
            ],
          ),
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    decoration: const BoxDecoration(border: Border(bottom: hairline)),
    padding: const EdgeInsets.fromLTRB(104, 10, 16, 10),
    child: MonoText(text, maxLines: 3),
  );
}

/// Un dato que no se edita (el código leído).
class _Info extends StatelessWidget {
  const _Info({super.key, required this.label, required this.value, this.read = false});
  final String label;
  final String value;
  final bool read;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(border: Border(bottom: hairline)),
      constraints: const BoxConstraints(minHeight: 52),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          SizedBox(width: 78, child: MonoText(label)),
          const SizedBox(width: 10),
          Expanded(
            child: read
                ? Text(value.toUpperCase(), style: AppType.tight(17, weight: 600, tracking: -0.01, height: 1.2))
                : MonoText(value, maxLines: 2),
          ),
          if (read) ...[const SizedBox(width: 10), const MonoText('Leído')],
        ],
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    super.key,
    this.onChanged,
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
  final ValueChanged<String>? onChanged;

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
              onChanged: onChanged,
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

/// Fila de «Revisa la entrada» que se toca para elegir (el día o la hora).
class _Pick extends StatelessWidget {
  const _Pick({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
    this.read = false,
  });
  final String label;
  final String value;
  final VoidCallback onTap;
  final bool read;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '$label: $value. Cambiar',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        splashFactory: NoSplash.splashFactory,
        highlightColor: const Color(0x14FFFFFF),
        child: Container(
          decoration: const BoxDecoration(border: Border(bottom: hairline)),
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              SizedBox(width: 78, child: MonoText(label)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  value.toUpperCase(),
                  style: AppType.tight(
                    17,
                    weight: 600,
                    tracking: -0.01,
                    height: 1.2,
                  ),
                ),
              ),
              MonoText(read ? 'Leído · Cambiar' : 'Cambiar'),
            ],
          ),
        ),
      ),
    );
  }
}

/// Un sí/no en una fila, como «Avisarme antes del pase» en la entrada.
class _Toggle extends StatelessWidget {
  const _Toggle({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
  });
  final String label;
  final bool value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      toggled: value,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        splashFactory: NoSplash.splashFactory,
        highlightColor: const Color(0x14FFFFFF),
        child: Container(
          decoration: const BoxDecoration(border: Border(top: hairline)),
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: AppType.tight(
                    17,
                    weight: 600,
                    tracking: -0.01,
                    height: 1.2,
                  ),
                ),
              ),
              MonoText(
                value ? 'SÍ' : 'NO',
                color: value ? AppColors.amber : AppColors.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
