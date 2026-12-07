import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../robot/controller.dart';
import '../robot/protocol.dart';
import '../robot/robot_link.dart';
import '../robot/safety.dart';
import '../theme.dart';

/// The centre "instrument" display: a glowing LCD with seven-segment speed,
/// a parking-sensor style proximity view, tilt and temperature gauges.
class DigitalScreen extends StatelessWidget {
  const DigitalScreen({super.key, required this.controller});

  final RobotController controller;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final u = box.maxHeight / 100; // layout unit
      final c = controller;
      final fresh = c.telemetryFresh;
      final t = fresh ? c.telemetry : Telemetry.empty;
      final s = c.safety;
      final banner = c.banner;
      return Container(
        decoration: BoxDecoration(
          color: R3Colors.lcdBezel,
          borderRadius: BorderRadius.circular(u * 7),
          boxShadow: const [
            BoxShadow(color: Color(0x33000000), blurRadius: 22, offset: Offset(0, 10)),
          ],
        ),
        padding: EdgeInsets.all(u * 2.4),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(u * 5),
            gradient: const RadialGradient(
              center: Alignment(0, -0.5),
              radius: 1.25,
              colors: [R3Colors.lcdBgTop, R3Colors.lcdBg],
            ),
          ),
          padding: EdgeInsets.fromLTRB(u * 4.5, u * 3, u * 4.5, u * 3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(height: u * 9, child: _StatusBar(c: c, u: u, battery: t.battery, batteryStatus: s.battery)),
              SizedBox(height: u * 1.5),
              Container(height: 1, color: R3Colors.lcdDim),
              Expanded(
                child: Row(
                  children: [
                    Expanded(
                      flex: 30,
                      child: CustomPaint(
                        painter: _ProximityPainter(
                          front: t.frontCm,
                          rear: t.rearCm,
                          frontStatus: s.front,
                          rearStatus: s.rear,
                          irLeft: s.irLeft,
                          irRight: s.irRight,
                          direction: c.activeDirection,
                        ),
                        child: const SizedBox.expand(),
                      ),
                    ),
                    Expanded(flex: 40, child: _SpeedBlock(c: c, u: u)),
                    Expanded(
                      flex: 30,
                      child: _Gauges(
                        u: u,
                        tilt: t.tiltDeg,
                        tiltStatus: s.tilt,
                        temp: t.tempC,
                        tempStatus: s.temp,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: u * 12, child: _Ticker(text: banner.text, level: banner.level, u: u)),
            ],
          ),
        ),
      );
    });
  }
}

Color _statusColor(SensorStatus s) => switch (s) {
      SensorStatus.ok => R3Colors.lcd,
      SensorStatus.warn => R3Colors.lcdWarn,
      SensorStatus.alert => R3Colors.lcdAlert,
      SensorStatus.unknown => R3Colors.lcdDim,
    };

TextStyle _lcdText(double size, {Color color = R3Colors.lcd, double spacing = 0.12}) =>
    TextStyle(
      fontFamily: R3Fonts.mono,
      fontFamilyFallback: R3Fonts.monoFallback,
      fontSize: size,
      height: 1,
      fontWeight: FontWeight.w700,
      letterSpacing: size * spacing,
      color: color,
      shadows: [Shadow(color: color.withAlpha(0x99), blurRadius: size * 0.6)],
    );

// ---------------------------------------------------------------------------

class _StatusBar extends StatelessWidget {
  const _StatusBar({required this.c, required this.u, required this.battery, required this.batteryStatus});

  final RobotController c;
  final double u;
  final int? battery;
  final SensorStatus batteryStatus;

  @override
  Widget build(BuildContext context) {
    final linked = c.isConnected;
    final name = switch (c.linkState) {
      LinkState.connected => (c.robotName ?? '').toUpperCase(),
      LinkState.connecting => 'LINKING',
      LinkState.disconnected => 'NO LINK',
    };
    final fs = u * 5.2;
    return Row(
      children: [
        Icon(linked ? Icons.bluetooth_connected : Icons.bluetooth_disabled,
            size: u * 6.5, color: linked ? R3Colors.lcd : R3Colors.lcdDim),
        SizedBox(width: u * 1.5),
        // Name + signal take the free space; light and battery stay right.
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Text(name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _lcdText(fs, color: linked ? R3Colors.lcd : R3Colors.lcdWarn)),
              ),
              SizedBox(width: u * 2.5),
              CustomPaint(size: Size(u * 7, u * 5.5), painter: _SignalPainter(linked ? c.rssi : null)),
            ],
          ),
        ),
        Icon(Icons.lightbulb, size: u * 6, color: c.light ? R3Colors.lcdWarn : R3Colors.lcdDim,
            shadows: c.light ? const [Shadow(color: R3Colors.lcdWarn, blurRadius: 10)] : null),
        SizedBox(width: u * 3),
        CustomPaint(
          size: Size(u * 11, u * 5.5),
          painter: _BatteryPainter(battery, _statusColor(batteryStatus == SensorStatus.unknown ? SensorStatus.ok : batteryStatus)),
        ),
        SizedBox(width: u * 1.5),
        Text(battery == null ? '--%' : '$battery%', style: _lcdText(fs)),
      ],
    );
  }
}

class _SpeedBlock extends StatelessWidget {
  const _SpeedBlock({required this.c, required this.u});

  final RobotController c;
  final double u;

  @override
  Widget build(BuildContext context) {
    final (IconData icon, Color color) = switch (c.commandLabel) {
      'FWD' => (Icons.north, R3Colors.lcd),
      'BACK' => (Icons.south, R3Colors.lcd),
      'LEFT' => (Icons.west, R3Colors.lcd),
      'RIGHT' => (Icons.east, R3Colors.lcd),
      'E-STOP' => (Icons.report, R3Colors.lcdAlert),
      'BLOCKED' => (Icons.block, R3Colors.lcdAlert),
      'AUTO' => (Icons.smart_toy_outlined, R3Colors.lcd),
      '--' => (Icons.link_off, R3Colors.lcdDim),
      _ => (Icons.stop_circle_outlined, R3Colors.lcd),
    };
    return LayoutBuilder(builder: (context, box) {
      // Three digits are 1.96 digit-heights wide; leave room for the '%'.
      final segH = math.min(u * 26, (box.maxWidth * 0.86 - u * 7) / 1.96);
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text('SPEED', style: _lcdText(u * 4.2, color: R3Colors.lcd.withAlpha(0xAA), spacing: 0.4)),
          SizedBox(height: u * 2.5),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              SevenSegment(text: c.speed.toString().padLeft(3), height: segH),
              SizedBox(width: u * 1.2),
              Text('%', style: _lcdText(u * 5.5)),
            ],
          ),
          SizedBox(height: u * 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: u * 7, color: color, shadows: [Shadow(color: color.withAlpha(0x99), blurRadius: 8)]),
                SizedBox(width: u * 1.5),
                Text(c.commandLabel, style: _lcdText(u * 6, color: color)),
              ],
            ),
          ),
        ],
      );
    });
  }
}

class _Gauges extends StatelessWidget {
  const _Gauges({required this.u, required this.tilt, required this.tiltStatus, required this.temp, required this.tempStatus});

  final double u;
  final int? tilt;
  final SensorStatus tiltStatus;
  final int? temp;
  final SensorStatus tempStatus;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SizedBox(height: u * 3),
        Expanded(
          child: CustomPaint(
            painter: _TiltPainter(tilt, _statusColor(tiltStatus)),
            child: const SizedBox.expand(),
          ),
        ),
        SizedBox(height: u * 1.5),
        Text('TILT ${tilt == null ? '--' : '$tilt°'}', style: _lcdText(u * 4.6, color: _statusColor(tiltStatus == SensorStatus.unknown ? SensorStatus.ok : tiltStatus))),
        SizedBox(height: u * 4),
        Row(
          children: [
            Icon(Icons.thermostat, size: u * 6, color: _statusColor(tempStatus == SensorStatus.unknown ? SensorStatus.ok : tempStatus)),
            Expanded(
              child: CustomPaint(
                size: Size.fromHeight(u * 4),
                painter: _BarPainter(temp == null ? null : (temp! / 80).clamp(0.0, 1.0), _statusColor(tempStatus)),
              ),
            ),
          ],
        ),
        SizedBox(height: u * 1.5),
        Text(temp == null ? '--°C' : '$temp°C', style: _lcdText(u * 4.6, color: _statusColor(tempStatus == SensorStatus.unknown ? SensorStatus.ok : tempStatus))),
        SizedBox(height: u * 2),
      ],
    );
  }
}

class _Ticker extends StatelessWidget {
  const _Ticker({required this.text, required this.level, required this.u});

  final String text;
  final BannerLevel level;
  final double u;

  @override
  Widget build(BuildContext context) {
    final color = switch (level) {
      BannerLevel.ok || BannerLevel.info => R3Colors.lcd,
      BannerLevel.warn => R3Colors.lcdWarn,
      BannerLevel.alert => R3Colors.lcdAlert,
    };
    return Container(
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withAlpha(level == BannerLevel.alert ? 0x30 : 0x12),
        borderRadius: BorderRadius.circular(u * 2),
        border: Border.all(color: color.withAlpha(0x88), width: 1.2),
      ),
      padding: EdgeInsets.symmetric(horizontal: u * 3),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: _lcdText(u * 5.4, color: color, spacing: 0.25),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Seven-segment digits

class SevenSegment extends StatelessWidget {
  const SevenSegment({super.key, required this.text, required this.height, this.color = R3Colors.lcd});

  final String text;
  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final digitW = height * 0.56;
    final gap = height * 0.14;
    return CustomPaint(
      size: Size(text.length * digitW + (text.length - 1) * gap, height),
      painter: _SevenSegmentPainter(text, digitW, gap, color),
    );
  }
}

class _SevenSegmentPainter extends CustomPainter {
  _SevenSegmentPainter(this.text, this.digitW, this.gap, this.color);

  final String text;
  final double digitW;
  final double gap;
  final Color color;

  // Bits: a=top, b=top-right, c=bottom-right, d=bottom, e=bottom-left,
  // f=top-left, g=middle.
  static const _map = {
    '0': 0x3F, '1': 0x06, '2': 0x5B, '3': 0x4F, '4': 0x66,
    '5': 0x6D, '6': 0x7D, '7': 0x07, '8': 0x7F, '9': 0x6F, '-': 0x40, ' ': 0x00,
  };

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height;
    final t = h * 0.11;
    final g = t * 0.22;
    final w = digitW;
    final on = Paint()..color = color;
    final glow = Paint()
      ..color = color.withAlpha(0x88)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, t * 0.7);
    final off = Paint()..color = color.withAlpha(0x14);

    Path hSeg(double y) {
      final x0 = t / 2 + g, x1 = w - t / 2 - g;
      return Path()
        ..moveTo(x0, y)
        ..lineTo(x0 + t / 2, y - t / 2)
        ..lineTo(x1 - t / 2, y - t / 2)
        ..lineTo(x1, y)
        ..lineTo(x1 - t / 2, y + t / 2)
        ..lineTo(x0 + t / 2, y + t / 2)
        ..close();
    }

    Path vSeg(double x, double y0, double y1) => Path()
      ..moveTo(x, y0)
      ..lineTo(x + t / 2, y0 + t / 2)
      ..lineTo(x + t / 2, y1 - t / 2)
      ..lineTo(x, y1)
      ..lineTo(x - t / 2, y1 - t / 2)
      ..lineTo(x - t / 2, y0 + t / 2)
      ..close();

    final segs = [
      hSeg(t / 2), // a
      vSeg(w - t / 2, t / 2 + g, h / 2 - g), // b
      vSeg(w - t / 2, h / 2 + g, h - t / 2 - g), // c
      hSeg(h - t / 2), // d
      vSeg(t / 2, h / 2 + g, h - t / 2 - g), // e
      vSeg(t / 2, t / 2 + g, h / 2 - g), // f
      hSeg(h / 2), // g
    ];

    for (var i = 0; i < text.length; i++) {
      final bits = _map[text[i]] ?? 0;
      canvas.save();
      canvas.translate(i * (w + gap), 0);
      // Slight italic slant, like a real LCD.
      canvas.transform(Matrix4Values.skewX(-0.08));
      canvas.translate(h * 0.04, 0);
      for (var s = 0; s < 7; s++) {
        final lit = bits & (1 << s) != 0;
        if (lit) {
          canvas.drawPath(segs[s], glow);
          canvas.drawPath(segs[s], on);
        } else {
          canvas.drawPath(segs[s], off);
        }
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_SevenSegmentPainter old) =>
      old.text != text || old.color != color || old.digitW != digitW;
}

/// Column-major 4x4 matrix values for a horizontal skew.
abstract final class Matrix4Values {
  static Float64List skewX(double k) => Float64List.fromList([
        1, 0, 0, 0, //
        k, 1, 0, 0, //
        0, 0, 1, 0, //
        0, 0, 0, 1, //
      ]);
}

// ---------------------------------------------------------------------------
// Small LCD painters

class _SignalPainter extends CustomPainter {
  _SignalPainter(this.rssi);
  final int? rssi;

  @override
  void paint(Canvas canvas, Size size) {
    final r = rssi;
    final lit = r == null ? 0 : (r > -60 ? 4 : r > -70 ? 3 : r > -80 ? 2 : r > -90 ? 1 : 0);
    final bw = size.width / 4 * 0.62;
    for (var i = 0; i < 4; i++) {
      final bh = size.height * (0.35 + i * 0.217);
      final x = i * size.width / 4;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, size.height - bh, bw, bh), Radius.circular(bw * 0.25)),
        Paint()..color = i < lit ? R3Colors.lcd : R3Colors.lcdDim,
      );
    }
  }

  @override
  bool shouldRepaint(_SignalPainter old) => old.rssi != rssi;
}

class _BatteryPainter extends CustomPainter {
  _BatteryPainter(this.percent, this.color);
  final int? percent;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final nub = size.width * 0.08;
    final body = Rect.fromLTWH(0, 0, size.width - nub, size.height);
    final stroke = size.height * 0.12;
    canvas.drawRRect(
      RRect.fromRectAndRadius(body.deflate(stroke / 2), Radius.circular(size.height * 0.2)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = percent == null ? R3Colors.lcdDim : color,
    );
    canvas.drawRect(
      Rect.fromLTWH(size.width - nub, size.height * 0.3, nub, size.height * 0.4),
      Paint()..color = percent == null ? R3Colors.lcdDim : color,
    );
    final p = percent;
    if (p != null) {
      final inner = body.deflate(stroke * 1.8);
      canvas.drawRect(
        Rect.fromLTWH(inner.left, inner.top, inner.width * (p.clamp(0, 100) / 100), inner.height),
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_BatteryPainter old) => old.percent != percent || old.color != color;
}

class _BarPainter extends CustomPainter {
  _BarPainter(this.fraction, this.color);
  final double? fraction;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const segments = 10;
    final segW = size.width / segments;
    final lit = fraction == null ? 0 : (fraction! * segments).ceil();
    for (var i = 0; i < segments; i++) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(i * segW + segW * 0.12, size.height * 0.15, segW * 0.76, size.height * 0.7),
          const Radius.circular(1.5),
        ),
        Paint()..color = i < lit ? color : R3Colors.lcdDim,
      );
    }
  }

  @override
  bool shouldRepaint(_BarPainter old) => old.fraction != fraction || old.color != color;
}

/// Artificial-horizon style tilt gauge.
class _TiltPainter extends CustomPainter {
  _TiltPainter(this.tilt, this.color);
  final int? tilt;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.min(size.width, size.height) / 2 * 0.92;
    final c = size.center(Offset.zero);
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.07
      ..color = tilt == null ? R3Colors.lcdDim : color.withAlpha(0xCC);
    canvas.drawCircle(c, r, ring);
    // Tick marks every 15 degrees on the upper half.
    final tick = Paint()
      ..strokeWidth = r * 0.05
      ..color = R3Colors.lcdDim;
    for (var a = -60; a <= 60; a += 15) {
      final rad = (a - 90) * math.pi / 180;
      final dir = Offset(math.cos(rad), math.sin(rad));
      canvas.drawLine(c + dir * r * 0.78, c + dir * r * 0.92, tick);
    }
    final t = tilt;
    if (t == null) return;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(t * math.pi / 180);
    canvas.drawLine(
      Offset(-r * 0.7, 0),
      Offset(r * 0.7, 0),
      Paint()
        ..strokeWidth = r * 0.09
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
    canvas.drawCircle(Offset.zero, r * 0.12, Paint()..color = color);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TiltPainter old) => old.tilt != tilt || old.color != color;
}

/// Top view of the robot with parking-sensor arcs front and rear.
class _ProximityPainter extends CustomPainter {
  _ProximityPainter({
    required this.front,
    required this.rear,
    required this.frontStatus,
    required this.rearStatus,
    required this.irLeft,
    required this.irRight,
    required this.direction,
  });

  final int? front;
  final int? rear;
  final SensorStatus frontStatus;
  final SensorStatus rearStatus;
  final SensorStatus irLeft;
  final SensorStatus irRight;
  final Direction? direction;

  static const _bars = 4;

  /// Closer obstacle = more bars lit.
  int _lit(int? cm) => cm == null || cm < 0 ? 0 : ((100 - cm.clamp(0, 100)) / 25).ceil().clamp(0, _bars);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final bodyW = math.min(size.width * 0.3, size.height * 0.24);
    final bodyH = bodyW * 1.35;
    final body = Rect.fromCenter(center: c, width: bodyW, height: bodyH);

    // Wheels.
    final wheel = Paint()..color = R3Colors.lcdDim;
    for (final dx in [-1.0, 1.0]) {
      for (final dy in [-1.0, 1.0]) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: c + Offset(dx * (bodyW / 2 + bodyW * 0.1), dy * bodyH * 0.28),
              width: bodyW * 0.16,
              height: bodyH * 0.3,
            ),
            Radius.circular(bodyW * 0.05),
          ),
          wheel,
        );
      }
    }
    // Body.
    canvas.drawRRect(
      RRect.fromRectAndRadius(body, Radius.circular(bodyW * 0.18)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = bodyW * 0.07
        ..color = R3Colors.lcd,
    );
    // Heading arrow inside the body.
    final arrowColor = direction == null ? R3Colors.lcdDim : R3Colors.lcd;
    final angle = switch (direction) {
      Direction.right => math.pi / 2,
      Direction.backward => math.pi,
      Direction.left => -math.pi / 2,
      _ => 0.0,
    };
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(angle);
    final s = bodyW * 0.22;
    canvas.drawPath(
      Path()
        ..moveTo(0, -s)
        ..lineTo(s * 0.8, s * 0.6)
        ..lineTo(0, s * 0.2)
        ..lineTo(-s * 0.8, s * 0.6)
        ..close(),
      Paint()..color = arrowColor,
    );
    canvas.restore();

    // Parking-sensor arcs.
    final gap = bodyH * 0.13;
    final stroke = bodyH * 0.075;
    void arcs(bool isFront, int? cm, SensorStatus status) {
      final lit = _lit(cm);
      final color = _statusColor(status == SensorStatus.unknown ? SensorStatus.ok : status);
      final anchor = isFront ? body.topCenter : body.bottomCenter;
      for (var i = 0; i < _bars; i++) {
        final radius = bodyW * 0.42 + (i + 1) * gap;
        final rect = Rect.fromCircle(center: anchor, radius: radius);
        // Nearest bar (i = 0) lights first.
        final on = i < lit;
        canvas.drawArc(
          rect,
          isFront ? -math.pi * 0.78 : math.pi * 0.22,
          math.pi * 0.56,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = stroke
            ..strokeCap = StrokeCap.round
            ..color = on ? color : R3Colors.lcdDim,
        );
      }
      // Distance readout beyond the arcs.
      final label = TextPainter(
        text: TextSpan(
          text: cm == null ? '--' : '${cm}cm',
          style: _lcdText(bodyH * 0.2, color: cm == null ? R3Colors.lcdDim : color),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final dy = bodyW * 0.42 + (_bars + 1) * gap + label.height * 0.2;
      final pos = isFront
          ? anchor - Offset(label.width / 2, dy + label.height * 0.6)
          : anchor + Offset(-label.width / 2, dy - label.height * 0.4);
      label.paint(canvas, pos);
    }

    arcs(true, front, frontStatus);
    arcs(false, rear, rearStatus);

    // IR sensors on the front corners.
    void irDot(Offset p, SensorStatus st) {
      final r = bodyW * 0.09;
      if (st == SensorStatus.alert) {
        canvas.drawCircle(p, r * 1.8, Paint()..color = R3Colors.lcdAlert.withAlpha(0x55));
        canvas.drawCircle(p, r, Paint()..color = R3Colors.lcdAlert);
      } else {
        canvas.drawCircle(
          p,
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = r * 0.45
            ..color = st == SensorStatus.unknown ? R3Colors.lcdDim : R3Colors.lcd,
        );
      }
    }

    irDot(body.topLeft + Offset(bodyW * 0.16, bodyH * 0.13), irLeft);
    irDot(body.topRight + Offset(-bodyW * 0.16, bodyH * 0.13), irRight);
  }

  @override
  bool shouldRepaint(_ProximityPainter old) => true;
}
