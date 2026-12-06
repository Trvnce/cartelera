import 'package:flutter/material.dart';

import '../flight.dart';
import '../theme.dart';
import '../widgets/glyphs.dart';

class BarTab {
  const BarTab(this.label, this.info);
  final String label;

  /// Dato pequeño encima del nombre («12 en cartel»).
  final String info;
}

/// Barra inferior: tres celdas con filete entre ellas; la activa lleva una pastilla amarilla
/// que crece en su sitio (no se desliza de una pestaña a otra).
class BottomBar extends StatelessWidget {
  const BottomBar({super.key, required this.tabs, required this.index, required this.onTap, required this.bottomInset});

  final List<BarTab> tabs;
  final int index;
  final ValueChanged<int> onTap;
  final double bottomInset;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(color: AppColors.bg, border: Border(top: hairline)),
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SizedBox(
        height: 71,
        child: Row(
          children: [
            for (var i = 0; i < tabs.length; i++)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: i == index,
                  label: '${tabs[i].label}, ${tabs[i].info}',
                  excludeSemantics: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onTap(i),
                    child: Container(
                      decoration: BoxDecoration(border: Border(right: i < tabs.length - 1 ? hairline : BorderSide.none)),
                      padding: const EdgeInsets.fromLTRB(4, 9, 4, 8),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          MonoText(tabs[i].info),
                          _TabPill(label: tabs[i].label, selected: i == index),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TabPill extends StatefulWidget {
  const _TabPill({required this.label, required this.selected});
  final String label;
  final bool selected;

  @override
  State<_TabPill> createState() => _TabPillState();
}

class _TabPillState extends State<_TabPill> with TickerProviderStateMixin {
  // Escala (puede pasarse de 1 en el rebote) y opacidad, con tiempos distintos.
  late final _scale = AnimationController.unbounded(vsync: this, value: widget.selected ? 1 : 0.55);
  late final _fade = AnimationController(vsync: this, value: widget.selected ? 1 : 0);
  int _token = 0;

  @override
  void didUpdateWidget(_TabPill old) {
    super.didUpdateWidget(old);
    if (old.selected == widget.selected) return;
    final token = ++_token;
    if (MediaQuery.disableAnimationsOf(context)) {
      _scale.value = widget.selected ? 1 : 0.55;
      _fade.value = widget.selected ? 1 : 0;
      return;
    }
    if (widget.selected) {
      Future<void>.delayed(const Duration(milliseconds: 60), () {
        if (!mounted || token != _token) return;
        _scale.animateTo(1, duration: const Duration(milliseconds: 420), curve: Curves2.pop);
        _fade.animateTo(1, duration: const Duration(milliseconds: 140), curve: Curves.easeOut);
      });
    } else {
      _scale.animateTo(0.55, duration: const Duration(milliseconds: 200), curve: Curves.easeIn);
      _fade.animateTo(0, duration: const Duration(milliseconds: 160), curve: Curves.easeIn);
    }
  }

  @override
  void dispose() {
    _scale.dispose();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = AnimatedDefaultTextStyle(
      duration: const Duration(milliseconds: 180),
      style: AppType.tight(17, weight: 700, tracking: -0.02, color: widget.selected ? AppColors.onAmber : AppColors.muted),
      child: Text(widget.label.toUpperCase(), maxLines: 1, textScaler: TextScaler.noScaling),
    );
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: AnimatedBuilder(
              animation: Listenable.merge([_scale, _fade]),
              builder: (context, _) => Opacity(
                opacity: _fade.value.clamp(0.0, 1.0),
                child: Transform.scale(
                  scale: _scale.value,
                  child: const DecoratedBox(
                    decoration: ShapeDecoration(color: AppColors.amber, shape: StadiumBorder()),
                  ),
                ),
              ),
            ),
          ),
          Padding(padding: const EdgeInsets.fromLTRB(13, 9, 13, 8), child: text),
        ],
      ),
    );
  }
}
