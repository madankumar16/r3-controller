import 'package:flutter_test/flutter_test.dart';
import 'package:r3_controller/robot/protocol.dart';
import 'package:r3_controller/robot/safety.dart';

void main() {
  test('parses a telemetry line', () {
    final msg = parseLine('TEL:BAT=91;FRONT=42;REAR=61;IRL=0;IRR=1;TILT=3;TEMP=34.6');
    expect(msg, isA<TelemetryMessage>());
    final t = Telemetry.empty.merge((msg as TelemetryMessage).fields);
    expect(t.battery, 91);
    expect(t.frontCm, 42);
    expect(t.irLeftBlocked, isFalse);
    expect(t.irRightBlocked, isTrue);
    expect(t.tempC, 35);
  });

  test('partial telemetry keeps previous values', () {
    final first = Telemetry.empty.merge({'BAT': '80', 'FRONT': '50'});
    final next = first.merge({'FRONT': '30'});
    expect(next.battery, 80);
    expect(next.frontCm, 30);
  });

  test('parses test results', () {
    final pass = parseLine('TEST:PASS') as TestResultMessage;
    expect(pass.passed, isTrue);
    final fail = parseLine('TEST:FAIL:FRONT NO ECHO') as TestResultMessage;
    expect(fail.passed, isFalse);
    expect(fail.detail, 'FRONT NO ECHO');
  });

  test('reassembles lines split across BLE packets', () {
    final lines = <String>[];
    final a = LineAssembler(lines.add);
    a.add('TEL:BAT=9'.codeUnits);
    a.add('1;FRONT=42\r\nTEST:'.codeUnits);
    a.add('PASS\n'.codeUnits);
    expect(lines, ['TEL:BAT=91;FRONT=42', 'TEST:PASS']);
  });

  test('commands', () {
    expect(Cmd.move(Direction.forward), 'MOVE:F');
    expect(Cmd.move(null), 'MOVE:S');
    expect(Cmd.speed(60), 'SPD:60');
    expect(Cmd.mode(manual: true), 'MODE:MANUAL');
  });

  test('front obstacle blocks forward only', () {
    final s = SafetyReport.from(const Telemetry(frontCm: 10, rearCm: 80));
    expect(s.allows(Direction.forward), isFalse);
    expect(s.allows(Direction.backward), isTrue);
    expect(s.allows(Direction.left), isTrue);
    expect(s.alerts, contains('FRONT OBSTACLE'));
  });

  test('tilt limit blocks everything', () {
    final s = SafetyReport.from(const Telemetry(tiltDeg: -30));
    for (final d in Direction.values) {
      expect(s.allows(d), isFalse);
    }
  });

  test('unknown sensors do not block', () {
    final s = SafetyReport.from(Telemetry.empty);
    for (final d in Direction.values) {
      expect(s.allows(d), isTrue);
    }
  });
}
