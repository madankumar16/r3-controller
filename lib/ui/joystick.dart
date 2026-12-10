import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../robot/protocol.dart';
import '../theme.dart';

/// Round thumb-stick. Drag the knob to drive; it springs back on release.
///
/// 8-way: once the knob leaves the 30% dead zone it snaps to the nearest of
/// eight directions (N, NE, E, SE, S, SW, W, NW) and moves only along that
/// line, matching the eight arrow symbols on the rim.
class R3Joystick extends StatefulWidget {
  const R3Joystick({
    super.key,
    required this.onChanged,
    this.enabled = true,
    this.active,
    this.blocked = const {},
  });

  final ValueChanged<Direction?> onChanged;
  final bool enabled;
  final Direction? active;
  final Set<Direction> blocked;

  @override
  State<R3Joystick> createState() => _R3JoystickState();
}

class _R3JoystickState extends State<R3Joystick>
    with SingleTickerProviderStateMixin {
  static const _deadZone = 0.3;

  late final AnimationController _spring = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  )..addListener(() {
      setState(() {
        _knob = _springFrom *
            (1 - Curves.easeOutBack.transform(_spring.value));
      });
    });

  int? _pointer;
  Offset _knob = Offset.zero; // normalised, length <= 1
  Offset _springFrom = Offset.zero;
  Direction? _dir;
  Offset _center = Offset.zero;
  double _travel = 1;

  void _update(Offset local) {
    var v = (local - _center) / _travel;
    if (v.distance > 1) v = v / v.distance;
    Direction? d;
    if (v.distance >= _deadZone) {
      // 8-way: pick the nearest of eight 45-degree sectors, then lock the
      // knob onto that direction's line so it cannot drift between them.
      final deg = (math.atan2(v.dx, -v.dy) * 180 / math.pi + 360) % 360;
      final sector = ((deg + 22.5) ~/ 45) % 8;
      d = Direction.values[sector];
      final rad = d.degrees * math.pi / 180;
      v = Offset(math.sin(rad), -math.cos(rad)) * v.distance;
    }
    setState(() => _knob = v);
    if (d != _dir) {
      _dir = d;
      widget.onChanged(d);
    }
  }

  void _down(PointerDownEvent e) {
    if (!widget.enabled || _pointer != null) return;
    _pointer = e.pointer;
    _spring.stop();
    _update(e.localPosition);
  }

  void _move(PointerMoveEvent e) {
    if (e.pointer == _pointer) _update(e.localPosition);
  }

  void _up(PointerEvent e) {
    if (e.pointer != _pointer) return;
    _release(notify: true);
  }

  void _release({required bool notify}) {
    _pointer = null;
    _springFrom = _knob;
    _spring.forward(from: 0);
    if (_dir != null) {
      _dir = null;
      if (notify) widget.onChanged(null);
    }
  }

  @override
  void didUpdateWidget(R3Joystick old) {
    super.didUpdateWidget(old);
    // E-STOP or a lost link: the controller has already stopped the robot.
    if (!widget.enabled && _pointer != null) _release(notify: false);
  }

  @override
  void dispose() {
    final onChanged = widget.onChanged;
    if (_dir != null) Future.microtask(() => onChanged(null));
    _spring.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final size = Size(box.maxWidth, box.maxHeight);
      final baseR = math.min(size.width, size.height) / 2 * 0.94;
      _center = size.center(Offset.zero);
      _travel = baseR * 0.44;
      return Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: _down,
        onPointerMove: _move,
        onPointerUp: _up,
        onPointerCancel: _up,
        child: AnimatedOpacity(
          opacity: widget.enabled || widget.blocked.isNotEmpty ? 1 : 0.55,
          duration: const Duration(milliseconds: 150),
          child: CustomPaint(
            size: size,
            painter: _JoystickPainter(
              knob: _knob,
              baseR: baseR,
              travel: _travel,
              active: widget.active,
              blocked: widget.blocked,
              pressed: _pointer != null,
              enabled: widget.enabled,
            ),
          ),
        ),
      );
    });
  }
}

class _JoystickPainter extends CustomPainter {
  _JoystickPainter({
    required this.knob,
    required this.baseR,
    required this.travel,
    required this.active,
    required this.blocked,
    required this.pressed,
    required this.enabled,
  });

  final Offset knob;
  final double baseR;
  final double travel;
  final Direction? active;
  final Set<Direction> blocked;
  final bool pressed;
  final bool enabled;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);

    // Base plate with a soft drop shadow.
    canvas.drawCircle(
      c + Offset(0, baseR * 0.05),
      baseR,
      Paint()
        ..color = const Color(0x24000000)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, baseR * 0.08),
    );
    canvas.drawCircle(
      c,
      baseR,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.2, -0.35),
          colors: [Color(0xFFFFFFFF), Color(0xFFE8EBF0)],
          stops: [0.45, 1],
        ).createShader(Rect.fromCircle(center: c, radius: baseR)),
    );
    canvas.drawCircle(
      c,
      baseR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = R3Colors.border,
    );

    // Recessed well the knob travels in.
    final wellR = baseR * 0.74;
    canvas.drawCircle(
      c,
      wellR,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(0, -0.6),
          colors: [Color(0xFFDDE1E7), Color(0xFFF6F7F9)],
        ).createShader(Rect.fromCircle(center: c, radius: wellR)),
    );
    // Faint guide lines along the eight directions the knob can travel.
    final guide = Paint()
      ..color = const Color(0x14000000)
      ..strokeWidth = 1;
    for (final d in Direction.values) {
      final rad = d.degrees * math.pi / 180;
      final dir = Offset(math.sin(rad), -math.cos(rad));
      canvas.drawLine(c, c + dir * wellR * 0.8, guide);
    }

    // Eight arrow symbols around the rim; diagonals slightly smaller.
    for (final d in Direction.values) {
      final diagonal = d.degrees % 90 != 0;
      final color = blocked.contains(d)
          ? R3Colors.alert
          : (active == d ? R3Colors.accent : const Color(0xFFB3BAC4));
      _chevron(canvas, c, baseR * 0.87, d.degrees * math.pi / 180,
          baseR * (diagonal ? 0.06 : 0.075), color);
    }

    // Knob.
    final kc = c + knob * travel;
    final kr = baseR * 0.37;
    canvas.drawCircle(
      kc + Offset(0, pressed ? kr * 0.06 : kr * 0.16),
      kr,
      Paint()
        ..color = const Color(0x33000000)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, kr * 0.22),
    );
    canvas.drawCircle(
      kc,
      kr,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.35, -0.45),
          colors: [Color(0xFFFFFFFF), Color(0xFFD9DEE5)],
        ).createShader(Rect.fromCircle(center: kc, radius: kr)),
    );
    final rim = !enabled
        ? R3Colors.border
        : (active != null || pressed ? R3Colors.accent : const Color(0xFFCDD3DB));
    canvas.drawCircle(
      kc,
      kr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = kr * 0.07
        ..color = rim,
    );
    // Grip rings.
    final grip = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = const Color(0x18000000);
    canvas.drawCircle(kc, kr * 0.66, grip);
    canvas.drawCircle(kc, kr * 0.42, grip);
    canvas.drawCircle(
      kc,
      kr * 0.13,
      Paint()..color = enabled ? R3Colors.accent : R3Colors.textDim,
    );
  }

  void _chevron(Canvas canvas, Offset c, double r, double angle, double s,
      Color color) {
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(angle);
    canvas.translate(0, -r);
    final path = Path()
      ..moveTo(-s, s * 0.5)
      ..lineTo(0, -s * 0.5)
      ..lineTo(s, s * 0.5);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.42
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_JoystickPainter old) => true;
}
