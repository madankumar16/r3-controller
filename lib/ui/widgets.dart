import 'dart:async';

import 'package:flutter/material.dart';

import '../robot/robot_link.dart';
import '../theme.dart';

/// The dark gradient tile every control in the design sits on.
class R3Surface extends StatelessWidget {
  const R3Surface({
    super.key,
    required this.child,
    this.pressed = false,
    this.enabled = true,
    this.radius = 22,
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
    final colors = f != null
        ? [f, Color.lerp(f, Colors.black, pressed ? 0.45 : 0.25)!]
        : pressed
            ? const [R3Colors.buttonPressedTop, R3Colors.buttonPressedBottom]
            : const [R3Colors.buttonTop, R3Colors.buttonBottom];
    return AnimatedOpacity(
      opacity: enabled ? 1 : 0.35,
      duration: const Duration(milliseconds: 120),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 70),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: colors,
          ),
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
              color: borderColor ?? R3Colors.buttonBorder, width: borderWidth),
        ),
        child: child,
      ),
    );
  }
}

/// Press-and-hold drive button (LEFT / RIGHT / UP / DOWN).
/// Uses raw pointer events so it reacts on touch-down and supports multitouch.
class HoldPadButton extends StatefulWidget {
  const HoldPadButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPress,
    required this.onRelease,
    this.enabled = true,
    this.blocked = false,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPress;
  final VoidCallback onRelease;
  final bool enabled;
  final bool blocked;
  final bool active;

  @override
  State<HoldPadButton> createState() => _HoldPadButtonState();
}

class _HoldPadButtonState extends State<HoldPadButton> {
  int? _pointer;

  void _down(PointerDownEvent e) {
    if (_pointer != null) return;
    _pointer = e.pointer;
    setState(() {});
    widget.onPress();
  }

  void _up(PointerEvent e) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    if (mounted) setState(() {});
    widget.onRelease();
  }

  @override
  void dispose() {
    // Deferred: notifying listeners while the tree is unmounting would throw.
    if (_pointer != null) Future.microtask(widget.onRelease);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.blocked ? R3Colors.alert : R3Colors.text;
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _down,
      onPointerUp: _up,
      onPointerCancel: _up,
      child: R3Surface(
        pressed: widget.enabled && (_pointer != null || widget.active),
        enabled: widget.enabled || widget.blocked,
        borderColor: widget.blocked ? R3Colors.alert : null,
        borderWidth: widget.blocked ? 2 : 1.2,
        child: LayoutBuilder(builder: (context, box) {
          final s = box.maxWidth < box.maxHeight ? box.maxWidth : box.maxHeight;
          final labelSize = (box.maxWidth * 0.13).clamp(11.0, 24.0);
          return Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(widget.icon, size: s * 0.36, color: color),
                  Text(
                    widget.blocked ? 'BLOCKED' : widget.label,
                    style: TextStyle(
                      color: color,
                      fontSize: labelSize,
                      fontWeight: FontWeight.w800,
                      letterSpacing: labelSize * 0.18,
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }
}

/// Bottom-row button. Supports tap, fire-on-touch-down, hold (horn) and
/// hold-to-confirm (E-STOP reset).
class R3TapButton extends StatefulWidget {
  const R3TapButton({
    super.key,
    required this.label,
    this.onTap,
    this.fireOnDown = false,
    this.onHoldStart,
    this.onHoldEnd,
    this.onConfirm,
    this.confirmAfter = const Duration(seconds: 1),
    this.active = false,
    this.enabled = true,
    this.outlined = false,
    this.fill,
  });

  final String label;
  final VoidCallback? onTap;
  final bool fireOnDown;
  final VoidCallback? onHoldStart;
  final VoidCallback? onHoldEnd;
  final VoidCallback? onConfirm;
  final Duration confirmAfter;
  final bool active;
  final bool enabled;
  final bool outlined;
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
    if (_pointer != null && end != null) Future.microtask(end);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _down,
      onPointerUp: (e) => _up(e, cancelled: false),
      onPointerCancel: (e) => _up(e, cancelled: true),
      child: R3Surface(
        radius: 14,
        pressed: _pointer != null || widget.active,
        enabled: widget.enabled,
        fill: widget.fill,
        borderColor: widget.outlined || widget.active ? R3Colors.text : null,
        borderWidth: widget.outlined ? 2.5 : (widget.active ? 1.6 : 1.2),
        child: LayoutBuilder(builder: (context, box) {
          final size = (box.maxHeight * 0.27).clamp(10.0, 24.0);
          return Center(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: size * 0.5),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  widget.label,
                  style: TextStyle(
                    color: R3Colors.text,
                    fontSize: size,
                    fontWeight: FontWeight.w800,
                    letterSpacing: size * 0.12,
                  ),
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
      LinkState.connected => ('CONNECTED', Icons.bluetooth_connected, R3Colors.text),
      LinkState.connecting => ('CONNECTING', Icons.bluetooth_searching, R3Colors.warn),
      LinkState.disconnected => ('CONNECT', Icons.bluetooth_disabled, R3Colors.warn),
    };
    final fs = height * 0.3;
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        height: height,
        child: R3Surface(
          radius: height * 0.28,
          borderColor: state == LinkState.connected ? null : R3Colors.warn,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: height * 0.38),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: height * 0.38, color: color),
                SizedBox(width: height * 0.18),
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

/// Six-segment battery gauge matching the design.
class BatteryBar extends StatelessWidget {
  const BatteryBar({
    super.key,
    required this.percent,
    required this.width,
    required this.height,
    this.low = false,
  });

  final int? percent;
  final double width;
  final double height;
  final bool low;

  @override
  Widget build(BuildContext context) {
    const segments = 6;
    final level = (percent ?? 0).clamp(0, 100) / 100 * segments;
    final full = low ? R3Colors.alert : R3Colors.text;
    return SizedBox(
      width: width,
      height: height,
      child: Row(
        children: List.generate(segments, (i) {
          final fill = level - i;
          final color = percent == null
              ? const Color(0x22FFFFFF)
              : fill >= 1
                  ? full
                  : fill > 0
                      ? R3Colors.textDim
                      : const Color(0x22FFFFFF);
          return Expanded(
            child: Container(
              margin: EdgeInsets.only(right: i < segments - 1 ? 1.5 : 0),
              color: color,
            ),
          );
        }),
      ),
    );
  }
}
