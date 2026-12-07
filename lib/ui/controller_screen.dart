import 'package:flutter/material.dart';

import '../robot/controller.dart';
import '../robot/protocol.dart';
import '../robot/robot_link.dart';
import '../theme.dart';
import 'connect_dialog.dart';
import 'digital_screen.dart';
import 'joystick.dart';
import 'widgets.dart';

/// White landscape layout: joystick on the left, digital screen in the
/// middle, control buttons and E-STOP on the right.
class ControllerScreen extends StatelessWidget {
  const ControllerScreen({super.key, required this.controller});

  final RobotController controller;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) => LayoutBuilder(
            builder: (context, box) => _layout(context, box),
          ),
        ),
      ),
    );
  }

  Widget _layout(BuildContext context, BoxConstraints box) {
    final c = controller;
    final w = box.maxWidth;
    final h = box.maxHeight;
    final edge = w * 0.022;
    final gap = w * 0.016;
    final vGap = h * 0.025;
    final headerH = h * 0.1;

    Widget gapW([double k = 1]) => SizedBox(width: gap * k);
    Widget gapH([double k = 1]) => SizedBox(height: vGap * k);

    return Padding(
      padding: EdgeInsets.fromLTRB(edge, vGap * 1.2, edge, vGap * 1.4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ---- Header ----
          SizedBox(
            height: headerH,
            child: Row(
              children: [
                Container(
                  width: headerH * 0.32,
                  height: headerH * 0.32,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: c.isConnected ? R3Colors.accent : R3Colors.border,
                  ),
                ),
                SizedBox(width: headerH * 0.25),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'INSPECTION ROBOT · R3',
                      style: TextStyle(
                        color: R3Colors.text,
                        fontWeight: FontWeight.w800,
                        fontSize: headerH * 0.4,
                        letterSpacing: headerH * 0.08,
                      ),
                    ),
                  ),
                ),
                ConnectionBadge(
                  state: c.linkState,
                  height: headerH,
                  onTap: () => _onBadgeTap(context),
                ),
              ],
            ),
          ),
          gapH(1.2),
          // ---- Main ----
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 29,
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: R3Joystick(
                        enabled: c.canDrive,
                        active: c.activeDirection,
                        blocked: c.canDrive
                            ? Direction.values.where(c.isBlocked).toSet()
                            : const {},
                        onChanged: c.steer,
                      ),
                    ),
                  ),
                ),
                gapW(),
                Expanded(flex: 47, child: DigitalScreen(controller: c)),
                gapW(1.4),
                Expanded(flex: 24, child: _controls(context, gap)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _controls(BuildContext context, double gap) {
    final c = controller;
    Widget row(Widget a, Widget b) => Expanded(
          flex: 10,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [Expanded(child: a), SizedBox(width: gap * 0.6), Expanded(child: b)],
          ),
        );
    final spacer = SizedBox(height: gap * 0.6);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row(
          R3TapButton(
            label: 'SPD −',
            onTap: c.speedDown,
            enabled: c.speed > RobotController.minSpeed,
          ),
          R3TapButton(
            label: 'SPD +',
            onTap: c.speedUp,
            enabled: c.speed < RobotController.maxSpeed,
          ),
        ),
        spacer,
        row(
          R3TapButton(
            label: 'LIGHT',
            icon: Icons.lightbulb_outline,
            onTap: c.toggleLight,
            active: c.light,
            enabled: c.isConnected,
          ),
          R3TapButton(
            label: 'HORN',
            icon: Icons.campaign_outlined,
            onHoldStart: () => c.setHorn(true),
            onHoldEnd: () => c.setHorn(false),
            active: c.horn,
            enabled: c.isConnected && !c.estop,
          ),
        ),
        spacer,
        row(
          R3TapButton(
            label: 'MANUAL',
            onTap: c.toggleManual,
            active: c.manual,
            enabled: !c.estop,
          ),
          R3TapButton(
            label: c.testPhase == TestPhase.running ? 'TESTING' : 'TEST',
            icon: Icons.sensors,
            onTap: c.runTest,
            enabled: c.isConnected && !c.estop && c.testPhase != TestPhase.running,
          ),
        ),
        SizedBox(height: gap),
        Expanded(
          flex: 14,
          child: c.estop
              ? R3TapButton(
                  key: const ValueKey('estop-reset'),
                  label: 'HOLD TO RESET',
                  fill: R3Colors.alertDark,
                  onConfirm: c.resetEmergencyStop,
                  onTap: () => _resetHint(context),
                )
              : R3TapButton(
                  key: const ValueKey('estop'),
                  label: 'E-STOP',
                  icon: Icons.front_hand,
                  fill: R3Colors.alert,
                  fireOnDown: true,
                  onTap: c.emergencyStop,
                ),
        ),
      ],
    );
  }

  Future<void> _onBadgeTap(BuildContext context) async {
    switch (controller.linkState) {
      case LinkState.connecting:
        return;
      case LinkState.disconnected:
        await showConnectDialog(context, controller);
      case LinkState.connected:
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Disconnect?'),
            content: Text('Stop and disconnect from ${controller.robotName}.'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('CANCEL')),
              TextButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('DISCONNECT')),
            ],
          ),
        );
        if (ok == true) await controller.disconnect();
    }
  }

  void _resetHint(BuildContext context) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(
        content: Text('Hold for 1 second to clear the E-STOP.'),
        duration: Duration(seconds: 2),
      ));
  }
}
