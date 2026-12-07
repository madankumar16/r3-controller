import 'dart:async';

import 'package:flutter/material.dart';

import '../robot/robot_link.dart';
import '../theme.dart';

/// Soft white card that every control sits on.
class R3Surface extends StatelessWidget {
  const R3Surface({
    super.key,
    required this.child,
    this.pressed = false,
    this.enabled = true,
    this.radius = 18,
    this.borderColor,
    this.borderWidth = 1.2,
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
        : (pressed ? R3Colors.surfacePressed : R3Colors.surface);
    return AnimatedOpacity(
      opacity: enabled ? 1 : 0.4,
      duration: const Duration(milliseconds: 120),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 80),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
              color: borderColor ?? R3Colors.border, width: borderWidth),
          boxShadow: pressed || !enabled
              ? const []
              : const [
                  BoxShadow(
                      color: R3Colors.shadow,
                      blurRadius: 12,
                      offset: Offset(0, 4)),
                ],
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
    final fill = widget.fill ?? (widget.active ? R3Colors.accentSoft : null);
    final fg = widget.fill != null
        ? Colors.white
        : (widget.active ? R3Colors.accent : R3Colors.text);
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _down,
      onPointerUp: (e) => _up(e, cancelled: false),
      onPointerCancel: (e) => _up(e, cancelled: true),
      child: R3Surface(
        radius: 14,
        pressed: _pointer != null,
        enabled: widget.enabled,
        fill: fill,
        borderColor: widget.active ? R3Colors.accent : widget.fill,
        borderWidth: widget.active ? 1.6 : 1.2,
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
                    Text(
                      widget.label,
                      style: TextStyle(
                        color: fg,
                        fontSize: size,
                        fontWeight: FontWeight.w800,
                        letterSpacing: size * 0.1,
                      ),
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

class ConnectionBadge extends StatelessWidget {
  const ConnectionBadge({
    super.key,
    required this.state,
    required this.height,
    required this.onTap,
  });

  final LinkState state;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (label, icon, color) = switch (state) {
      LinkState.connected => ('CONNECTED', Icons.bluetooth_connected, R3Colors.accent),
      LinkState.connecting => ('CONNECTING', Icons.bluetooth_searching, R3Colors.warn),
      LinkState.disconnected => ('CONNECT', Icons.bluetooth, R3Colors.text),
    };
    final fs = height * 0.3;
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        height: height,
        child: R3Surface(
          radius: height / 2,
          fill: state == LinkState.connected ? R3Colors.accentSoft : null,
          borderColor: state == LinkState.connected ? R3Colors.accent : null,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: height * 0.42),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: height * 0.42, color: color),
                SizedBox(width: height * 0.15),
                Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontSize: fs,
                    fontWeight: FontWeight.w800,
                    letterSpacing: fs * 0.12,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
