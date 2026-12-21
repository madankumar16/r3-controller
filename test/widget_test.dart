import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:r3_controller/robot/fleet.dart';
import 'package:r3_controller/robot/protocol.dart';
import 'package:r3_controller/robot/robot_link.dart';
import 'package:r3_controller/theme.dart';
import 'package:r3_controller/ui/controller_screen.dart';
import 'package:r3_controller/ui/digital_screen.dart';
import 'package:r3_controller/ui/dot_text.dart';
import 'package:r3_controller/ui/joystick.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Finds dot-matrix text.
Finder dot(String text) =>
    find.byWidgetPredicate((w) => w is DotText && w.text == text, description: 'DotText "$text"');

/// A connected robot that just records what the app sends.
class FakeLink implements RobotLink {
  FakeLink([this.id = 'fake']);

  final String id;
  final sent = <String>[];
  final _lines = StreamController<String>.broadcast();

  @override
  String get name => 'TEST-$id';
  @override
  final ValueNotifier<LinkState> state = ValueNotifier(LinkState.connected);
  @override
  final ValueNotifier<int?> rssi = ValueNotifier(-50);
  @override
  Stream<String> get lines => _lines.stream;
  @override
  SavedDevice get saved => SavedDevice(LinkKind.ble, id, name);
  @override
  Future<void> send(String line) async => sent.add(line);
  @override
  Future<void> disconnect() async => state.value = LinkState.disconnected;

  void emit(String line) => _lines.add(line);
  String? get lastMove => sent.lastWhere((l) => l.startsWith('MOVE:'), orElse: () => '');
}

Future<Fleet> newFleet([Map<String, Object> prefs = const {}]) async {
  SharedPreferences.setMockInitialValues(prefs);
  return Fleet(await SharedPreferences.getInstance());
}

Future<void> pumpScreen(WidgetTester tester, Fleet f) async {
  tester.view.physicalSize = const Size(2400, 1080);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: buildR3Theme(),
    home: ControllerScreen(fleet: f),
  ));
}

/// Unmount first, then dispose, so no timers or listeners outlive the test.
Future<void> finish(WidgetTester tester, Fleet f) async {
  await tester.pumpWidget(const SizedBox());
  f.dispose();
}

void main() {
  testWidgets('renders selector, joystick, digital screen and controls', (tester) async {
    final f = await newFleet();
    await pumpScreen(tester, f);

    for (final label in [
      'A', 'B', 'BOTH', 'CONNECT A', 'SPEED', 'SPD −', 'SPD +', 'TEMP',
      'HORN', 'MANUAL', 'AUTO', 'DRIVE', 'SWITCH ROBOT', 'E-STOP', 'NO LINK - TAP CONNECT',
    ]) {
      expect(dot(label), findsWidgets, reason: label);
    }
    expect(find.byType(R3Joystick), findsOneWidget);
    expect(find.byType(DigitalScreen), findsOneWidget);
    expect(find.byType(SevenSegment), findsWidgets);
    expect(tester.takeException(), isNull);
    await finish(tester, f);
  });

  testWidgets('joystick drives only the selected robot, BOTH drives both', (tester) async {
    final f = await newFleet();
    final la = FakeLink('a'), lb = FakeLink('b');
    f.a.attach(la);
    f.b.attach(lb);
    await pumpScreen(tester, f);
    final center = tester.getCenter(find.byType(R3Joystick));

    // Target A (default): only A moves.
    var g = await tester.startGesture(center);
    await g.moveBy(const Offset(0, -90));
    await tester.pump();
    expect(la.lastMove, 'MOVE:F');
    expect(lb.sent, isNot(contains('MOVE:F')));
    await g.up();
    await tester.pump(const Duration(milliseconds: 300));
    expect(la.lastMove, 'MOVE:S');

    // Target BOTH: both move together.
    await tester.tap(dot('BOTH'));
    await tester.pump();
    g = await tester.startGesture(center);
    await g.moveBy(const Offset(0, -90));
    await tester.pump();
    expect(la.lastMove, 'MOVE:F');
    expect(lb.lastMove, 'MOVE:F');
    await g.up();
    await tester.pump(const Duration(milliseconds: 300));
    expect(la.lastMove, 'MOVE:S');
    expect(lb.lastMove, 'MOVE:S');

    // Target B: only B moves.
    await tester.tap(find.descendant(of: find.byType(TargetSelector), matching: dot('B')));
    await tester.pump();
    final aBefore = la.sent.length;
    g = await tester.startGesture(center);
    await g.moveBy(const Offset(90, 0));
    await tester.pump();
    expect(lb.lastMove, 'MOVE:R');
    expect(la.sent.skip(aBefore), isNot(contains('MOVE:R')));
    await g.up();
    await tester.pump(const Duration(milliseconds: 300));
    await finish(tester, f);
  });

  testWidgets('8-way joystick: diagonals snap to the nearest of 8 lines', (tester) async {
    final f = await newFleet();
    final la = FakeLink('a');
    f.a.attach(la);
    await pumpScreen(tester, f);
    final center = tester.getCenter(find.byType(R3Joystick));

    // [drag offset, expected command]; slightly off-axis drags still snap.
    const cases = <(Offset, String)>[
      (Offset(64, -64), 'MOVE:FR'),
      (Offset(-70, -58), 'MOVE:FL'),
      (Offset(60, 66), 'MOVE:BR'),
      (Offset(-64, 64), 'MOVE:BL'),
      (Offset(12, -90), 'MOVE:F'),
      (Offset(-90, 15), 'MOVE:L'),
    ];
    for (final (offset, expected) in cases) {
      final g = await tester.startGesture(center);
      await g.moveBy(offset);
      await tester.pump();
      expect(la.lastMove, expected, reason: '$offset');
      await g.up();
      await tester.pump(const Duration(milliseconds: 300));
      expect(la.lastMove, 'MOVE:S');
    }
    await finish(tester, f);
  });

  testWidgets('E-STOP stops and latches both robots', (tester) async {
    final f = await newFleet();
    final la = FakeLink('a'), lb = FakeLink('b');
    f.a.attach(la);
    f.b.attach(lb);
    await pumpScreen(tester, f);

    await tester.tap(dot('E-STOP'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(la.sent, contains(Cmd.estop));
    expect(lb.sent, contains(Cmd.estop));
    expect(dot('HOLD TO RESET'), findsOneWidget);
    expect(dot('E-STOP ACTIVE'), findsOneWidget);
    await finish(tester, f);
  });

  testWidgets('front obstacle blocks forward on the joystick', (tester) async {
    final f = await newFleet();
    final la = FakeLink('a');
    f.a.attach(la);
    await pumpScreen(tester, f);
    la.emit('TEL:BAT=90;FRONT=10;REAR=80;IRL=0;IRR=0;TILT=2;TEMP=30');
    await tester.pump();

    final g = await tester.startGesture(tester.getCenter(find.byType(R3Joystick)));
    await g.moveBy(const Offset(0, -90));
    await tester.pump();
    expect(la.sent, isNot(contains('MOVE:F')));
    expect(f.a.controller.commandLabel, 'BLOCKED');
    expect(dot('FRONT OBSTACLE'), findsOneWidget);
    await g.up();
    await tester.pump(const Duration(milliseconds: 300));
    await finish(tester, f);
  });

  testWidgets('sensor row appears when the robot sends the readings', (tester) async {
    final f = await newFleet();
    final la = FakeLink('a');
    f.a.attach(la);
    await pumpScreen(tester, f);
    expect(dot('GAS 269'), findsNothing);
    la.emit('TEL:BAT=80;LINE=010;RPML=42;RPMR=40;GAS=269;GA=0;HA=0;TEMP=26.6');
    await tester.pump();
    await tester.pump();
    for (final label in ['IR 0 1 0', 'RPM L42 R40', 'GAS 269']) {
      expect(dot(label), findsOneWidget, reason: label);
    }
    expect(find.byWidgetPredicate((w) => w is SevenSegment && w.text == '27'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await finish(tester, f);
  });

  testWidgets('auto drive: starts, reports the robot state, blocks the joystick, stops on manual',
      (tester) async {
    final f = await newFleet();
    final la = FakeLink('a');
    f.a.attach(la);
    await pumpScreen(tester, f);

    await tester.tap(dot('DRIVE'));
    await tester.pump();
    expect(la.sent.last, 'MODE:AUTO');
    for (final (state, text) in [('WAIT', 'AUTO: PUT ROBOT ON TAPE'), ('RUN', 'AUTO DRIVING')]) {
      la.emit('TEL:BAT=80;AUTO=$state');
      await tester.pump();
      await tester.pump();
      expect(dot(text), findsOneWidget, reason: state);
    }

    final g = await tester.startGesture(tester.getCenter(find.byType(R3Joystick)));
    await g.moveBy(const Offset(0, -90));
    await tester.pump();
    expect(la.sent, isNot(contains('MOVE:F')));
    await g.up();

    await tester.tap(dot('MANUAL'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(la.sent, contains('MODE:MANUAL'));
    expect(f.a.controller.manual, isTrue);
    await finish(tester, f);
  });

  testWidgets('auto drive ends on E-STOP, an obstacle and a lost link', (tester) async {
    final f = await newFleet();
    final la = FakeLink('a');
    f.a.attach(la);
    await pumpScreen(tester, f);
    final c = f.a.controller;

    // E-STOP, then reset: still manual.
    c.setManual(false);
    f.emergencyStop();
    expect(c.manual, isTrue);
    expect(la.sent.last, 'MODE:MANUAL');
    c.setManual(false);
    expect(c.manual, isTrue, reason: 'refused while E-STOP is latched');

    // Obstacle ahead (fresh fleet: the E-STOP above is latched).
    await finish(tester, f);

    final f2 = await newFleet();
    final l2 = FakeLink('c');
    f2.a.attach(l2);
    await pumpScreen(tester, f2);
    f2.setManual(false);
    expect(f2.a.controller.manual, isFalse);
    l2.emit('TEL:BAT=80;FRONT=10');
    await tester.pump();
    expect(f2.a.controller.manual, isTrue);
    expect(l2.sent, contains('MODE:MANUAL'));

    // Lost link: a reconnected robot starts in manual.
    l2.emit('TEL:FRONT=90');
    await tester.pump();
    f2.setManual(false);
    expect(f2.a.controller.manual, isFalse);
    await l2.disconnect();
    expect(f2.a.controller.manual, isTrue);
    await finish(tester, f2);
  });

  testWidgets('SWITCH ROBOT goes to the other robot', (tester) async {
    final f = await newFleet();
    await pumpScreen(tester, f);
    await tester.tap(dot('SWITCH ROBOT'));
    await tester.pump();
    expect(f.target, Target.b);
    expect(dot('CONNECT B'), findsOneWidget);
    await tester.tap(dot('SWITCH ROBOT'));
    await tester.pump();
    expect(f.target, Target.a);
    await tester.tap(dot('BOTH'));
    await tester.pump();
    await tester.tap(dot('SWITCH ROBOT'));
    await tester.pump();
    expect(f.target, Target.both);
    expect(f.viewed, f.b);
    await finish(tester, f);
  });

  testWidgets('lock is remembered, refuses other devices, reconnects on restart',
      (tester) async {
    var f = await newFleet();
    f.a.attach(DemoRobotLink(name: 'DEMO-A'));
    await f.a.lockToCurrent();
    expect(f.a.locked, isTrue);

    // A locked slot will not take a different robot, and cannot be disconnected.
    expect(() => f.a.attach(FakeLink('other')), throwsStateError);
    await f.a.disconnect();
    expect(f.a.controller.isConnected, isTrue);

    final saved = (await SharedPreferences.getInstance()).getString('r3.lock.a');
    f.dispose();

    // "Restart": a new fleet with the same storage reconnects automatically.
    f = await newFleet({'r3.lock.a': saved!});
    expect(f.a.locked, isTrue);
    await tester.pump(const Duration(milliseconds: 50));
    expect(f.a.controller.isConnected, isTrue);
    expect(f.a.controller.robotName, 'DEMO-A');

    await f.a.unlock();
    expect((await SharedPreferences.getInstance()).getString('r3.lock.a'), isNull);
    f.dispose();
  });
}
