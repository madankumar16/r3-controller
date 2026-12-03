import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:r3_controller/robot/controller.dart';
import 'package:r3_controller/theme.dart';
import 'package:r3_controller/ui/controller_screen.dart';

void main() {
  testWidgets('controller screen renders the design (landscape phone)',
      (tester) async {
    tester.view.physicalSize = const Size(2400, 1080);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final controller = RobotController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(MaterialApp(
      theme: buildR3Theme(),
      home: ControllerScreen(controller: controller),
    ));

    for (final label in [
      'INSPECTION ROBOT · R3',
      'CONNECT',
      'LEFT',
      'RIGHT',
      'UP',
      'DOWN',
      'SPD −',
      'SPD +',
      'LIGHT',
      'HORN',
      'MANUAL',
      'TEST SENSOR',
      'E-STOP',
      'EMERGENCY SENSORS',
      'NO LINK - TAP CONNECT',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('speed buttons change speed and E-STOP latches', (tester) async {
    tester.view.physicalSize = const Size(2400, 1080);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final controller = RobotController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
      theme: buildR3Theme(),
      home: ControllerScreen(controller: controller),
    ));

    await tester.tap(find.text('SPD +'));
    await tester.pump();
    expect(find.text('SPD 70%'), findsOneWidget);

    await tester.tap(find.text('E-STOP'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(controller.estop, isTrue);
    expect(find.text('HOLD TO RESET'), findsOneWidget);
    expect(find.text('E-STOP ACTIVE'), findsOneWidget);
  });
}
