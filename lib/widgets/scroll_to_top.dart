import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hue_quito/providers/settings_provider.dart';
import 'package:hue_quito/theme/theme.dart';

/// Muestra un botón para volver arriba cuando el usuario bajó bastante en la
/// lista principal de la pantalla. No necesita un ScrollController: escucha el
/// scroll vertical de primer nivel que hay debajo y lo sube con una animación.
class ScrollToTopWrapper extends ConsumerStatefulWidget {
  final Widget child;

  /// Cuántos píxeles hay que bajar para que aparezca el botón.
  final double threshold;

  /// Si cambia (por ejemplo, la pestaña activa), el botón se esconde.
  final Object? resetKey;

  const ScrollToTopWrapper({
    super.key,
    required this.child,
    this.threshold = 900,
    this.resetKey,
  });

  @override
  ConsumerState<ScrollToTopWrapper> createState() => _ScrollToTopWrapperState();
}

class _ScrollToTopWrapperState extends ConsumerState<ScrollToTopWrapper> {
  ScrollPosition? _position;
  bool _visible = false;

  @override
  void didUpdateWidget(covariant ScrollToTopWrapper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.resetKey != widget.resetKey) {
      _position = null;
      _visible = false;
    }
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    final ctx = n.context;
    if (ctx != null) {
      final pos = Scrollable.maybeOf(ctx)?.position;
      if (pos != null) _position = pos;
    }
    final show = n.metrics.pixels > widget.threshold;
    if (show != _visible) setState(() => _visible = show);
    return false;
  }

  void _goTop() {
    final pos = _position;
    if (pos == null || !pos.hasPixels) return;
    // En listas muy largas se salta casi hasta arriba y se anima el último tramo.
    if (pos.pixels > 4000) pos.jumpTo(1200);
    pos.animateTo(0, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic);
    setState(() => _visible = false);
  }

  @override
  Widget build(BuildContext context) {
    final isEn = ref.watch(settingsProvider).language == 'en';
    final label = isEn ? 'Back to top' : 'Volver arriba';
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: Stack(
        children: [
          widget.child,
          Positioned(
            right: 16,
            bottom: 16,
            child: IgnorePointer(
              ignoring: !_visible,
              child: AnimatedScale(
                scale: _visible ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                child: Tooltip(
                  message: label,
                  child: Semantics(
                    button: true,
                    label: label,
                    child: Material(
                      key: const ValueKey('scroll_to_top_button'),
                      color: AppTheme.primary,
                      shape: const CircleBorder(),
                      elevation: 6,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: _goTop,
                        child: const Padding(
                          padding: EdgeInsets.all(12),
                          child: Icon(Icons.keyboard_arrow_up_rounded, color: Colors.white, size: 28),
                        ),
                      ),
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
