import 'package:flutter/material.dart';

import '../robot/controller.dart';
import '../robot/protocol.dart';
import '../robot/robot_link.dart';
import '../theme.dart';
import 'connect_dialog.dart';
import 'status_panel.dart';
import 'widgets.dart';

/// Landscape layout from "Joystick app (phone, landscape)".
/// Flex values are the design's pixel widths, so proportions match on any phone.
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
    final gap = w * 0.012;
    final vGap = h * 0.03;
    final headerH = h * 0.085;
    final bottomH = h * 0.115;

    Widget drive(Direction d, IconData icon, String label) => HoldPadButton(
          icon: icon,
          label: label,
          enabled: c.canDrive && !c.isBlocked(d),
          blocked: c.canDrive && c.isBlocked(d),
          active: c.activeDirection == d,
          onPress: () => c.press(d),
          onRelease: () => c.release(d),
        );

    return Padding(
      padding: EdgeInsets.fromLTRB(edge, vGap * 0.8, edge, vGap * 0.8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ---- Header ----
          SizedBox(
            height: headerH,
            child: Row(
              children: [
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'INSPECTION ROBOT · R3',
                      style: TextStyle(
                        color: R3Colors.text,
                        fontWeight: FontWeight.w800,
                        fontSize: headerH * 0.42,
                        letterSpacing: headerH * 0.09,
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
          SizedBox(height: vGap),
          // ---- Main row ----
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 175, child: drive(Direction.left, Icons.chevron_left, 'LEFT')),
                SizedBox(width: gap),
                Expanded(flex: 175, child: drive(Direction.right, Icons.chevron_right, 'RIGHT')),
                SizedBox(width: gap * 1.4),
                Expanded(flex: 705, child: StatusPanel(controller: c)),
                SizedBox(width: gap * 1.6),
                Expanded(
                  flex: 370,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: drive(Direction.forward, Icons.keyboard_arrow_up, 'UP')),
                      SizedBox(height: vGap * 0.8),
                      Expanded(child: drive(Direction.backward, Icons.keyboard_arrow_down, 'DOWN')),
                    ],
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: vGap),
          // ---- Bottom row ----
          SizedBox(
            height: bottomH,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 104,
                  child: R3TapButton(
                    label: 'SPD −',
                    onTap: c.speedDown,
                    enabled: c.speed > RobotController.minSpeed,
                  ),
                ),
                SizedBox(width: gap),
                Expanded(
                  flex: 104,
                  child: R3TapButton(
                    label: 'SPD +',
                    onTap: c.speedUp,
                    enabled: c.speed < RobotController.maxSpeed,
                  ),
                ),
                SizedBox(width: gap),
                Expanded(
                  flex: 122,
                  child: R3TapButton(
                    label: 'LIGHT',
                    onTap: c.toggleLight,
                    active: c.light,
                    enabled: c.isConnected,
                  ),
                ),
                SizedBox(width: gap),
                Expanded(
                  flex: 120,
                  child: R3TapButton(
                    label: 'HORN',
                    onHoldStart: () => c.setHorn(true),
                    onHoldEnd: () => c.setHorn(false),
                    active: c.horn,
                    enabled: c.isConnected && !c.estop,
                  ),
                ),
                SizedBox(width: gap),
                Expanded(
                  flex: 157,
                  child: R3TapButton(
                    label: 'MANUAL',
                    onTap: c.toggleManual,
                    active: c.manual,
                    enabled: !c.estop,
                  ),
                ),
                SizedBox(width: gap),
                Expanded(
                  flex: 580,
                  child: R3TapButton(
                    label: c.testPhase == TestPhase.running
                        ? 'TESTING...'
                        : 'TEST SENSOR',
                    onTap: c.runTest,
                    enabled: c.isConnected &&
                        !c.estop &&
                        c.testPhase != TestPhase.running,
                  ),
                ),
                SizedBox(width: gap * 1.4),
                Expanded(
                  flex: 222,
                  child: c.estop
                      ? R3TapButton(
                          key: const ValueKey('estop-reset'),
                          label: 'HOLD TO RESET',
                          fill: R3Colors.alert,
                          outlined: true,
                          onConfirm: c.resetEmergencyStop,
                          onTap: () => _resetHint(context),
                        )
                      : R3TapButton(
                          key: const ValueKey('estop'),
                          label: 'E-STOP',
                          outlined: true,
                          fireOnDown: true,
                          onTap: c.emergencyStop,
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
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
