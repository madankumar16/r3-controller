// Real-time micro-benchmarks for the paper's evaluation section.
//
// Run with:  flutter test benchmark/controller_bench_test.dart
//
// Uses plain test() (real clock, not fake async). The robot is a FakeLink
// that timestamps every line the controller sends, so these numbers cover
// the app-side pipeline only - not the BLE radio or the robot firmware.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:r3_controller/robot/controller.dart';
import 'package:r3_controller/robot/protocol.dart';
import 'package:r3_controller/robot/robot_link.dart';
import 'package:r3_controller/robot/safety.dart';

class TimedLink implements RobotLink {
  final clock = Stopwatch()..start();
  final sent = <(int, String)>[]; // (microseconds, line)
  final _lines = StreamController<String>.broadcast();
  void Function(String line)? onSend;

  @override
  String get name => 'BENCH';
  @override
  final ValueNotifier<LinkState> state = ValueNotifier(LinkState.connected);
  @override
  final ValueNotifier<int?> rssi = ValueNotifier(-50);
  @override
  Stream<String> get lines => _lines.stream;
  @override
  SavedDevice? get saved => null;
  @override
  Future<void> send(String line) async {
    sent.add((clock.elapsedMicroseconds, line));
    onSend?.call(line);
  }

  @override
  Future<void> disconnect() async => state.value = LinkState.disconnected;
  void emit(String line) => _lines.add(line);
}

Map<String, num> stats(List<num> xs) {
  final s = [...xs]..sort();
  final mean = s.reduce((a, b) => a + b) / s.length;
  final sd = sqrt(s.map((x) => (x - mean) * (x - mean)).reduce((a, b) => a + b) / s.length);
  num pct(double p) => s[min(s.length - 1, (p * s.length).floor())];
  return {
    'n': s.length,
    'mean': mean,
    'sd': sd,
    'min': s.first,
    'p50': pct(0.50),
    'p95': pct(0.95),
    'p99': pct(0.99),
    'max': s.last,
  };
}

String fmt(Map<String, num> m) =>
    m.map((k, v) => MapEntry(k, v is double ? double.parse(v.toStringAsFixed(3)) : v)).toString();

final results = <String, Object>{};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDownAll(() {
    final out = File('benchmark/results.json');
    out.writeAsStringSync(const JsonEncoder.withIndent('  ').convert({
      'platform': '${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
      'dart': Platform.version.split(' ').first,
      'processors': Platform.numberOfProcessors,
      ...results,
    }));
    // ignore: avoid_print
    print('wrote ${out.path}');
  });

  test('heartbeat period: idle PING and held MOVE', () async {
    final c = RobotController();
    final link = TimedLink();
    c.attach(link);
    await Future<void>.delayed(const Duration(milliseconds: 300));

    link.sent.clear();
    await Future<void>.delayed(const Duration(seconds: 10));
    final pings = link.sent.where((e) => e.$2 == Cmd.ping).map((e) => e.$1).toList();

    c.steer(Direction.forward);
    link.sent.clear();
    await Future<void>.delayed(const Duration(seconds: 10));
    final moves = link.sent.where((e) => e.$2 == 'MOVE:F').map((e) => e.$1).toList();
    c.steer(null);

    List<num> gaps(List<int> t) => [for (var i = 1; i < t.length; i++) (t[i] - t[i - 1]) / 1000.0];
    final idle = stats(gaps(pings));
    final held = stats(gaps(moves));
    results['heartbeat_idle_ms'] = idle;
    results['heartbeat_moving_ms'] = held;
    // ignore: avoid_print
    print('heartbeat idle ms  ${fmt(idle)}\nheartbeat moving ms ${fmt(held)}');

    // Channel load from the measured message rate and payload sizes.
    final pingBytes = utf8.encode('${Cmd.ping}\n').length;
    final moveBytes = utf8.encode('${Cmd.move(Direction.forward)}\n').length;
    results['payload_bytes'] = {
      'PING': pingBytes,
      'MOVE': moveBytes,
      'SPD:100': utf8.encode('SPD:100\n').length,
      'MODE:MANUAL': utf8.encode('MODE:MANUAL\n').length,
      'TEL_example': utf8.encode('TEL:BAT=91;FRONT=42;REAR=61;IRL=0;IRR=0;TILT=3;TEMP=34\n').length,
    };
    results['uplink_bytes_per_s'] = {
      'idle': 1000 / (idle['mean']!) * pingBytes,
      'moving': 1000 / (held['mean']!) * moveBytes,
    };
    expect(idle['mean']!, closeTo(150, 10));
    c.dispose();
  }, timeout: const Timeout(Duration(seconds: 60)));

  test('input-to-command latency (joystick steer -> MOVE written)', () async {
    final c = RobotController();
    final link = TimedLink();
    c.attach(link);
    final samples = <num>[];
    for (var i = 0; i < 5000; i++) {
      final d = i.isEven ? Direction.forward : Direction.left;
      final before = link.sent.length;
      final t0 = link.clock.elapsedMicroseconds;
      c.steer(d);
      // send() is called synchronously inside steer(); find the MOVE line.
      final hit = link.sent.skip(before).firstWhere((e) => e.$2 == Cmd.move(d));
      samples.add(hit.$1 - t0);
      if (i % 500 == 0) await Future<void>.delayed(Duration.zero);
    }
    final s = stats(samples);
    results['input_to_command_us'] = s;
    // ignore: avoid_print
    print('input->command us  ${fmt(s)}');
    c.dispose();
  });

  test('telemetry processing cost (parse + merge + safety)', () {
    const line = 'TEL:BAT=91;FRONT=42;REAR=61;IRL=0;IRR=0;TILT=3;TEMP=34';
    var t = Telemetry.empty;
    // Warm up the JIT.
    for (var i = 0; i < 20000; i++) {
      t = t.merge((parseLine(line) as TelemetryMessage).fields);
      SafetyReport.from(t);
    }
    const n = 200000;
    final sw = Stopwatch()..start();
    for (var i = 0; i < n; i++) {
      t = t.merge((parseLine(line) as TelemetryMessage).fields);
      SafetyReport.from(t).allows(Direction.forward);
    }
    sw.stop();
    final perLineUs = sw.elapsedMicroseconds / n;
    results['telemetry_us_per_line'] = perLineUs;
    // ignore: avoid_print
    print('telemetry us/line  ${perLineUs.toStringAsFixed(3)}');

    // Line reassembly for 20-byte HM-10 notifications.
    final bytes = utf8.encode('$line\n');
    final chunks = <List<int>>[
      for (var i = 0; i < bytes.length; i += 20) bytes.sublist(i, min(i + 20, bytes.length)),
    ];
    var got = 0;
    final asm = LineAssembler((_) => got++);
    final sw2 = Stopwatch()..start();
    for (var i = 0; i < n; i++) {
      for (final ch in chunks) {
        asm.add(ch);
      }
    }
    sw2.stop();
    results['hm10_notifications_per_telemetry_line'] = chunks.length;
    results['reassembly_us_per_line'] = sw2.elapsedMicroseconds / n;
    expect(got, n);
  });

  test('safety reaction: obstacle telemetry -> MOVE:S', () async {
    final samples = <num>[];
    for (var i = 0; i < 1000; i++) {
      final c = RobotController();
      final link = TimedLink();
      c.attach(link);
      link.emit('TEL:BAT=90;FRONT=80;REAR=80;IRL=0;IRR=0;TILT=2;TEMP=30');
      await Future<void>.delayed(Duration.zero);
      c.steer(Direction.forward);
      final stopped = Completer<int>();
      link.onSend = (l) {
        if (l == 'MOVE:S' && !stopped.isCompleted) stopped.complete(link.clock.elapsedMicroseconds);
      };
      final t0 = link.clock.elapsedMicroseconds;
      link.emit('TEL:FRONT=12');
      final t1 = await stopped.future;
      samples.add(t1 - t0);
      c.dispose();
    }
    final s = stats(samples);
    results['obstacle_to_stop_us'] = s;
    // ignore: avoid_print
    print('obstacle->stop us  ${fmt(s)}');
  });

  test('estop latency and reset rules', () async {
    final c = RobotController();
    final link = TimedLink();
    c.attach(link);
    c.steer(Direction.forward);
    final t0 = link.clock.elapsedMicroseconds;
    c.emergencyStop();
    final estopAt = link.sent.firstWhere((e) => e.$2 == Cmd.estop).$1;
    results['estop_command_us'] = estopAt - t0;

    // Reset within 1 s is ignored; joystick input during E-STOP sends nothing.
    c.resetEmergencyStop();
    final ignoredEarlyReset = c.estop;
    final before = link.sent.length;
    c.steer(Direction.forward);
    final movedDuringEstop = link.sent.skip(before).any((e) => e.$2 == 'MOVE:F');
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    c.steer(null);
    c.resetEmergencyStop();
    // After reset the robot stays stopped until a new joystick input.
    await Future<void>.delayed(const Duration(milliseconds: 400));
    final movedAfterReset = link.sent.any((e) => e.$2 == 'MOVE:F' && e.$1 > estopAt);
    results['estop_rules'] = {
      'early_reset_ignored': ignoredEarlyReset,
      'move_sent_while_latched': movedDuringEstop,
      'move_sent_after_reset_without_input': movedAfterReset,
    };
    expect(ignoredEarlyReset, isTrue);
    expect(movedDuringEstop, isFalse);
    expect(movedAfterReset, isFalse);
    c.dispose();
  });
}
