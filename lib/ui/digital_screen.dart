import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../robot/controller.dart';
import '../robot/fleet.dart';
import '../robot/protocol.dart';
import '../robot/robot_link.dart';
import '../robot/safety.dart';
import '../theme.dart';

/// The centre "instrument" display: a glowing LCD with seven-segment speed,
/// a parking-sensor style proximity view, tilt and temperature gauges.
class DigitalScreen extends StatelessWidget {
  const DigitalScreen({
    super.key,
    required this.controller,
    this.tag = 'A',
    this.locked = false,
    this.reconnecting = false,
    this.peer,
  });

  final RobotController controller;

  /// Which robot is shown (A or B).
  final String tag;
  final bool locked;
  final bool reconnecting;

  /// The other robot, shown as a mini status in BOTH mode.
  final RobotSlot? peer;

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
              SizedBox(
                height: u * 9,
                child: _StatusBar(
                  c: c,
                  u: u,
                  battery: t.battery,
                  batteryStatus: s.battery,
                  tag: tag,
                  locked: locked,
                  reconnecting: reconnecting,
                  peer: peer,
                ),
              ),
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
  const _StatusBar({
    required this.c,
    required this.u,
    required this.battery,
    required this.batteryStatus,
    required this.tag,
    required this.locked,
    required this.reconnecting,
    required this.peer,
  });

  final RobotController c;
  final double u;
  final int? battery;
  final SensorStatus batteryStatus;
  final String tag;
  final bool locked;
  final bool reconnecting;
  final RobotSlot? peer;

  @override
  Widget build(BuildContext context) {
    final linked = c.isConnected;
    final name = switch (c.linkState) {
      LinkState.connected => (c.robotName ?? '').toUpperCase(),
      LinkState.connecting => 'LINKING',
      LinkState.disconnected => reconnecting ? 'RECONNECTING' : 'NO LINK',
    };
    final fs = u * 5.2;
    final p = peer;
    return Row(
      children: [
        // Robot tag (A / B); a small lock when the robot is locked.
        Container(
          padding: EdgeInsets.symmetric(horizontal: u * 1.6, vertical: u * 0.4),
          decoration: BoxDecoration(
            color: R3Colors.lcd.withAlpha(0x22),
            borderRadius: BorderRadius.circular(u * 1.5),
            border: Border.all(color: R3Colors.lcd.withAlpha(0x88)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(tag, style: _lcdText(fs)),
              if (locked) ...[
                SizedBox(width: u * 0.8),
                Icon(Icons.lock, size: u * 4.2, color: R3Colors.lcd),
              ],
            ],
          ),
        ),
        SizedBox(width: u * 2),
        // In BOTH mode the peer strip needs the room; the name stays readable.
        if (p == null) ...[
          Icon(linked ? Icons.bluetooth_connected : Icons.bluetooth_disabled,
              size: u * 6.5, color: linked ? R3Colors.lcd : R3Colors.lcdDim),
          SizedBox(width: u * 1.5),
        ],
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
              if (p == null) ...[
                SizedBox(width: u * 2.5),
                CustomPaint(size: Size(u * 7, u * 5.5), painter: _SignalPainter(linked ? c.rssi : null)),
              ],
            ],
          ),
        ),
        // In BOTH mode: the other robot's link and battery, tap screen to swap.
        if (p != null) ...[
          SizedBox(width: u * 1.5),
          Icon(Icons.swap_horiz, size: u * 5.5, color: R3Colors.lcd.withAlpha(0xAA)),
          SizedBox(width: u * 0.8),
          Text(p.label,
              style: _lcdText(fs * 0.85,
                  color: p.controller.isConnected ? R3Colors.lcd : R3Colors.lcdDim)),
          SizedBox(width: u * 0.8),
          SevenSegment(
            text: _digits(p.controller.telemetryFresh ? p.controller.telemetry.battery : null, 3),
            height: u * 4.2,
            color: p.controller.isConnected ? R3Colors.lcd : R3Colors.lcdDim,
          ),
          SizedBox(width: u * 3),
        ],
        Icon(Icons.lightbulb, size: u * 6, color: c.light ? R3Colors.lcdWarn : R3Colors.lcdDim,
            shadows: c.light ? const [Shadow(color: R3Colors.lcdWarn, blurRadius: 10)] : null),
        SizedBox(width: u * 3),
        CustomPaint(
          size: Size(u * 11, u * 5.5),
          painter: _BatteryPainter(battery, _statusColor(batteryStatus == SensorStatus.unknown ? SensorStatus.ok : batteryStatus)),
        ),
        SizedBox(width: u * 1.5),
        SevenSegment(text: _digits(battery, 3), height: u * 5),
        SizedBox(width: u * 0.6),
        Text('%', style: _lcdText(fs * 0.8)),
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
      'FWD-R' => (Icons.north_east, R3Colors.lcd),
      'RIGHT' => (Icons.east, R3Colors.lcd),
      'BACK-R' => (Icons.south_east, R3Colors.lcd),
      'BACK' => (Icons.south, R3Colors.lcd),
      'BACK-L' => (Icons.south_west, R3Colors.lcd),
      'LEFT' => (Icons.west, R3Colors.lcd),
      'FWD-L' => (Icons.north_west, R3Colors.lcd),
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
        _Reading(
          u: u,
          label: 'TILT',
          digits: _digits(tilt?.abs(), 2),
          unit: '°',
          color: _statusColor(tiltStatus == SensorStatus.unknown ? SensorStatus.ok : tiltStatus),
        ),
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
        _Reading(
          u: u,
          label: 'TEMP',
          digits: _digits(temp, 2),
          unit: '°C',
          color: _statusColor(tempStatus == SensorStatus.unknown ? SensorStatus.ok : tempStatus),
        ),
        SizedBox(height: u * 2),
      ],
    );
  }
}

/// Right-aligned digits for the seven-segment display; '-' when unknown.
String _digits(int? v, int width) =>
    v == null ? '-' * math.min(width, 2) : v.clamp(0, 999).toString().padLeft(width);

/// "LABEL 88 unit" with the number in seven-segment digits.
class _Reading extends StatelessWidget {
  const _Reading({
    required this.u,
    required this.label,
    required this.digits,
    required this.unit,
    required this.color,
  });

  final double u;
  final String label;
  final String digits;
  final String unit;
  final Color color;

  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(label, style: _lcdText(u * 3.8, color: color.withAlpha(0xBB), spacing: 0.2)),
            SizedBox(width: u * 1.5),
            SevenSegment(text: digits, height: u * 6.5, color: color),
            SizedBox(width: u * 0.6),
            Text(unit, style: _lcdText(u * 4, color: color)),
          ],
        ),
      );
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

// Bits: a=top, b=top-right, c=bottom-right, d=bottom, e=bottom-left,
// f=top-left, g=middle.
const _segmentMap = {
  '0': 0x3F, '1': 0x06, '2': 0x5B, '3': 0x4F, '4': 0x66,
  '5': 0x6D, '6': 0x7D, '7': 0x07, '8': 0x7F, '9': 0x6F, '-': 0x40, ' ': 0x00,
};

class _SevenSegmentPainter extends CustomPainter {
  _SevenSegmentPainter(this.text, this.digitW, this.gap, this.color);

  final String text;
  final double digitW;
  final double gap;
  final Color color;


  @override
  void paint(Canvas canvas, Size size) =>
      paintSevenSegment(canvas, Offset.zero, text, size.height, color, digitW: digitW, gap: gap);

  @override
  bool shouldRepaint(_SevenSegmentPainter old) =>
      old.text != text || old.color != color || old.digitW != digitW;
}

/// Width of [text] drawn by [paintSevenSegment] at height [h].
double sevenSegmentWidth(String text, double h) =>
    text.length * h * 0.56 + (text.length - 1) * h * 0.14;

/// Draws [text] as glowing seven-segment digits with its top-left at [origin].
/// Usable from any painter.
void paintSevenSegment(Canvas canvas, Offset origin, String text, double h, Color color,
    {double? digitW, double? gap}) {
  {
    final w = digitW ?? h * 0.56;
    final gp = gap ?? h * 0.14;
    final t = h * 0.11;
    final g = t * 0.22;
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
      final bits = _segmentMap[text[i]] ?? 0;
      canvas.save();
      canvas.translate(origin.dx + i * (w + gp), origin.dy);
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
    final angle = (direction?.degrees ?? 0) * math.pi / 180;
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
      // Distance readout beyond the arcs, in seven-segment digits + "cm".
      final digitH = bodyH * 0.27;
      final txt = cm == null ? '--' : cm.clamp(0, 999).toString();
      final col = cm == null ? R3Colors.lcdDim : color;
      final unit = TextPainter(
        text: TextSpan(text: 'cm', style: _lcdText(digitH * 0.6, color: col)),
        textDirection: TextDirection.ltr,
      )..layout();
      final totalW = sevenSegmentWidth(txt, digitH) + digitH * 0.15 + unit.width;
      final dy = bodyW * 0.42 + (_bars + 1) * gap;
      final top = isFront ? anchor.dy - dy - digitH * 1.05 : anchor.dy + dy - digitH * 0.15;
      final left = anchor.dx - totalW / 2;
      paintSevenSegment(canvas, Offset(left, top), txt, digitH, col);
      unit.paint(canvas,
          Offset(left + sevenSegmentWidth(txt, digitH) + digitH * 0.15, top + digitH - unit.height));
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
