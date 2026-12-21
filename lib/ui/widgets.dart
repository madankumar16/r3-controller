import 'dart:async';

import 'package:flutter/material.dart';

import '../theme.dart';
import 'digital_screen.dart';
import 'dot_text.dart';

/// White panel with a black outline that every control sits on.
class R3Surface extends StatelessWidget {
  const R3Surface({
    super.key,
    required this.child,
    this.pressed = false,
    this.enabled = true,
    this.radius = 18,
    this.borderColor,
    this.borderWidth = 1.5,
    this.fill,
  });

  final Widget child;
  final bool pressed;
  final bool enabled;
  final double radius;
  final Color? borderColor;
  final double borderWidth;
  final Color? fill;

  @override
  Widget build(BuildContext context) {
    final f = fill;
    final bg = f != null
        ? (pressed ? Color.lerp(f, Colors.black, 0.18)! : f)
        : (pressed ? R3Colors.surfacePressed : R3Colors.background);
    return AnimatedOpacity(
      opacity: enabled ? 1 : 0.4,
      duration: const Duration(milliseconds: 120),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 80),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
              color: borderColor ?? R3Colors.text, width: borderWidth),
        ),
        child: child,
      ),
    );
  }
}

/// Control-panel button. Supports tap, fire-on-touch-down, hold (horn) and
/// hold-to-confirm (E-STOP reset).
class R3TapButton extends StatefulWidget {
  const R3TapButton({
    super.key,
    required this.label,
    this.icon,
    this.onTap,
    this.fireOnDown = false,
    this.onHoldStart,
    this.onHoldEnd,
    this.onConfirm,
    this.confirmAfter = const Duration(seconds: 1),
    this.active = false,
    this.enabled = true,
    this.fill,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool fireOnDown;
  final VoidCallback? onHoldStart;
  final VoidCallback? onHoldEnd;
  final VoidCallback? onConfirm;
  final Duration confirmAfter;
  final bool active;
  final bool enabled;
  final Color? fill;

  @override
  State<R3TapButton> createState() => _R3TapButtonState();
}

class _R3TapButtonState extends State<R3TapButton> {
  int? _pointer;
  Timer? _confirmTimer;
  bool _confirmed = false;

  void _down(PointerDownEvent e) {
    if (!widget.enabled || _pointer != null) return;
    _pointer = e.pointer;
    _confirmed = false;
    setState(() {});
    widget.onHoldStart?.call();
    if (widget.fireOnDown) widget.onTap?.call();
    final confirm = widget.onConfirm;
    if (confirm != null) {
      _confirmTimer = Timer(widget.confirmAfter, () {
        _confirmed = true;
        confirm();
      });
    }
  }

  void _up(PointerEvent e, {required bool cancelled}) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    _confirmTimer?.cancel();
    _confirmTimer = null;
    if (mounted) setState(() {});
    widget.onHoldEnd?.call();
    if (!cancelled && !widget.fireOnDown && !_confirmed && widget.enabled) {
      widget.onTap?.call();
    }
  }

  @override
  void dispose() {
    _confirmTimer?.cancel();
    final end = widget.onHoldEnd;
    // Deferred: notifying listeners while the tree is unmounting would throw.
    if (_pointer != null && end != null) Future.microtask(end);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fill = widget.fill ?? (widget.active ? R3Colors.text : null);
    final fg = fill != null ? Colors.white : R3Colors.text;
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _down,
      onPointerUp: (e) => _up(e, cancelled: false),
      onPointerCancel: (e) => _up(e, cancelled: true),
      child: R3Surface(
        radius: 10,
        pressed: _pointer != null,
        enabled: widget.enabled,
        fill: fill,
        borderColor: widget.fill,
        child: LayoutBuilder(builder: (context, box) {
          final size = (box.maxHeight * 0.26).clamp(10.0, 20.0);
          final icon = widget.icon;
          return Center(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: size * 0.4),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) ...[
                      Icon(icon, size: size * 1.25, color: fg),
                      SizedBox(width: size * 0.35),
                    ],
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final (i, line) in widget.label.split('\n').indexed) ...[
                          if (i > 0) SizedBox(height: size * 0.4),
                          DotText(line, height: size, color: fg),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

/// Live temperature of the robot on screen, in the button grid.
class TemperatureTile extends StatelessWidget {
  const TemperatureTile({super.key, required this.tempC, this.alert = false});

  /// Null when the robot sends no temperature.
  final int? tempC;
  final bool alert;

  @override
  Widget build(BuildContext context) {
    final ink = alert ? Colors.white : R3Colors.text;
    return R3Surface(
      radius: 10,
      fill: alert ? R3Colors.lcdAlert : null,
      borderColor: alert ? R3Colors.lcdAlert : null,
      child: LayoutBuilder(builder: (context, box) {
        final h = box.maxHeight;
        return Center(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: h * 0.1),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                children: [
                  DotText('TEMP', height: h * 0.17, color: ink),
                  SizedBox(height: h * 0.1),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      SevenSegment(
                          text: tempC?.toString() ?? '--', height: h * 0.42, color: ink),
                      SizedBox(width: h * 0.08),
                      DotText('°C', height: h * 0.2, color: ink),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      }),
    );
  }
}
