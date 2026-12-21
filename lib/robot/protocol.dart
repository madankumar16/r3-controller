/// Wire protocol between the app and the R3 robot.
///
/// Every message is one ASCII line terminated by '\n'.
///
/// App -> robot:
///   MOVE:F | MOVE:B | MOVE:L | MOVE:R | MOVE:S   drive / stop
///   MOVE:FL | MOVE:FR | MOVE:BL | MOVE:BR         diagonals (8-way stick)
///   SPD:<10-100>                                 speed percent
///   LIGHT:1 | LIGHT:0                            (not sent by the app now)
///   HORN:1  | HORN:0                             held while pressed
///   MODE:MANUAL | MODE:AUTO
///   TEST                                         run sensor self-test (not sent by the app now)
///   ESTOP | RESET                                latch / clear emergency stop
///   PING                                         heartbeat when idle
///
/// While connected the app sends a MOVE or PING every 150 ms. The robot must
/// stop its motors if it hears nothing for 500 ms (deadman).
///
/// Robot -> app:
///   TEL:BAT=91;FRONT=42;REAR=61;IRL=0;IRR=0;TILT=3;TEMP=34
///     optional: LINE=010 (tape sensors L C R, raw), RPML, RPMR (wheel speed),
///     GAS (MQ2, mV), GA=1 (gas alert), HA=1 (hotter than the room),
///     AUTO=OFF|WAIT|RUN (auto drive: off, waiting for the tape, driving)
///   TEST:PASS  |  TEST:FAIL:<reason>
library;

import 'dart:convert';

/// Eight drive directions, declared clockwise from straight ahead so that
/// `Direction.values[i]` sits at `i * 45` degrees.
enum Direction {
  forward('F', 'FWD', 0),
  forwardRight('FR', 'FWD-R', 45),
  right('R', 'RIGHT', 90),
  backwardRight('BR', 'BACK-R', 135),
  backward('B', 'BACK', 180),
  backwardLeft('BL', 'BACK-L', 225),
  left('L', 'LEFT', 270),
  forwardLeft('FL', 'FWD-L', 315);

  const Direction(this.code, this.label, this.degrees);
  final String code;
  final String label;

  /// Compass angle, clockwise from straight ahead.
  final int degrees;

  bool get isForward => code.startsWith('F');
  bool get isBackward => code.startsWith('B');
}

abstract final class Cmd {
  static String move(Direction? d) => 'MOVE:${d?.code ?? 'S'}';
  static String speed(int percent) => 'SPD:$percent';
  static String light(bool on) => 'LIGHT:${on ? 1 : 0}';
  static String horn(bool on) => 'HORN:${on ? 1 : 0}';
  static String mode({required bool manual}) =>
      'MODE:${manual ? 'MANUAL' : 'AUTO'}';
  static const test = 'TEST';
  static const estop = 'ESTOP';
  static const reset = 'RESET';
  static const ping = 'PING';
}

sealed class RobotMessage {
  const RobotMessage();
}

class TelemetryMessage extends RobotMessage {
  const TelemetryMessage(this.fields);
  final Map<String, String> fields;
}

class TestResultMessage extends RobotMessage {
  const TestResultMessage({required this.passed, this.detail = ''});
  final bool passed;
  final String detail;
}

class UnknownMessage extends RobotMessage {
  const UnknownMessage(this.line);
  final String line;
}

RobotMessage parseLine(String raw) {
  final line = raw.trim();
  final upper = line.toUpperCase();
  if (upper.startsWith('TEL:')) {
    final fields = <String, String>{};
    for (final part in line.substring(4).split(';')) {
      final i = part.indexOf('=');
      if (i <= 0) continue;
      fields[part.substring(0, i).trim().toUpperCase()] =
          part.substring(i + 1).trim();
    }
    return TelemetryMessage(fields);
  }
  if (upper.startsWith('TEST:')) {
    final rest = line.substring(5);
    final colon = rest.indexOf(':');
    return TestResultMessage(
      passed: rest.toUpperCase().startsWith('PASS'),
      detail: colon >= 0 ? rest.substring(colon + 1).trim() : '',
    );
  }
  return UnknownMessage(line);
}

/// Latest known sensor values. Null means "never reported".
class Telemetry {
  const Telemetry({
    this.battery,
    this.frontCm,
    this.rearCm,
    this.irLeftBlocked,
    this.irRightBlocked,
    this.tiltDeg,
    this.tempC,
    this.line,
    this.rpmLeft,
    this.rpmRight,
    this.gasMv,
    this.gasAlert = false,
    this.heatAlert = false,
    this.auto,
  });

  static const empty = Telemetry();

  final int? battery;
  final int? frontCm;
  final int? rearCm;
  final bool? irLeftBlocked;
  final bool? irRightBlocked;
  final int? tiltDeg;
  final int? tempC;

  /// Raw tape sensors, left / centre / right, e.g. "010". These look at the
  /// floor and are not obstacles, so they never block driving.
  final String? line;
  final int? rpmLeft;
  final int? rpmRight;
  final int? gasMv;
  final bool gasAlert;
  final bool heatAlert;

  /// Auto drive as the robot reports it: OFF, WAIT or RUN. Null = not reported.
  final String? auto;

  bool get hasExtraSensors =>
      line != null || rpmLeft != null || rpmRight != null || gasMv != null;

  /// Returns a copy updated with the keys present in [f]; others are kept.
  Telemetry merge(Map<String, String> f) {
    int? i(String k, int? old) {
      final v = f[k];
      if (v == null) return old;
      return double.tryParse(v)?.round() ?? old;
    }

    bool? b(String k, bool? old) {
      final v = f[k];
      if (v == null) return old;
      return v == '1' || v.toUpperCase() == 'TRUE';
    }

    return Telemetry(
      battery: i('BAT', battery),
      frontCm: i('FRONT', frontCm),
      rearCm: i('REAR', rearCm),
      irLeftBlocked: b('IRL', irLeftBlocked),
      irRightBlocked: b('IRR', irRightBlocked),
      tiltDeg: i('TILT', tiltDeg),
      tempC: i('TEMP', tempC),
      line: f['LINE'] ?? line,
      rpmLeft: i('RPML', rpmLeft),
      rpmRight: i('RPMR', rpmRight),
      gasMv: i('GAS', gasMv),
      gasAlert: b('GA', gasAlert) ?? false,
      heatAlert: b('HA', heatAlert) ?? false,
      auto: f['AUTO'] ?? auto,
    );
  }
}

/// Reassembles '\n'-terminated lines from BLE notifications, which may split
/// a line across packets (HM-10 sends 20 bytes at a time).
class LineAssembler {
  LineAssembler(this.onLine);

  final void Function(String line) onLine;
  String _pending = '';

  void add(List<int> bytes) {
    _pending += utf8.decode(bytes, allowMalformed: true);
    var idx = _pending.indexOf('\n');
    while (idx >= 0) {
      final line = _pending.substring(0, idx).replaceAll('\r', '').trim();
      if (line.isNotEmpty) onLine(line);
      _pending = _pending.substring(idx + 1);
      idx = _pending.indexOf('\n');
    }
    // Guard against a robot that never sends newlines.
    if (_pending.length > 512) _pending = '';
  }
}
