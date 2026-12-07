import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:r3_controller/robot/controller.dart';
import 'package:r3_controller/robot/robot_link.dart';
import 'package:r3_controller/theme.dart';
import 'package:r3_controller/ui/controller_screen.dart';
import 'package:r3_controller/ui/digital_screen.dart';
import 'package:r3_controller/ui/joystick.dart';

/// A connected robot that just records what the app sends.
class FakeLink implements RobotLink {
  final sent = <String>[];
  final _lines = StreamController<String>.broadcast();

  @override
  String get name => 'TEST-R3';
  @override
  final ValueNotifier<LinkState> state = ValueNotifier(LinkState.connected);
  @override
  final ValueNotifier<int?> rssi = ValueNotifier(-50);
  @override
  Stream<String> get lines => _lines.stream;
  @override
  Future<void> send(String line) async => sent.add(line);
  @override
  Future<void> disconnect() async => state.value = LinkState.disconnected;

  void emit(String line) => _lines.add(line);
}

Future<void> pumpScreen(WidgetTester tester, RobotController c) async {
  tester.view.physicalSize = const Size(2400, 1080);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: buildR3Theme(),
    home: ControllerScreen(controller: c),
  ));
}

/// Unmount first, then dispose, so no timers or listeners outlive the test.
Future<void> finish(WidgetTester tester, RobotController c) async {
  await tester.pumpWidget(const SizedBox());
  c.dispose();
}

void main() {
  testWidgets('white layout renders joystick, digital screen and controls',
      (tester) async {
    final c = RobotController();
    await pumpScreen(tester, c);

    for (final label in [
      'INSPECTION ROBOT · R3',
      'CONNECT',
      'SPEED',
      'SPD −',
      'SPD +',
      'LIGHT',
      'HORN',
      'MANUAL',
      'TEST',
      'E-STOP',
      'NO LINK - TAP CONNECT',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.byType(R3Joystick), findsOneWidget);
    expect(find.byType(DigitalScreen), findsOneWidget);
    expect(find.byType(SevenSegment), findsOneWidget);
    expect(tester.takeException(), isNull);
    await finish(tester, c);
  });

  testWidgets('speed buttons change speed and E-STOP latches', (tester) async {
    final c = RobotController();
    await pumpScreen(tester, c);

    await tester.tap(find.text('SPD +'));
    await tester.pump();
    expect(c.speed, 70);

    await tester.tap(find.text('E-STOP'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(c.estop, isTrue);
    expect(find.text('HOLD TO RESET'), findsOneWidget);
    expect(find.text('E-STOP ACTIVE'), findsOneWidget);
    await finish(tester, c);
  });

  testWidgets('dragging the joystick up drives forward, release stops',
      (tester) async {
    final c = RobotController();
    final link = FakeLink();
    c.attach(link);
    await pumpScreen(tester, c);

    final center = tester.getCenter(find.byType(R3Joystick));
    final gesture = await tester.startGesture(center);
    await gesture.moveBy(const Offset(0, -90));
    await tester.pump();
    expect(link.sent, contains('MOVE:F'));
    expect(c.commandLabel, 'FWD');

    await gesture.up();
    await tester.pump();
    expect(link.sent.last, 'MOVE:S');
    expect(c.commandLabel, 'STOP');

    await tester.pump(const Duration(milliseconds: 300)); // spring-back
    await finish(tester, c);
  });

  testWidgets('front obstacle blocks the joystick from driving forward',
      (tester) async {
    final c = RobotController();
    final link = FakeLink();
    c.attach(link);
    await pumpScreen(tester, c);
    link.emit('TEL:BAT=90;FRONT=10;REAR=80;IRL=0;IRR=0;TILT=2;TEMP=30');
    await tester.pump();

    final center = tester.getCenter(find.byType(R3Joystick));
    final gesture = await tester.startGesture(center);
    await gesture.moveBy(const Offset(0, -90));
    await tester.pump();
    expect(link.sent, isNot(contains('MOVE:F')));
    expect(c.commandLabel, 'BLOCKED');
    expect(find.text('FRONT OBSTACLE'), findsOneWidget);

    await gesture.up();
    await tester.pump(const Duration(milliseconds: 300));
    await finish(tester, c);
  });
}
