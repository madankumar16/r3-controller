import 'package:flutter/material.dart';

import '../robot/controller.dart';
import '../robot/fleet.dart';
import '../robot/robot_link.dart';
import '../robot/safety.dart';
import '../theme.dart';
import 'connect_dialog.dart';
import 'digital_screen.dart';
import 'dot_text.dart';
import 'joystick.dart';
import 'widgets.dart';

/// Minimal landscape layout: joystick | digital screen | controls, with an
/// A · B · BOTH selector for driving one or two robots.
class ControllerScreen extends StatelessWidget {
  const ControllerScreen({super.key, required this.fleet});

  final Fleet fleet;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListenableBuilder(
          listenable: fleet.listenable,
          builder: (context, _) => LayoutBuilder(
            builder: (context, box) => _layout(context, box),
          ),
        ),
      ),
    );
  }

  Widget _layout(BuildContext context, BoxConstraints box) {
    final f = fleet;
    final w = box.maxWidth;
    final h = box.maxHeight;
    final edge = w * 0.024;
    final gap = w * 0.018;
    final vGap = h * 0.03;
    final headerH = h * 0.1;

    return Padding(
      padding: EdgeInsets.fromLTRB(edge, vGap * 1.1, edge, vGap * 1.3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: headerH,
            child: Row(
              children: [
                DotText('R3 CONTROL', height: headerH * 0.36, color: R3Colors.text),
                const Spacer(),
                TargetSelector(fleet: f, height: headerH * 0.9),
                const Spacer(),
                ConnectionBadge(
                  slot: f.viewed,
                  height: headerH * 0.9,
                  onTap: () => showConnectDialog(context, f, f.viewed),
                ),
              ],
            ),
          ),
          SizedBox(height: vGap * 1.2),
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
                        enabled: f.canDrive,
                        active: f.activeDirection,
                        blocked: f.blocked,
                        onChanged: f.steer,
                      ),
                    ),
                  ),
                ),
                SizedBox(width: gap),
                Expanded(
                  flex: 47,
                  child: DigitalScreen(
                    controller: f.view,
                    tag: f.viewed.label,
                    locked: f.viewed.locked,
                    reconnecting: f.viewed.reconnecting,
                    peer: f.target == Target.both ? f.other : null,
                    onSwitch: f.switchRobot,
                  ),
                ),
                SizedBox(width: gap * 1.3),
                Expanded(flex: 24, child: _controls(context, gap)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _controls(BuildContext context, double gap) {
    final f = fleet;
    final v = f.view;
    final connected = f.anyConnected;
    final t = v.telemetryFresh ? v.telemetry : null;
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
            onTap: f.speedDown,
            enabled: v.speed > RobotController.minSpeed,
          ),
          R3TapButton(
            label: 'SPD +',
            onTap: f.speedUp,
            enabled: v.speed < RobotController.maxSpeed,
          ),
        ),
        spacer,
        row(
          TemperatureTile(
            tempC: t?.tempC,
            alert: v.safety.temp == SensorStatus.alert || (t?.heatAlert ?? false),
          ),
          R3TapButton(
            label: 'HORN',
            icon: Icons.campaign_outlined,
            onHoldStart: () => f.setHorn(true),
            onHoldEnd: () => f.setHorn(false),
            active: v.horn,
            enabled: connected && !f.estop,
          ),
        ),
        spacer,
        row(
          R3TapButton(
            label: 'MANUAL',
            onTap: () => f.setManual(true),
            active: v.manual,
            enabled: !f.estop,
          ),
          R3TapButton(
            label: 'AUTO\nDRIVE',
            onTap: () => f.setManual(false),
            active: !v.manual,
            enabled: connected && !f.estop,
          ),
        ),
        SizedBox(height: gap),
        Expanded(
          flex: 14,
          child: f.estop
              ? R3TapButton(
                  key: const ValueKey('estop-reset'),
                  label: 'HOLD TO RESET',
                  fill: R3Colors.alertDark,
                  onConfirm: f.resetEmergencyStop,
                  onTap: () => _resetHint(context),
                )
              : R3TapButton(
                  key: const ValueKey('estop'),
                  label: 'E-STOP',
                  icon: Icons.front_hand,
                  fill: R3Colors.alert,
                  fireOnDown: true,
                  onTap: f.emergencyStop,
                ),
        ),
      ],
    );
  }

  void _resetHint(BuildContext context) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(
        content: Text('Hold for 1 second to clear the E-STOP (both robots).'),
        duration: Duration(seconds: 2),
      ));
  }
}

/// Segmented A · B · BOTH control with a live status dot per robot.
class TargetSelector extends StatelessWidget {
  const TargetSelector({super.key, required this.fleet, required this.height});

  final Fleet fleet;
  final double height;

  @override
  Widget build(BuildContext context) {
    Widget seg(Target t, String label, List<RobotSlot> slots) {
      final selected = fleet.target == t;
      final fg = selected ? Colors.white : R3Colors.text;
      return GestureDetector(
        onTap: () => fleet.setTarget(t),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: EdgeInsets.symmetric(horizontal: height * 0.42),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? R3Colors.text : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              DotText(label, height: height * 0.32, color: fg),
              for (final s in slots) ...[
                SizedBox(width: height * 0.12),
                _StatusDot(slot: s, size: height * 0.18, ink: fg),
              ],
            ],
          ),
        ),
      );
    }

    return Container(
      height: height,
      padding: EdgeInsets.all(height * 0.08),
      decoration: BoxDecoration(
        color: R3Colors.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: R3Colors.text, width: 1.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          seg(Target.a, 'A', [fleet.a]),
          seg(Target.b, 'B', [fleet.b]),
          seg(Target.both, 'BOTH', const []),
        ],
      ),
    );
  }
}

/// Filled = connected, ring = saved but not connected, faint = no robot.
class _StatusDot extends StatelessWidget {
  const _StatusDot({required this.slot, required this.size, required this.ink});

  final RobotSlot slot;
  final double size;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final on = slot.controller.isConnected;
    final waiting = slot.reconnecting || slot.locked;
    return Container(
      width: size,
      height: size,
      color: on ? ink : null,
      foregroundDecoration: on
          ? null
          : BoxDecoration(border: Border.all(color: waiting ? ink : ink.withAlpha(0x55))),
    );
  }
}

/// Connection chip for the robot currently on screen.
class ConnectionBadge extends StatelessWidget {
  const ConnectionBadge({
    super.key,
    required this.slot,
    required this.height,
    required this.onTap,
  });

  final RobotSlot slot;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = slot.controller;
    final connected = c.linkState == LinkState.connected;
    final label = connected
        ? (c.robotName ?? '').toUpperCase()
        : slot.reconnecting
            ? 'RECONNECTING'
            : slot.locked
                ? 'WAITING'
                : 'CONNECT ${slot.label}';
    const color = R3Colors.text;
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        height: height,
        child: R3Surface(
          radius: 10,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: height * 0.4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  connected ? Icons.bluetooth_connected : Icons.bluetooth,
                  size: height * 0.4,
                  color: color,
                ),
                SizedBox(width: height * 0.14),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: height * 4.2),
                  child: DotText(label, height: height * 0.3, color: color),
                ),
                if (slot.locked) ...[
                  SizedBox(width: height * 0.12),
                  Icon(Icons.lock, size: height * 0.32, color: color),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
